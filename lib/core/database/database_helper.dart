// Αξιολόγηση διάσπασης (13/12/2026): ΜΕΝΕΙ ΩΣ ΕΧΕΙ.
//
// Ρόλος: η ΜΙΑ σύνδεση με τη βάση και ό,τι χρειάζεται για να ανοίξει, να
// κρατηθεί και να κλείσει με ασφάλεια — η σειρά ελέγχων πριν από το άνοιγμα
// (διαδρομή, είδος αρχείου, έκδοση σχήματος, άλλοι σταθμοί, πρόσβαση,
// επαναδοκιμές), η προστασία από αντικατάσταση του αρχείου απ' έξω, το
// checkpoint και η απελευθέρωση κλειδώματος.
//
// Γιατί δεν διασπάστηκε: όλα τα παραπάνω διαβάζουν και αλλάζουν την ίδια
// κατάσταση (ανοιχτή σύνδεση, διαδρομή και ταυτότητα του αρχείου που άνοιξε,
// προφίλ ταξινόμησης, ακύρωση από τον χρήστη, γενιά σύνδεσης). Ό,τι ήταν
// αυτοτελές ζει ήδη σε δικά του αρχεία (επιθεώρηση πινάκων, διαδρομή,
// κλείδωμα, ταξινόμηση, υποβάθμιση, φρουρός σταθμών, ημερολόγιο)· εδώ μένει
// ο συντονισμός τους. Τα ξένα κομμάτια (λέξεις του ιστορικού ενεργειών,
// σύγκριση ονομάτων κατηγοριών, μήνυμα οθόνης κατηγορίας) μεταφέρθηκαν.
//
// Τι θα άλλαζε την ετυμηγορία: κείμενο ή λογική οθόνης, ερωτήματα πάνω σε
// πίνακες δεδομένων (δουλειά των repositories), ή σταθερές που δεν αφορούν
// τη σύνδεση. Αν μπει τέτοιος κώδικας, το αρχείο ξαναεξετάζεται.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/app_config.dart';
import '../services/crash_log_service.dart';
import '../services/session_liveness_mark.dart';
import '../services/settings_service.dart';
import '../utils/file_path_identity.dart';
import 'database_access_probe.dart';
import 'database_busy_timeout.dart';
import 'timeout_database.dart';
import 'database_file_classifier.dart';
import 'database_file_identity.dart';
import '../init/startup_notices.dart';
import 'database_init_result.dart';
import 'database_journal_mode.dart';
import 'database_init_progress_provider.dart';
import 'database_lexicon_open_normalizations.dart';
import 'database_lock_recovery.dart';
import 'database_schema_migrations.dart';
import 'database_state_notice.dart';
import 'lock_diagnostic_service.dart';
import 'schema_upgrade_station_guard.dart';
import 'schema_downgrade_compatibility.dart';
import 'database_path_resolution.dart';
import 'database_table_inspection.dart';

class DatabaseOpeningAbortedException implements Exception {
  const DatabaseOpeningAbortedException([
    this.message =
        'Η προσπάθεια ανοίγματος της βάσης ακυρώθηκε από τον χρήστη.',
  ]);

  final String message;

  @override
  String toString() => message;
}

/// Singleton helper για πρόσβαση στη SQLite βάση δεδομένων (sqflite_common_ffi).
/// Υποστηρίζει δυναμική διαδρομή, WAL και έξυπνο fallback σε τοπική βάση.
class DatabaseHelper {
  DatabaseHelper._();

  /// Εργαλεία επιθεώρησης πινάκων (ονόματα, σχήμα, προεπισκόπηση).
  late final DatabaseTableInspection tableInspection = DatabaseTableInspection(
    this,
  );

  /// Αποτυχίες ανοίγματος προς προσομοίωση (δοκιμές retry χωρίς πραγματικό lock).
  @visibleForTesting
  static int testSimulatedRetriableOpenFailures = 0;

  @visibleForTesting
  static void resetTestOpenSimulation() {
    testSimulatedRetriableOpenFailures = 0;
  }

  /// «Ποιος άλλος σταθμός κρατά τη βάση;» — αντικαθίσταται στα τεστ.
  ///
  /// Η παραγωγή ρωτά πάντα τα ίχνη του φακέλου logs
  /// ([otherStationsHoldingDatabase]). Τα τεστ δίνουν απάντηση χωρίς αρχεία,
  /// ώστε ο κανόνας να ελέγχεται χωρίς κοινόχρηστο φάκελο.
  @visibleForTesting
  Future<List<SessionLivenessMark>> Function()? otherStationsProbeForTest;

  static final DatabaseHelper _instance = DatabaseHelper._();

  static DatabaseHelper get instance => _instance;

  /// Αποκλειστικά για δοκιμές: όταν οριστεί, η [database] ανοίγει μόνο αυτό το αρχείο
  /// (δημιουργείται κενό σχήμα αν λείπει). Κλήση [releaseTestDatabaseBinding] μετά τα τεστ.
  static String? _testOverrideDatabasePath;

  /// Κλείνει τυχόν σύνδεση και δεσμεύει όλες οι επόμενες συνδέσεις στο [absoluteFilePath].
  static Future<void> bindTestDatabaseFile(String absoluteFilePath) async {
    await instance.closeConnection();
    _testOverrideDatabasePath = absoluteFilePath;
  }

  /// Αφαιρεί τη δέσμευση διαδρομής δοκιμών (επόμενη σύνδεση = κανονική λογική εφαρμογής).
  ///
  /// ΔΕΝ κλείνει την ανοιχτή σύνδεση — τα τεστ την κλείνουν μόνα τους πριν την
  /// κλήση. Στην παραγωγή χρησιμοποιείται η [restoreConfiguredDatabasePath],
  /// που κάνει και τα δύο.
  static void releaseTestDatabaseBinding() {
    _testOverrideDatabasePath = null;
    instance._connectionGeneration++;
  }

  /// Επαναφέρει το κανονικό άνοιγμα βάσης μετά από ροή αποσφαλμάτωσης που είχε
  /// δεσμεύσει συγκεκριμένο αρχείο με [bindTestDatabaseFile].
  ///
  /// Κλείνει **και** τη σύνδεση: χωρίς αυτό το επόμενο [initializeDatabase]
  /// επιστρέφει την ήδη ανοιχτή σύνδεση της δεσμευμένης βάσης, οπότε η επιλογή
  /// του χρήστη μένει στα χαρτιά — η εφαρμογή δείχνει «άλλαξε βάση» ενώ
  /// διαβάζει ακόμα τη δοκιμαστική.
  ///
  /// Χωρίς ενεργή δέσμευση δεν κάνει τίποτα, ώστε η κανονική αλλαγή βάσης να
  /// μην πληρώνει ένα περιττό κλείσιμο σύνδεσης.
  static Future<void> restoreConfiguredDatabasePath() async {
    if (_testOverrideDatabasePath == null) return;
    _testOverrideDatabasePath = null;
    // Το closeConnection αυξάνει το connectionGeneration, οπότε ακυρώνεται και
    // το θυμημένο αποτέλεσμα των ελέγχων αρχικοποίησης.
    await instance.closeConnection();
  }

  Database? _database;
  Database? _guardedDatabase;
  Future<Database>? _databaseInitializingFuture;
  Completer<Never>? _userAbortCompleter;
  bool _isUsingLocalDb = false;
  DatabaseFileProfile? _lastDatabaseProfile;

  /// Η διαδρομή του αρχείου που άνοιξε πραγματικά (μετά από κάθε fallback).
  String? _openedDatabasePath;

  /// Πώς έδειχνε το αρχείο τη στιγμή που το ανοίξαμε.
  ///
  /// Ανανεώνεται σε κάθε ήσυχο έλεγχο, ώστε η σύγκριση να γίνεται πάντα με
  /// πρόσφατη αφετηρία: όσο πιο κοντινή η αφετηρία, τόσο στενότερο το παράθυρο
  /// μέσα στο οποίο μια αντικατάσταση θα μπορούσε να περάσει απαρατήρητη.
  DatabaseFileIdentity? _openedFileIdentity;

  /// Η διαδρομή του αρχείου βάσης που είναι ανοιχτό αυτή τη στιγμή.
  String? get openedDatabasePath => _openedDatabasePath;

  /// True αν η εφαρμογή χρησιμοποιεί την τοπική βάση (Dev Mode).
  bool get isUsingLocalDb => _isUsingLocalDb;

  /// Προφίλ αρχείου από την τελευταία ταξινόμηση (χωρίς νέο άνοιγμα/query).
  DatabaseFileProfile? get lastDatabaseProfile => _lastDatabaseProfile;

  /// True όταν εκτελείται προσπάθεια ανοίγματος βάσης.
  bool get isOpening => _databaseInitializingFuture != null;

  /// Η ήδη ανοιχτή σύνδεση, ή `null` — **χωρίς να ανοίξει καμία**.
  ///
  /// Για καλούντες που θέλουν να διαβάσουν κάτι «αν τυχόν υπάρχει βάση», χωρίς
  /// να προκαλέσουν άνοιγμα: μια ρύθμιση δεν είναι λόγος να ξεκινήσει σύνδεση,
  /// και σε ελέγχους ένα τέτοιο άνοιγμα δεν ολοκληρώνεται ποτέ.
  Database? get openDatabaseOrNull {
    final db = _database;
    if (db == null || !db.isOpen) return null;
    return _guarded(db);
  }

  /// Η σύνδεση όπως τη βλέπει ο υπόλοιπος κώδικας.
  ///
  /// Σε δικτυακή βάση βγαίνει **φυλαγμένη με όριο χρόνου**, ώστε κανένα από τα
  /// 245 σημεία που ζητούν σύνδεση — και κανένα από τα 21 repositories — να μην
  /// μπορεί να περιμένει για πάντα όταν χαθεί ο κοινόχρηστος φάκελος. Σε τοπική
  /// βάση βγαίνει ως έχει. Δες [guardDatabaseWithTimeout].
  Database _guarded(Database raw) {
    final cached = _guardedDatabase;
    if (cached != null &&
        (identical(cached, raw) ||
            (cached is TimeoutDatabase && identical(cached.inner, raw)))) {
      return cached;
    }
    final guarded = guardDatabaseWithTimeout(raw);
    _guardedDatabase = guarded;
    return guarded;
  }

  int _connectionGeneration = 0;

  /// Αυξάνεται σε ΚΑΘΕ κλείσιμο σύνδεσης.
  ///
  /// Όποιος θυμάται αποτέλεσμα ελέγχου αρχικοποίησης κρατά μαζί και τη γενιά
  /// για την οποία ισχύει· αν δεν ταιριάζει, το αποτέλεσμα είναι μπαγιάτικο.
  /// Η αύξηση γίνεται μέσα στο [closeConnection], ώστε κανένας καλών να μην
  /// μπορεί να κλείσει τη σύνδεση ξεχνώντας να ακυρώσει τη μνήμη.
  int get connectionGeneration => _connectionGeneration;

  /// Ζητά άμεση διακοπή της τρέχουσας προσπάθειας ανοίγματος.
  void requestOpeningAbort() {
    final completer = _userAbortCompleter;
    if (completer == null || completer.isCompleted) return;
    completer.completeError(const DatabaseOpeningAbortedException());
  }

  /// Επιστρέφει την ενεργή σύνδεση. Κάνει αρχικοποίηση αν χρειάζεται.
  Future<Database> get database async {
    return initializeDatabase();
  }

  /// Αρχικοποιεί βάση με προαιρετικό notifier προόδου.
  Future<Database> initializeDatabase({
    DatabaseInitProgressNotifier? progressNotifier,
  }) async {
    if (_database != null && _database!.isOpen) {
      return _guarded(_database!);
    }
    final inFlight = _databaseInitializingFuture;
    if (inFlight != null) {
      return _guarded(await inFlight);
    }
    _databaseInitializingFuture = _initDatabase(
      progressNotifier: progressNotifier,
    );
    try {
      _database = await _databaseInitializingFuture!;
    } finally {
      _databaseInitializingFuture = null;
      _userAbortCompleter = null;
    }
    return _guarded(_database!);
  }

  /// Κλείνει την τρέχουσα σύνδεση και επαναφέρει την κατάσταση.
  /// Περιμένει τυχόν εκκρεμές άνοιγμα, checkpoint (best-effort) και κλείσιμο sqflite.
  ///
  /// Όταν το αρχείο έχει αντικατασταθεί απ' έξω, το κλείσιμο αλλάζει χαρακτήρα:
  /// αντί να σώσει ό,τι εκκρεμεί, φροντίζει **να μη γράψει τίποτα**. Δεν υπάρχει
  /// παράμετρος γι' αυτό επίτηδες — ο έλεγχος κοστίζει την ανάγνωση 100 bytes και
  /// γίνεται πάντα, ώστε καμία ροή να μην μπορεί να τον ξεχάσει.
  Future<void> closeConnection() async {
    requestOpeningAbort();

    final opening = _databaseInitializingFuture;
    if (opening != null) {
      try {
        await opening;
      } catch (_) {
        // Ακυρώθηκε ή απέτυχε — συνεχίζουμε προς κλείσιμο ό,τι υπάρχει.
      }
    }

    final db = _database;
    if (db != null && db.isOpen) {
      final replacedPath = await _replacedDatabasePathOrNull();
      if (replacedPath != null) {
        await _abandonReplacedFile(replacedPath);
      } else {
        await _checkpoint(db, _isUsingLocalDb ? 'FULL' : 'PASSIVE');
      }
      await db.close();
    }
    _database = null;
    _guardedDatabase = null;
    _databaseInitializingFuture = null;
    _userAbortCompleter = null;
    _isUsingLocalDb = false;
    _lastDatabaseProfile = null;
    _openedDatabasePath = null;
    _openedFileIdentity = null;
    // Πάντα, ακόμα κι όταν δεν υπήρχε ανοιχτή σύνδεση: προτιμότερο ένα
    // περιττό ξαναέλεγχο από ένα «όλα καλά» πάνω σε κλειστή βάση.
    _connectionGeneration++;
  }

  /// Αφήνει την τρέχουσα σύνδεση **χωρίς να της ζητήσει τίποτα** και την
  /// επιστρέφει στον καλούντα, που αποφασίζει αν και πόσο θα περιμένει το
  /// κλείσιμό της.
  ///
  /// Για την επανασύνδεση μετά από νεκρή σύνδεση. Το [closeConnection] γράφει
  /// πρώτα ό,τι εκκρεμεί — σε νεκρή σύνδεση αυτό αποτυγχάνει ή κρεμάει, πίσω
  /// από την πράξη που ήδη κρέμεται. Εδώ δεν γράφεται τίποτα: όποιος ζητήσει
  /// βάση μετά από αυτή την κλήση παίρνει καινούργια σύνδεση στην ίδια
  /// διαδρομή.
  ///
  /// Επιστρέφει `null` όταν δεν υπάρχει ανοιχτή σύνδεση. Ένα άνοιγμα που
  /// βρίσκεται ήδη σε εξέλιξη δεν διακόπτεται — εκείνο φέρνει ήδη νέα
  /// σύνδεση.
  Database? detachConnection() {
    final db = _database;
    if (db == null) return null;
    _database = null;
    _guardedDatabase = null;
    _openedFileIdentity = null;
    _connectionGeneration++;
    return db;
  }

  Future<Database> _openTestOverrideDatabase(
    String dbPath, {
    DatabaseInitProgressNotifier? progressNotifier,
  }) async {
    final file = File(dbPath);
    final parent = file.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    if (!await file.exists()) {
      await createNewDatabaseFile(dbPath);
    }
    _isUsingLocalDb = true;
    await _ensureCompatibleDatabaseFile(
      dbPath,
      progressNotifier: progressNotifier,
    );
    final timeoutSeconds = await _resolveDatabaseOpenTimeoutSeconds();
    Database db;
    try {
      db = await _openWithTimeout(
        targetPath: dbPath,
        singleInstance: false,
        timeoutSeconds: timeoutSeconds,
        progressNotifier: progressNotifier,
        attempt: 1,
        maxAttempts: 1,
      );
    } catch (e, st) {
      throw DatabaseInitException(
        DatabaseInitResult.fromException(e, dbPath, st),
      );
    }
    try {
      await validateSchema(db, dbPath);
    } catch (e) {
      await db.close();
      _database = null;
      _guardedDatabase = null;
      throw _enrichSchemaValidationException(e);
    }
    await _captureFileIdentity(dbPath);
    // ΔΕΝ καταγράφεται «τελευταία ανοιγμένη βάση»: αυτή η διαδρομή ανοίγει
    // αρχείο που έδεσε τεστ, όχι βάση που επέλεξε ο χρήστης. Η καταγραφή
    // ανήκει αποκλειστικά στην κανονική ροή ανοίγματος.
    return db;
  }

  /// Best-effort WAL checkpoint για μείωση pending WAL writes.
  Future<void> tryWalCheckpoint({String mode = 'PASSIVE'}) async {
    final normalized = mode.trim().toUpperCase();
    final effective = normalized.isEmpty ? 'PASSIVE' : normalized;
    final db = _database;
    if (db == null || !db.isOpen) return;
    await _checkpointUnlessFileReplaced(db, effective);
  }

  /// Το ΕΝΑ σημείο όπου το WAL γράφεται πίσω στο κύριο αρχείο.
  ///
  /// Κάθε ροή που έκανε checkpoint —κλείσιμο εφαρμογής, ελαχιστοποίηση,
  /// εναλλαγή βάσης, απελευθέρωση κλειδώματος— περνά από εδώ, οπότε ο φρουρός
  /// γράφεται μία φορά και δεν μπορεί να ξεχαστεί από μελλοντικό καλούντα.
  ///
  /// Επιστρέφει `false` όταν το checkpoint παραλείφθηκε επειδή το αρχείο δεν
  /// είναι πια αυτό που ανοίξαμε.
  Future<bool> _checkpointUnlessFileReplaced(Database db, String mode) async {
    if (await _replacedDatabasePathOrNull() != null) return false;
    await _checkpoint(db, mode);
    return true;
  }

  /// Η διαδρομή του ανοιχτού αρχείου όταν έχει αντικατασταθεί· αλλιώς `null`.
  Future<String?> _replacedDatabasePathOrNull() async {
    final path = _openedDatabasePath;
    if (path == null) return null;
    return await databaseFileWasReplaced() ? path : null;
  }

  /// Εγκαταλείπει αρχείο που δεν είναι πια δικό μας, χωρίς να το πειράξει.
  ///
  /// Δεν αρκεί να παραλείψουμε το δικό μας checkpoint: **το ίδιο το `close()`
  /// του SQLite κάνει checkpoint** όταν κλείνει η τελευταία σύνδεση σε WAL, και
  /// θα έγραφε τις σελίδες της παλιάς βάσης πάνω στο ξένο περιεχόμενο.
  /// Μετρημένο, όχι υποθετικό: με γεμάτο WAL το αρχείο των 8 KB έγινε 16 KB
  /// μετά το κλείσιμο· με αδειασμένο WAL έμεινε ακριβώς όπως ήταν.
  ///
  /// Το περιεχόμενο του WAL δεν πετιέται αθόρυβα: φυλάγεται δίπλα ως
  /// `<βάση>.orphan-wal`. Ανήκει σε βάση που δεν βρίσκεται πια σε αυτή τη θέση,
  /// αλλά η απόφαση «άχρηστο» δεν είναι δική μας.
  Future<void> _abandonReplacedFile(String dbPath) async {
    CrashLogService.instanceOrNull?.logError(
      StateError(
        'Το αρχείο βάσης αντικαταστάθηκε από έξω όσο η εφαρμογή ήταν ανοιχτή '
        '($dbPath). Η σύνδεση κλείνει χωρίς εγγραφή.',
      ),
      StackTrace.current,
      fatal: false,
    );

    final wal = File('$dbPath-wal');
    try {
      if (!await wal.exists()) return;
      if (await wal.length() == 0) return;
      try {
        await wal.copy('$dbPath.orphan-wal');
      } catch (_) {
        // Η φύλαξη είναι ευγένεια· η ουδετεροποίηση είναι η δουλειά.
      }
      final handle = await wal.open(mode: FileMode.write);
      try {
        await handle.truncate(0);
      } finally {
        await handle.close();
      }
    } catch (_) {
      // Αν δεν μπορούμε να αγγίξουμε το WAL, το κλείσιμο συνεχίζει όπως-όπως:
      // δεν υπάρχει καλύτερη επιλογή και η εναλλακτική είναι να κολλήσει η έξοδος.
    }
  }

  Future<void> _checkpoint(Database db, String mode) async {
    try {
      await db
          .rawQuery('PRAGMA wal_checkpoint($mode)')
          .timeout(
            Duration(seconds: databaseWalCheckpointTimeoutSeconds),
            onTimeout: () => throw TimeoutException(
              'wal_checkpoint($mode) timed out after '
              '${databaseWalCheckpointTimeoutSeconds}s',
            ),
          );
    } catch (_) {}
  }

  /// Καταγράφει πώς δείχνει τώρα το αρχείο — η αφετηρία κάθε επόμενης κρίσης.
  Future<void> _captureFileIdentity(String dbPath) async {
    _openedDatabasePath = dbPath;
    _openedFileIdentity = await readDatabaseFileIdentity(dbPath);
  }

  /// Έχει αντικατασταθεί το αρχείο βάσης απ' έξω από τότε που το ανοίξαμε;
  ///
  /// **Fail-open:** χωρίς αφετηρία, με άφταστο αρχείο ή με οποιαδήποτε αποτυχία
  /// ανάγνωσης η απάντηση είναι `false`. Η άγνοια δεν σταματά τη δουλειά — μόνο
  /// η θετική απόδειξη το κάνει. Σε κοινόχρηστη βάση αυτή η επιλογή είναι η
  /// διαφορά ανάμεσα σε φρουρό και σε εμπόδιο.
  ///
  /// Όταν η εικόνα είναι ομαλή, η αφετηρία ανανεώνεται επιτόπου: η επόμενη
  /// σύγκριση γίνεται με ό,τι ίσχυε πριν από λίγο, όχι με ό,τι ίσχυε στην
  /// εκκίνηση.
  Future<bool> databaseFileWasReplaced() async {
    final path = _openedDatabasePath;
    final baseline = _openedFileIdentity;
    if (path == null || baseline == null) return false;

    final verdict = await verifyDatabaseFileIdentity(
      path: path,
      before: baseline,
    );
    if (verdict == DatabaseIdentityVerdict.unchangedOrNormal) {
      final fresh = await readDatabaseFileIdentity(path);
      if (fresh != null) _openedFileIdentity = fresh;
    }
    return verdict == DatabaseIdentityVerdict.replaced;
  }

  /// Ο μετρητής αλλαγών του SQLite (`PRAGMA data_version`).
  ///
  /// Αυξάνεται όταν **άλλη σύνδεση** κάνει commit στο ίδιο αρχείο, και μένει
  /// σταθερός για τις δικές μας εγγραφές. Αυτό ακριβώς χρειάζεται η κοινόχρηστη
  /// βάση: «κάποιος άλλος έγραψε», χωρίς ψεύτικα χτυπήματα από τη δική μας
  /// δουλειά και χωρίς να διαβαστεί ούτε μία γραμμή δεδομένων.
  ///
  /// **Fail-open:** `null` σε κάθε αποτυχία ή χωρίς ανοιχτή σύνδεση. Ο καλών
  /// οφείλει να μεταφράζει την άγνοια σε «δεν ξέρω», ποτέ σε «άλλαξε».
  Future<int?> readDataVersion() async {
    final db = _database;
    if (db == null || !db.isOpen) return null;
    try {
      final rows = await db.rawQuery('PRAGMA data_version');
      if (rows.isEmpty) return null;
      final value = rows.first.values.first;
      return value is int ? value : int.tryParse('$value');
    } catch (_) {
      // Κλειδωμένο ή μισοκλεισμένο αρχείο: ο φρουρός σωπαίνει αντί να σκάσει.
      return null;
    }
  }

  /// Καθαρισμός κλειδώματος στο αρχείο, χωρίς να αγγίξει τη σύνδεση που
  /// κρατά η εφαρμογή: checkpoint στον δίσκο, διάγνωση της διεργασίας που
  /// κρατά το αρχείο, διαγραφή αρχείων-συνοδών όπου είναι ασφαλές.
  Future<String> _forceReleaseLockCore(
    String dbPath, {
    DatabaseInitProgressNotifier? progressNotifier,
  }) async {
    final buffer = StringBuffer();
    progressNotifier?.setStep('Απελευθέρωση lock');

    final mergedOnDisk = await tryEphemeralWalCheckpoint(dbPath);
    if (!mergedOnDisk) {
      buffer.writeln(
        'Παραλείφθηκε διαγραφή WAL sidecars: αποτυχία checkpoint στο δίσκο.',
      );
    }

    try {
      progressNotifier?.setStep('Εντοπισμός διεργασίας');
      final diagnostic = await const LockDiagnosticService()
          .detectLockingProcess(dbPath);
      if (diagnostic.trim().isNotEmpty) {
        buffer.writeln(diagnostic.trim());
      }
    } catch (e) {
      buffer.writeln('Lock diagnostic warning: $e');
    }

    for (final suffix in const <String>['-wal', '-shm']) {
      final sidecarPath = '$dbPath$suffix';
      if (!mergedOnDisk && sidecarPath.endsWith('-wal')) {
        continue;
      }
      final outcome = await tryDeleteStaleSidecarIfSafe(sidecarPath);
      if (outcome.message != null) {
        buffer.writeln(outcome.message);
      }
    }

    final message = buffer.toString().trim();
    return message.isEmpty
        ? 'Δεν προέκυψε επιπλέον διαγνωστική πληροφορία.'
        : message;
  }

  Future<String> aggressiveCleanupBeforeOpen(
    String dbPath, {
    DatabaseInitProgressNotifier? progressNotifier,
  }) async {
    final diagnostic = await _forceReleaseLockCore(
      dbPath,
      progressNotifier: progressNotifier,
    );
    progressNotifier?.setDiagnostic(diagnostic);
    return diagnostic;
  }

  /// Αρχικοποίηση βάσης: επίλυση διαδρομής (UNC fallback), ύπαρξη αρχείου, WAL, σχήμα (fail-fast).
  Future<Database> _initDatabase({
    DatabaseInitProgressNotifier? progressNotifier,
  }) async {
    if (_testOverrideDatabasePath != null) {
      return _openTestOverrideDatabase(
        _testOverrideDatabasePath!,
        progressNotifier: progressNotifier,
      );
    }

    final configured = await SettingsService().getDatabasePath();
    // Μέσα στους ελέγχους εκκίνησης η διαδρομή έχει ήδη ελεγχθεί και
    // ανακοινωθεί· εδώ απλώς διαβάζεται η απάντηση.
    if (!isDatabasePathResolutionRemembered(configured)) {
      progressNotifier?.setStep('Έλεγχος διαδρομής');
    }
    final resolved = await resolveEffectiveDatabasePath(configured);
    if (resolved.outcome == DatabasePathResolution.networkUnreachable) {
      // Δεν αποφασίζουμε εμείς. Παλιότερα εδώ γινόταν σιωπηλή μετάπτωση στην
      // τοπική βάση — ο χρήστης δούλευε σε άλλα, παλιά δεδομένα χωρίς να το
      // ζητήσει. Τώρα η απόφαση ανεβαίνει στην οθόνη σφάλματος.
      throw DatabaseInitException(
        DatabaseInitResult.networkUnreachable(resolved.unreachablePath!),
      );
    }
    final dbPath = resolved.pathToOpen;
    _isUsingLocalDb = resolved.usedUncFallback;

    if (!await File(dbPath).exists()) {
      throw DatabaseInitException(DatabaseInitResult.fileNotFound(dbPath));
    }

    var classificationKind = await _ensureCompatibleDatabaseFile(
      dbPath,
      progressNotifier: progressNotifier,
    );
    await _requireSchemaVersionCompatibility(dbPath);

    final timeoutSeconds = await _resolveDatabaseOpenTimeoutSeconds();
    final maxAttempts = await _resolveDatabaseOpenMaxAttempts();
    String? lastDiagnostic;
    String? probeDiagnostic;
    Object? lastError;
    StackTrace? lastStack;

    _userAbortCompleter = Completer<Never>();

    progressNotifier?.setStep('Διαγνωστικός έλεγχος πρόσβασης');
    final probeReport = await const DatabaseAccessProbe().probe(dbPath);
    if (probeReport.hasFindings) {
      probeDiagnostic = probeReport.humanReadable;
      progressNotifier?.setDiagnostic(probeDiagnostic);
    }
    final fatalProbeResult = probeReport.fatalResult;
    if (fatalProbeResult != null) {
      var result = fatalProbeResult;
      if (probeDiagnostic != null && probeDiagnostic.trim().isNotEmpty) {
        result = result.copyWith(
          details: _mergeDetails(result.details, probeDiagnostic),
        );
      }
      throw DatabaseInitException(result);
    }
    final staleCleanupDiagnostic = await cleanStaleSidecarsIfSafe(
      dbPath,
      progressNotifier: progressNotifier,
    );
    if (staleCleanupDiagnostic != null &&
        staleCleanupDiagnostic.trim().isNotEmpty) {
      probeDiagnostic = _mergeDetails(probeDiagnostic, staleCleanupDiagnostic);
      progressNotifier?.setDiagnostic(probeDiagnostic);
    }

    if (classificationKind == DatabaseFileKind.undetermined) {
      classificationKind = await _ensureCompatibleDatabaseFile(
        dbPath,
        progressNotifier: progressNotifier,
        isRetry: true,
      );
      await _requireSchemaVersionCompatibility(dbPath);
    }

    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      if (attempt > 1) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        lastDiagnostic = await aggressiveCleanupBeforeOpen(
          dbPath,
          progressNotifier: progressNotifier,
        );
      }

      try {
        final db = await _openWithTimeout(
          targetPath: dbPath,
          singleInstance: false,
          timeoutSeconds: timeoutSeconds,
          progressNotifier: progressNotifier,
          attempt: attempt,
          maxAttempts: maxAttempts,
        );
        try {
          await validateSchema(db, dbPath);
        } catch (e) {
          await db.close();
          _database = null;
          _guardedDatabase = null;
          throw _enrichSchemaValidationException(e);
        }
        await _captureFileIdentity(dbPath);
        await SettingsService().setLastOpenedDatabasePath(dbPath);
        progressNotifier?.setStep(
          'Η βάση άνοιξε επιτυχώς',
          clearSecondsRemaining: true,
          kind: StartupStepKind.completed,
        );
        return db;
      } catch (e, st) {
        lastError = e;
        lastStack = st;
        if (e is DatabaseOpeningAbortedException) {
          final abortDiagnostic = await _forceReleaseLockCore(
            dbPath,
            progressNotifier: progressNotifier,
          );
          var result = DatabaseInitResult(
            status: DatabaseStatus.applicationError,
            message: 'Η προσπάθεια ανοίγματος της βάσης ακυρώθηκε άμεσα από τον χρήστη.',
            details: 'Η λειτουργία σταμάτησε πριν ολοκληρωθεί το timeout της τρέχουσας προσπάθειας.',
            path: dbPath,
            originalExceptionText: e.toString(),
            stackTraceText: st.toString(),
          );
          if (probeDiagnostic != null && probeDiagnostic.trim().isNotEmpty) {
            result = result.copyWith(
              details: _mergeDetails(result.details, probeDiagnostic),
            );
          }
          if (abortDiagnostic.trim().isNotEmpty) {
            result = result.copyWith(
              details: _mergeDetails(result.details, abortDiagnostic),
            );
          }
          throw DatabaseInitException(result);
        }
        final retriable = e is TimeoutException || _looksLikeLockError(e);
        if (!retriable || attempt >= maxAttempts) {
          var result = DatabaseInitResult.fromException(e, dbPath, st);
          if (probeDiagnostic != null && probeDiagnostic.trim().isNotEmpty) {
            result = result.copyWith(
              details: _mergeDetails(result.details, probeDiagnostic),
            );
          }
          if (lastDiagnostic != null && lastDiagnostic.trim().isNotEmpty) {
            result = result.copyWith(
              details: _mergeDetails(result.details, lastDiagnostic),
            );
          }
          throw DatabaseInitException(result);
        }
      }
    }

    var fallbackResult = DatabaseInitResult.fromException(
      lastError ?? TimeoutException('Unknown database open timeout'),
      dbPath,
      lastStack,
    );
    if (probeDiagnostic != null && probeDiagnostic.trim().isNotEmpty) {
      fallbackResult = fallbackResult.copyWith(
        details: _mergeDetails(fallbackResult.details, probeDiagnostic),
      );
    }
    throw DatabaseInitException(fallbackResult);
  }

  Never _enrichSchemaValidationException(Object error) {
    if (error is DatabaseInitException && error.result.recoveryKind == null) {
      throw DatabaseInitException(
        error.result.copyWith(
          recoveryKind: DatabaseInitRecoveryKind.corruptedOrMigration,
        ),
      );
    }
    throw error;
  }

  /// Φρουρός έκδοσης σχήματος — και προς τις ΔΥΟ κατευθύνσεις, πριν από
  /// κάθε άνοιγμα που θα μπορούσε να αγγίξει το αρχείο.
  ///
  /// Αρχείο ΝΕΟΤΕΡΟ από την εφαρμογή: άμεση, ρητή αποτυχία με σαφές μήνυμα
  /// και αξιολόγηση υποβάθμισης — χωρίς διαγνωστικά πρόσβασης, χωρίς
  /// επαναδοκιμές, χωρίς να ανοίξει το αρχείο για εγγραφή.
  ///
  /// Αρχείο ΠΑΛΑΙΟΤΕΡΟ: πρώτα ο φρουρός των σταθμών — όσο άλλος υπολογιστής
  /// κρατά τη βάση ανοιχτή, η αναβάθμιση **απαγορεύεται** και δεν προσφέρεται
  /// διαφυγή. Αν κανείς άλλος δεν είναι μέσα, ζητείται συγκατάθεση για μόνιμη
  /// αναβάθμιση σε ΝΕΑ διαδρομή· η ίδια διαδρομή με την τελευταία επιτυχημένη
  /// (`getLastOpenedDatabasePath`) προχωρά σιωπηλά — δικλείδα για την
  /// καθημερινή βάση παραγωγής.
  Future<void> _requireSchemaVersionCompatibility(String dbPath) async {
    final profile = _lastDatabaseProfile;
    final fileVersion = profile?.userVersion;
    if (fileVersion == null || fileVersion <= 0) {
      // Έκδοση 0 σε αρχείο που ΕΧΕΙ ήδη τους πίνακες: το άνοιγμα θα το
      // περνούσε για καινούρια βάση και θα σταματούσε προσπαθώντας να τους
      // ξαναφτιάξει, με ωμό αγγλικό SQL. Το κενό αρχείο (νόμιμη δημιουργία
      // σχήματος) δηλώνει κι εκείνο 0 — γι' αυτό κρίνει το είδος, όχι ο
      // αριθμός μόνος του.
      if (profile?.kind == DatabaseFileKind.callLogger) {
        _rejectUnversionedDatabaseFile(dbPath);
      }
      return;
    }
    if (fileVersion > kDatabaseSchemaVersion) {
      await _rejectNewerDatabaseFile(dbPath, fileVersion);
    }
    if (fileVersion >= kDatabaseSchemaVersion) return;

    // Ο φρουρός των σταθμών προηγείται ΚΑΙ της δικλείδας της καθημερινής βάσης
    // ΚΑΙ της αποθηκευμένης συγκατάθεσης: η συγκατάθεση απαντά «θέλω να
    // αναβαθμιστεί αυτό το αρχείο», όχι «θέλω να αναβαθμιστεί τώρα που μέσα
    // δουλεύουν άλλοι».
    await _rejectSchemaUpgradeWhileOtherStationsHold(dbPath, fileVersion);

    final settings = SettingsService();
    final lastOpened = await settings.getLastOpenedDatabasePath();
    if (lastOpened != null && pathsReferToSameFile(lastOpened, dbPath)) {
      return;
    }

    var modifiedMs = 0;
    try {
      modifiedMs = File(dbPath).lastModifiedSync().millisecondsSinceEpoch;
    } catch (_) {}
    final identity = databaseContentIdentity(
      dbPath: dbPath,
      latestCallDate: profile?.latestCallDate,
      callCount: profile?.callCount,
      fileModifiedMs: modifiedMs,
    );
    final consented = await settings.getSchemaUpgradeConsentIdentity();
    if (consented != null && consented == identity) return;

    final fileName = dbPath.split(RegExp(r'[/\\]')).last.trim();
    final displayName = fileName.isEmpty ? dbPath : fileName;
    throw DatabaseInitException(
      DatabaseInitResult(
        status: DatabaseStatus.corruptedOrInvalid,
        message:
            'Το αρχείο «$displayName» έχει σχήμα έκδοσης $fileVersion. '
            'Η εφαρμογή χρησιμοποιεί την έκδοση $kDatabaseSchemaVersion. '
            'Το άνοιγμα θα αναβαθμίσει το αρχείο ΜΟΝΙΜΑ, χωρίς δυνατότητα '
            'επιστροφής σε προηγούμενη έκδοση.',
        details:
            'Διαδρομή: $dbPath\n'
            'Έκδοση αρχείου: $fileVersion\n'
            'Έκδοση εφαρμογής: $kDatabaseSchemaVersion',
        path: dbPath,
        recoveryKind: DatabaseInitRecoveryKind.schemaUpgradeConsent,
        technicalCode: '$fileVersion→$kDatabaseSchemaVersion',
      ),
    );
  }

  /// Απαγορεύει τη μόνιμη αναβάθμιση όσο άλλος σταθμός κρατά τη βάση.
  ///
  /// **Απαγόρευση, όχι προειδοποίηση.** Η αναβάθμιση δεν αναιρείται: σφραγίζει
  /// το αρχείο σε νέα έκδοση και αφήνει έξω κάθε εφαρμογή παλαιότερης έκδοσης.
  /// Ένα κουμπί «Συνέχεια παρ' όλα αυτά» εδώ θα μπορούσε μόνο να βλάψει.
  ///
  /// **Κανείς άλλος μέσα, καμία ενόχληση.** Όποιος δουλεύει μόνος δεν βλέπει
  /// τίποτα — η ροή συνεχίζει ακριβώς όπως πριν.
  Future<void> _rejectSchemaUpgradeWhileOtherStationsHold(
    String dbPath,
    int fileVersion,
  ) async {
    final probe = otherStationsProbeForTest ?? otherStationsHoldingDatabase;
    final holders = holdersStillReadingFile(
      await probe(),
      fileSchemaVersion: fileVersion,
    );
    if (holders.isEmpty) return;

    final now = DateTime.now();
    throw DatabaseInitException(
      DatabaseInitResult(
        status: DatabaseStatus.corruptedOrInvalid,
        message: schemaUpgradeBlockedMessage(
          fileVersion: fileVersion,
          appVersion: kDatabaseSchemaVersion,
          stationCount: holders.length,
        ),
        // ΜΟΝΟ η λίστα: η διαδρομή και οι δύο εκδόσεις λέγονται ήδη από το
        // μήνυμα και από το τμήμα «Διαδρομή» της οθόνης. Τυπωμένες και εδώ,
        // έσπρωχναν προς τα κάτω τη μόνη γραμμή που χρειάζεται ο άνθρωπος:
        // ποιον να κλείσει.
        details: describeStationsHoldingDatabase(holders, now: now),
        path: dbPath,
        recoveryKind:
            DatabaseInitRecoveryKind.schemaUpgradeBlockedByOtherStations,
        technicalCode: '$fileVersion→$kDatabaseSchemaVersion',
      ),
    );
  }

  /// Αρχείο με πίνακες αλλά χωρίς αριθμό έκδοσης: δεν ανοίγει ποτέ, και το
  /// λέει εδώ — στα ελληνικά και πριν αγγιχτεί οτιδήποτε.
  Never _rejectUnversionedDatabaseFile(String dbPath) {
    final fileName = dbPath.split(RegExp(r'[/\\]')).last.trim();
    final displayName = fileName.isEmpty ? dbPath : fileName;
    throw DatabaseInitException(
      DatabaseInitResult(
        status: DatabaseStatus.corruptedOrInvalid,
        message:
            'Το αρχείο «$displayName» έχει τους πίνακες της Καταγραφής '
            'Κλήσεων αλλά δεν δηλώνει έκδοση σχήματος. Δεν μπορεί να ανοίξει: '
            'η εφαρμογή το εκλαμβάνει ως καινούρια βάση και σταματά '
            'προσπαθώντας να δημιουργήσει πίνακες που ήδη υπάρχουν.',
        details:
            'Διαδρομή: $dbPath\n'
            'Έκδοση αρχείου: 0\n'
            'Έκδοση εφαρμογής: $kDatabaseSchemaVersion',
        path: dbPath,
        recoveryKind: DatabaseInitRecoveryKind.corruptedOrMigration,
        technicalCode: '0→$kDatabaseSchemaVersion',
      ),
    );
  }

  /// Το αρχείο γράφτηκε από νεότερη έκδοση: το άνοιγμα σταματά εδώ, με το
  /// αρχείο ανέγγιχτο. Η αξιολόγηση υποβάθμισης (σύγκριση πραγματικού
  /// σχήματος με το αναμενόμενο) γίνεται τώρα, ώστε τα κουμπιά διεξόδου να
  /// ξέρουν αν και γιατί (δεν) προσφέρεται υποβάθμιση.
  Future<Never> _rejectNewerDatabaseFile(String dbPath, int fileVersion) async {
    SchemaDowngradeAssessment? assessment;
    try {
      assessment = await assessSchemaDowngrade(
        dbPath,
        fileVersion: fileVersion,
      );
    } catch (_) {
      // Χωρίς αξιολόγηση η υποβάθμιση απλώς δεν προσφέρεται — το σφάλμα
      // παραμένει σαφές και οι υπόλοιπες διέξοδοι ισχύουν.
      assessment = null;
    }

    final fileName = dbPath.split(RegExp(r'[/\\]')).last.trim();
    final displayName = fileName.isEmpty ? dbPath : fileName;
    throw DatabaseInitException(
      DatabaseInitResult(
        status: DatabaseStatus.applicationError,
        message: schemaVersionMismatchUserMessage(
          fileName: displayName,
          fileUserVersion: fileVersion,
          appSchemaVersion: kDatabaseSchemaVersion,
        ),
        details:
            'Διαδρομή: $dbPath\n'
            'Έκδοση αρχείου: $fileVersion\n'
            'Έκδοση εφαρμογής: $kDatabaseSchemaVersion',
        path: dbPath,
        recoveryKind: DatabaseInitRecoveryKind.databaseNewerThanApp,
        technicalCode: '$fileVersion→$kDatabaseSchemaVersion',
        schemaDowngrade: assessment,
      ),
    );
  }

  /// Ταξινόμηση αρχείου πριν το άνοιγμα με version/onCreate — αποτρέπει εγγραφή
  /// σε ξένη βάση (π.χ. Λάμπας). Το [DatabaseFileKind.empty] επιτρέπει νόμιμη
  /// δημιουργία σχήματος σε νέο κενό αρχείο.
  ///
  /// Επιστρέφει το είδος που βρέθηκε. Τα [DatabaseFileKind.lamp],
  /// [DatabaseFileKind.hybrid], [DatabaseFileKind.incompleteCallLogger] και
  /// [DatabaseFileKind.unknown] απορρίπτονται με εξαίρεση. Το
  /// [DatabaseFileKind.undetermined] συνεχίζει χωρίς εξαίρεση (δεύτερη ευκαιρία
  /// μετά από καθαρισμό sidecars / βρόχος ανοίγματος).
  Future<DatabaseFileKind> _ensureCompatibleDatabaseFile(
    String dbPath, {
    DatabaseInitProgressNotifier? progressNotifier,
    bool isRetry = false,
  }) async {
    progressNotifier?.setStep(
      isRetry
          ? 'Έλεγχος τύπου αρχείου βάσης — δεύτερη προσπάθεια'
          : 'Έλεγχος τύπου αρχείου βάσης',
    );
    final profile = await profileDatabaseFile(dbPath);
    _lastDatabaseProfile = profile;
    final snapshot = profile.integritySnapshot;
    if (snapshot != null) progressNotifier?.annotateStep(snapshot.summary);
    final kind = profile.kind;
    if (kind == DatabaseFileKind.callLogger || kind == DatabaseFileKind.empty) {
      return kind;
    }

    if (kind == DatabaseFileKind.undetermined) {
      final reason = profile.failureReason?.trim();
      if (reason != null && reason.isNotEmpty) {
        progressNotifier?.setDiagnostic(
          'Ταξινόμηση αρχείου βάσης: αδυναμία ανάγνωσης — $reason',
        );
      }
      // Ο λόγος φαίνεται στο ίδιο το βήμα: αλλιώς η δεύτερη προσπάθεια που
      // ακολουθεί έμοιαζε με διπλή εγγραφή χωρίς εξήγηση.
      progressNotifier?.warnStep(
        reason != null && reason.isNotEmpty
            ? 'αδυναμία ανάγνωσης: $reason'
            : 'αδυναμία ανάγνωσης',
      );
      return kind;
    }

    final fileName = dbPath.split(RegExp(r'[/\\]')).last.trim();
    final displayName = fileName.isEmpty ? dbPath : fileName;

    final String message;
    final DatabaseInitRecoveryKind recoveryKind;
    switch (kind) {
      case DatabaseFileKind.lamp:
        message =
            'Το αρχείο «$displayName» είναι η βάση δεδομένων της Λάμπας. '
            'Η Καταγραφή Κλήσεων χρειάζεται το δικό της αρχείο βάσης '
            '(π.χ. call_logger.db).';
        recoveryKind = DatabaseInitRecoveryKind.wrongDatabaseLamp;
      case DatabaseFileKind.hybrid:
        message =
            'Το αρχείο «$displayName» περιέχει ταυτόχρονα πίνακες της '
            'Καταγραφής Κλήσεων και της Λάμπας — δεν μπορεί να χρησιμοποιηθεί '
            'από καμία από τις δύο εφαρμογές.';
        recoveryKind = DatabaseInitRecoveryKind.wrongDatabaseLamp;
      case DatabaseFileKind.incompleteCallLogger:
        final missing = profile.missingCoreTables.join(', ');
        message =
            'Το αρχείο «$displayName» είναι ελλιπής βάση της Καταγραφής '
            'Κλήσεων — λείπουν οι πίνακες: $missing.';
        recoveryKind = DatabaseInitRecoveryKind.wrongDatabaseUnknown;
      case DatabaseFileKind.legacyCallLogger:
        message =
            'Το αρχείο «$displayName»: '
            '${legacyGenerationDatabaseReason(profile.userVersion)}';
        recoveryKind = DatabaseInitRecoveryKind.wrongDatabaseUnknown;
      case DatabaseFileKind.unknown:
        message = profile.userVersion == 0
            ? 'Το αρχείο «$displayName» περιέχει πίνακες αλλά δηλώνει '
                  'έκδοση 0, οπότε δεν αναγνωρίζεται ως βάση της Καταγραφής '
                  'Κλήσεων.'
            : 'Το αρχείο «$displayName» δεν είναι βάση της Καταγραφής '
                  'Κλήσεων.';
        recoveryKind = DatabaseInitRecoveryKind.wrongDatabaseUnknown;
      case DatabaseFileKind.callLogger:
      case DatabaseFileKind.empty:
      case DatabaseFileKind.undetermined:
        // Καλύπτονται παραπάνω· το switch απαιτεί εξαντλητικότητα.
        message =
            'Το αρχείο «$displayName» δεν είναι βάση της Καταγραφής Κλήσεων.';
        recoveryKind = DatabaseInitRecoveryKind.wrongDatabaseUnknown;
    }

    throw DatabaseInitException(
      DatabaseInitResult(
        status: DatabaseStatus.corruptedOrInvalid,
        message: message,
        details: 'Διαδρομή: $dbPath',
        path: dbPath,
        recoveryKind: recoveryKind,
      ),
    );
  }

  /// Ό,τι πρέπει να ισχύει ΠΡΙΝ αγγίξει οτιδήποτε τη βάση — και πριν από τις
  /// μεταπτώσεις σχήματος, που κι εκείνες γράφουν.
  ///
  /// Η αποτυχία αλλαγής τρόπου ημερολογίου **δεν σταματά** την εκκίνηση: η
  /// βάση δουλεύει και σε WAL. Καταγράφεται όμως, γιατί μια βάση δικτύου που
  /// έμεινε σιωπηλά σε WAL είναι ακριβώς το επικίνδυνο σενάριο.
  static Future<void> _configureConnection(Database db, String dbPath) async {
    await applyDatabaseBusyTimeout(db, dbPath);
    final outcome = await applyDatabaseJournalMode(db, dbPath);
    if (outcome.applied) return;
    recordStartupNotice(
      'Τρόπος ημερολογίου βάσης',
      StateError(
        'Ζητήθηκε ${outcome.requested.name}, η βάση παρέμεινε '
        '${outcome.effective?.name ?? 'άγνωστο'}. '
        'Πιθανόν την κρατά ανοιχτή άλλη σύνδεση.',
      ),
    );
  }

  Future<int> _resolveDatabaseOpenTimeoutSeconds() async {
    try {
      final value = await SettingsService().catalogs
          .getDatabaseOpenTimeoutSeconds();
      if (value <= 0) return AppConfig.databaseOpenTimeoutSeconds;
      return value;
    } catch (_) {
      return AppConfig.databaseOpenTimeoutSeconds;
    }
  }

  Future<int> _resolveDatabaseOpenMaxAttempts() async {
    try {
      final value = await SettingsService().catalogs
          .getDatabaseOpenMaxAttempts();
      if (value <= 0) return AppConfig.databaseOpenMaxAttempts;
      return value;
    } catch (_) {
      return AppConfig.databaseOpenMaxAttempts;
    }
  }

  Future<Database> _openWithTimeout({
    required String targetPath,
    required bool singleInstance,
    required int timeoutSeconds,
    required int attempt,
    required int maxAttempts,
    DatabaseInitProgressNotifier? progressNotifier,
  }) async {
    // Η ρύθμιση του χρήστη περνά από το δάπεδο της αναμονής κλειδώματος:
    // ανοίγματα που παρατούσαν πριν τελειώσει η αναμονή εμφανίζονταν ως
    // «η βάση δεν απάντησε», ενώ η βάση απλώς ήταν στιγμιαία πιασμένη.
    final openBudget = resolveDatabaseOpenTimeout(
      targetPath,
      configuredSeconds: timeoutSeconds,
    );
    final safeTimeout = openBudget.inSeconds;
    var remaining = safeTimeout;
    progressNotifier?.setStep(
      databaseOpenCountdownLabel(remaining),
      secondsRemaining: remaining,
    );

    Timer? countdownTimer;
    if (safeTimeout > 1 && progressNotifier != null) {
      countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        remaining -= 1;
        if (remaining < 0) {
          remaining = 0;
        }
        progressNotifier.setStep(
          databaseOpenCountdownLabel(remaining),
          secondsRemaining: remaining,
        );
      });
    }

    try {
      if (testSimulatedRetriableOpenFailures > 0) {
        testSimulatedRetriableOpenFailures--;
        throw TimeoutException(
          'simulated retriable open failure (attempt $attempt/$maxAttempts)',
        );
      }
      final openFuture = openDatabase(
        targetPath,
        version: kDatabaseSchemaVersion,
        // Πριν από κάθε δημιουργία ή μετάπτωση σχήματος: κι εκείνες γράφουν,
        // κι εκείνες θα έβρισκαν τη βάση πιασμένη από άλλο μηχάνημα.
        onConfigure: (db) => _configureConnection(db, targetPath),
        onCreate: onDatabaseCreate,
        onUpgrade: onDatabaseUpgradeSquashed,
        onDowngrade: onDatabaseDowngradeSquashed,
        singleInstance: singleInstance,
        onOpen: applyLexiconOpenNormalizations,
      );
      final timeoutFuture = openFuture.timeout(
        openBudget,
        onTimeout: () {
          throw TimeoutException(
            'openDatabase timed out after ${safeTimeout}s '
            '(attempt $attempt/$maxAttempts)',
          );
        },
      );
      final abortFuture = (_userAbortCompleter ??= Completer<Never>()).future;
      return await Future.any<Database>(<Future<Database>>[
        timeoutFuture,
        abortFuture,
      ]);
    } finally {
      countdownTimer?.cancel();
      progressNotifier?.clearCountdown();
    }
  }

  bool _looksLikeLockError(Object error) {
    final lower = error.toString().toLowerCase();
    return lower.contains('database is locked') ||
        lower.contains('sqlite_busy') ||
        lower.contains('sharing violation') ||
        lower.contains('unable to open database file');
  }

  String _mergeDetails(String? current, String diagnostic) {
    final c = current?.trim() ?? '';
    final d = diagnostic.trim();
    if (d.isEmpty) return c;
    if (c.isEmpty) return d;
    return '$c\n\n$kDiagnosticsSectionMarker\n$d';
  }

  /// Επαληθεύει ότι υπάρχει ο πίνακας `calls`. Αλλιώς ρίχνει [DatabaseInitException].
  static Future<void> validateSchema(Database db, String dbPath) async {
    return validateDatabaseSchema(db, dbPath);
  }

  /// Δημιουργεί νέο αρχείο βάσης στο [filePath] με το τρέχον σχήμα.
  Future<void> createNewDatabaseFile(String filePath) async {
    final db = await openDatabase(
      filePath,
      version: kDatabaseSchemaVersion,
      onConfigure: (db) => _configureConnection(db, filePath),
      onCreate: onDatabaseCreate,
      onUpgrade: onDatabaseUpgradeSquashed,
      onDowngrade: onDatabaseDowngradeSquashed,
      singleInstance: false,
      onOpen: applyLexiconOpenNormalizations,
    );
    await db.close();
  }

  /// Ελέγχει υγεία βάσης: ύπαρξη πίνακα 'calls' (και βασικών πινάκων).
  Future<DatabaseInitResult> checkDatabaseHealth() async {
    try {
      final db = await database;
      final r = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='calls'",
      );
      if (r.isEmpty) {
        return const DatabaseInitResult(
          status: DatabaseStatus.corruptedOrInvalid,
          message: 'Η βάση φαίνεται κατεστραμμένη ή μη έγκυρη.',
          details: 'Λείπει ο πίνακας calls.',
        );
      }
      return DatabaseInitResult.success();
    } catch (e, st) {
      return DatabaseInitResult.fromException(e, null, st);
    }
  }
}
