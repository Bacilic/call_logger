import 'dart:async';

import 'package:sqflite_common/sqflite.dart';

import 'database_busy_timeout.dart';
import 'database_integrity_probe.dart';
import 'database_schema_version.dart';
import 'settings_repository.dart';
import 'timeout_database.dart';

/// Κατηγορία αρχείου SQLite ως προς την εφαρμογή Καταγραφή Κλήσεων / Λάμπα.
enum DatabaseFileKind {
  /// Βάση της Καταγραφής Κλήσεων (πλήρες βασικό σχήμα).
  callLogger,

  /// Βάση της Λάμπας (παλιά βάση εξοπλισμού).
  lamp,

  /// Υβρίδιο: πίνακες Καταγραφής και Λάμπας στο ίδιο αρχείο.
  hybrid,

  /// Υπάρχει `calls` αλλά λείπουν βασικοί πίνακες Καταγραφής.
  incompleteCallLogger,

  /// Βάση της Καταγραφής Κλήσεων **από πριν την εφαρμογή 1.0** (παλιά
  /// αρίθμηση, ως την 84). Δεν ανοίγει ούτε επαναφέρεται: μετατρέπεται μία
  /// φορά με το `tool/convert_to_v1.dart`.
  legacyCallLogger,

  /// Έγκυρο SQLite χωρίς πίνακες χρήστη (νόμιμη δημιουργία σχήματος).
  empty,

  /// Άγνωστο / άσχετο σχήμα.
  unknown,

  /// Το αρχείο δεν μπόρεσε να ανοίξει για ανάγνωση, άρα δεν ταξινομείται.
  undetermined,
}

/// Βάση με αριθμό έκδοσης αλλά χωρίς το σήμα της νέας γενιάς: γράφτηκε από
/// εφαρμογή πριν από την 1.0, όταν η αρίθμηση έφτανε ως την 84.
///
/// Το κενό αρχείο (έκδοση 0) δεν είναι παλιά βάση — είναι νόμιμη δημιουργία.
bool isLegacyGenerationDatabase({
  required int? userVersion,
  required int? applicationId,
}) => (userVersion ?? 0) > 0 && applicationId != kDatabaseApplicationId;

/// Η μία πρόταση που εξηγεί γιατί δεν ανοίγει μια βάση από πριν την 1.0 —
/// ίδια στο άνοιγμα, στην επαναφορά και στα αντίγραφα ασφαλείας.
String legacyGenerationDatabaseReason(int? userVersion) =>
    'Είναι βάση από πριν την εφαρμογή 1.0 (έκδοση ${userVersion ?? '?'} της '
    'παλιάς αρίθμησης). Η εφαρμογή 1.0 δεν την ανοίγει: μετατρέπεται μία '
    'φορά σε v1 με το εργαλείο μετατροπής.';

/// Βασικοί πίνακες σχήματος Καταγραφής Κλήσεων.
const List<String> kCallLoggerCoreTables = <String>[
  'calls',
  'users',
  'phones',
  'equipment',
  'departments',
  'categories',
  'tasks',
];

/// Πίνακες που υπάρχουν μόνο στη βάση Λάμπας (όχι στην Καταγραφή Κλήσεων).
const List<String> kLampSignatureTables = <String>[
  'owners',
  'offices',
  'data_issues',
];

/// Μια μέτρηση του προφίλ που μπορεί να μην έγινε.
///
/// Υπάρχει επειδή το `null` δεν αρκεί: σε φθαρμένη βάση το πλήθος κλήσεων
/// βγαίνει `null` επειδή **δεν διαβάστηκε**, ενώ σε υγιή άδεια βάση η
/// τελευταία κλήση βγαίνει `null` επειδή **δεν υπάρχει καμία**. Μετρημένο
/// 14/09/2026: στην ίδια φθαρμένη βάση οι κλήσεις και οι υπάλληλοι γύρισαν
/// `null`, ενώ ο εξοπλισμός γύρισε 400 και τα τηλέφωνα 0.
enum DatabaseProfileMetric {
  calls,
  users,
  phones,
  equipment,
  departments,
  latestCall,
}

/// Προφίλ αρχείου βάσης από ένα πέρασμα μόνο-ανάγνωσης.
class DatabaseFileProfile {
  const DatabaseFileProfile({
    required this.kind,
    this.missingCoreTables = const <String>[],
    this.hasLampSignature = false,
    this.userVersion,
    this.callCount,
    this.userCount,
    this.phoneCount,
    this.equipmentCount,
    this.departmentCount,
    this.latestCallDate,
    this.latestAuditAt,
    this.failureReason,
    this.hasDebugScenarioSignature = false,
    this.contentIntegrity = DatabaseIntegrityStatus.inconclusive,
    this.integrityDetail,
    this.integritySnapshot,
    this.unreadableMetrics = const <DatabaseProfileMetric>{},
  });

  final DatabaseFileKind kind;
  final List<String> missingCoreTables;
  final bool hasLampSignature;
  final int? userVersion;
  final int? callCount;
  final int? userCount;
  final int? phoneCount;
  final int? equipmentCount;
  final int? departmentCount;
  final String? latestCallDate;

  /// Πότε γράφτηκε τελευταία φορά **οτιδήποτε** σε αυτή τη βάση, κατά το
  /// Ιστορικό της εφαρμογής.
  ///
  /// Συμπληρώνει το [latestCallDate], δεν το αντικαθιστά: καθένα από τα δύο
  /// είναι τυφλό σε ένα σενάριο. Μια βάση όπου δουλεύεται μόνο ο Κατάλογος δεν
  /// αποκτά ποτέ νεότερη κλήση, ενώ το Ιστορικό καθαρίζεται περιοδικά και
  /// μπορεί να μείνει άδειο. «Πότε δούλεψε κάποιος εδώ» το απαντά **η πιο
  /// πρόσφατη από τις δύο**.
  final DateTime? latestAuditAt;

  final String? failureReason;

  /// True όταν το περιεχόμενο φέρει την υπογραφή του σπορέα «Σενάρια
  /// σφαλμάτων» — τα δεδομένα είναι τεχνητά, όποιο όνομα κι αν έχει το αρχείο.
  final bool hasDebugScenarioSignature;

  /// Τι απάντησε το ίδιο το SQLite για το **περιεχόμενο** του αρχείου.
  ///
  /// Ξεχωριστό ερώτημα από το [kind], και δεν το επηρεάζει: οι πίνακες μπορεί
  /// να είναι όλοι στη θέση τους ενώ οι σελίδες από κάτω έχουν αλλοιωθεί. Η
  /// προεπιλογή είναι [DatabaseIntegrityStatus.inconclusive] — «δεν ρωτήθηκε»
  /// και «δεν απαντήθηκε» αξίζουν την ίδια επιφύλαξη, και καμία από τις δύο
  /// δεν είναι απόδειξη ζημιάς.
  final DatabaseIntegrityStatus contentIntegrity;

  /// Το **ωμό** κείμενο του SQLite όταν βρέθηκε φθορά. Δεν μεταφράζεται και
  /// δεν συνοψίζεται: είναι η μόνη πρόταση που λέει τι ακριβώς χάλασε.
  final String? integrityDetail;

  /// Πόσο κόστισε το στιγμιότυπο του ελέγχου ακεραιότητας — για το ημερολόγιο
  /// εκκίνησης, ώστε σε κάθε μηχάνημα να φαίνεται πόσο κράτησε το κλείδωμα.
  final DatabaseSnapshotStats? integritySnapshot;

  /// Ποιες μετρήσεις δεν απαντήθηκαν επειδή το αρχείο αντιστάθηκε.
  ///
  /// Χωριστό από την τιμή τους: η οθόνη πρέπει να ξεχωρίσει το «κενό» από το
  /// «δεν διαβάζεται», γιατί πάνω σε αυτή τη διαφορά κρίνεται η επαναφορά.
  final Set<DatabaseProfileMetric> unreadableMetrics;

  /// `true` όταν αυτή η μέτρηση απέτυχε — όχι όταν απλώς βγήκε άδεια.
  bool isUnreadable(DatabaseProfileMetric metric) =>
      unreadableMetrics.contains(metric);

  /// `true` μόνο όταν υπάρχει **απόδειξη** φθοράς — ποτέ από σιωπή.
  bool get contentIsCorrupt =>
      contentIntegrity == DatabaseIntegrityStatus.corrupt;
}

/// Ταξινομεί αρχείο `.db` με άνοιγμα **μόνο για ανάγνωση** (χωρίς version /
/// onCreate / onUpgrade / onDowngrade / onOpen) — καμία εγγραφή στο αρχείο.
///
/// Σε αποτυχία ανοίγματος/ανάγνωσης επιστρέφει [DatabaseFileKind.undetermined]
/// αντί να πετάει ωμό σφάλμα SQLite.
Future<DatabaseFileKind> classifyDatabaseFile(String dbPath) async {
  final result = await classifyDatabaseFileWithReason(dbPath);
  return result.kind;
}

/// Όπως [classifyDatabaseFile], με προαιρετικό λόγο αποτυχίας όταν η
/// ταξινόμηση δεν ολοκληρώθηκε.
Future<({DatabaseFileKind kind, String? failureReason})>
classifyDatabaseFileWithReason(String dbPath) async {
  final profile = await profileDatabaseFile(dbPath);
  return (kind: profile.kind, failureReason: profile.failureReason);
}

/// Πόσο περιμένει ολόκληρη η ταξινόμηση πριν τα παρατήσει.
///
/// ΔΕΝ είναι άθροισμα των επιμέρους ορίων: εννέα ερωτήματα επί δέκα δευτερόλεπτα
/// το καθένα θα κρατούσαν την οθόνη εκκίνησης ενάμισι λεπτό. Σε υγιή βάση — ακόμη και
/// δικτυακή — η ταξινόμηση τελειώνει σε δευτερόλεπτα.
///
/// Προκύπτει από την αναμονή κλειδώματος της διαδρομής, όχι από σταθερά: σταθερή
/// τιμή ίση με την αναμονή θα έκοβε την ταξινόμηση τη στιγμή που η βάση ελευθερώνεται.
Duration resolveDatabaseProfileTimeout(String dbPath) =>
    minimumWaitBudget(dbPath);

/// Πώς ανοίγει η σύνδεση ταξινόμησης — εναλλάξιμο μόνο σε ελέγχους.
typedef ReadOnlyDatabaseOpener = Future<Database> Function(String dbPath);

Future<Database> _openReadOnly(String dbPath) =>
    openDatabase(dbPath, readOnly: true, singleInstance: false);

/// Διαβάζει το αρχείο μία φορά (read-only) και επιστρέφει πλήρες προφίλ.
///
/// **Δεν κρεμάει ποτέ.** Σε κοινόχρηστη βάση που κρατά κλειδωμένη άλλος σταθμός,
/// κάθε ερώτημα μπορεί να περιμένει για πάντα — και μαζί του η οθόνη εκκίνησης, χωρίς
/// μήνυμα και χωρίς διέξοδο (αναφορά 21/09/2026). Δύο φύλακες, γιατί το κρέμασμα
/// μπορεί να συμβεί και πριν φτάσει το πρώτο ερώτημα:
/// ο [kDatabaseProfileTimeout] στη **διαδικασία** και ο `guardDatabaseWithTimeout` σε
/// **κάθε ερώτημα**, όπως σε κάθε άλλη σύνδεση σε δικτυακή βάση.
///
/// Η αναμονή **δεν είναι απόδειξη ζημιάς**: το αποτέλεσμα είναι
/// [DatabaseFileKind.undetermined] με γραμμένο τον λόγο, και η εκκίνηση
/// συνεχίζει στους δικούς της φύλακες (διαγνωστικός έλεγχος, άνοιγμα με όριο
/// χρόνου και επαναλήψεις), που ξέρουν να δείξουν μήνυμα.
Future<DatabaseFileProfile> profileDatabaseFile(
  String dbPath, {
  Duration? timeout,
  ReadOnlyDatabaseOpener? openReadOnly,
}) async {
  final budget = timeout ?? resolveDatabaseProfileTimeout(dbPath);
  Database? db;
  try {
    final open = openReadOnly ?? _openReadOnly;
    final opened = await open(dbPath).timeout(budget);
    // Κάθε ερώτημα αποκτά όριο όταν η βάση ζει στο δίκτυο.
    db = guardDatabaseWithTimeout(opened);
    // Όλα τα ερωτήματα μαζί έχουν ΕΝΑ όριο: εννέα επιμέρους ορίων θα
    // αθροίζονταν σε ενάμισι λεπτό αναμονής μπροστά στα μάτια του χρήστη.
    return await _collectProfile(db, dbPath).timeout(budget);
  } on TimeoutException {
    // Γραμμένο για τα μάτια του χρήστη: αυτός ο λόγος φτάνει στην οθόνη
    // εκκίνησης ως διαγνωστικό μήνυμα.
    return DatabaseFileProfile(
      kind: DatabaseFileKind.undetermined,
      failureReason:
          'η βάση δεν απάντησε μέσα σε ${budget.inSeconds} δευτερόλεπτα. Συνήθως την κρατά άλλος '
          'υπολογιστής ή έχει χαθεί η πρόσβαση στον φάκελό της.',
    );
  } catch (e) {
    return DatabaseFileProfile(
      kind: DatabaseFileKind.undetermined,
      failureReason: e.toString(),
    );
  } finally {
    // Το κλείσιμο δεν επιτρέπεται να κρεμάσει ότι μόλις γλίτωσε το όριο: συνδεδεμένη
    // σύνδεση που μένει ανοιχτή κρατά κλείδωμα και εμποδίζει τους υπόλοιπους.
    if (db != null && db.isOpen) {
      try {
        await db.close().timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
  }
}

/// Ο έλεγχος ακεραιότητας δεν επιτρέπεται να ρίξει την ταξινόμηση ούτε να την
/// κρεμάσει.
///
/// Δύο ξεχωριστοί κίνδυνοι, μία απάντηση: σε κοινόχρηστη βάση δικτύου το
/// ερώτημα μπορεί να αργήσει πολύ, και σε κλειδωμένη ή χωρίς δικαιώματα
/// μπορεί να πετάξει. Καμία από τις δύο περιπτώσεις **δεν** είναι απόδειξη
/// ζημιάς — γι' αυτό και οι δύο καταλήγουν σε `inconclusive` και ο χρήστης
/// δεν βλέπει τίποτα. Μόνο ρητό «malformed» από το SQLite μετρά.
///
/// Ρωτά με τη **διαδρομή** και όχι πάνω στην ανοιχτή σύνδεση ταξινόμησης: ο
/// έλεγχος γίνεται σε στιγμιότυπο, ώστε σε κοινόχρηστη βάση να μη διαβάζεται
/// ολόκληρο το αρχείο σελίδα-σελίδα μέσα από το δίκτυο (20 δευτερόλεπτα με
/// δεύτερο σταθμό ανοιχτό, μετρημένο 23/09/2026).
Future<DatabaseIntegrityOutcome> _readIntegrityQuietly(String dbPath) async {
  try {
    return await runDatabaseIntegrityProbe(dbPath);
  } catch (_) {
    return const DatabaseIntegrityOutcome(
      status: DatabaseIntegrityStatus.inconclusive,
    );
  }
}

/// `true` όταν ο πίνακας `equipment` έχει τη μορφή της Λάμπας.
Future<bool> _hasLampShapedEquipment(Database db) async {
  try {
    final columns = await db.rawQuery('PRAGMA table_info(equipment)');
    final names = <String>{
      for (final row in columns)
        ((row['name'] as String?)?.trim().toLowerCase() ?? ''),
    }..removeWhere((name) => name.isEmpty);
    if (names.contains('code_equipment')) return false;
    return names.contains('code');
  } catch (_) {
    return false;
  }
}

/// Μετρά, και **καταγράφει** την αποτυχία αντί να τη σβήνει σε `null`.
Future<int?> _tryCount(
  Database db,
  String table,
  DatabaseProfileMetric metric,
  Set<DatabaseProfileMetric> unreadable,
) async {
  try {
    final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM $table');
    if (rows.isEmpty) {
      unreadable.add(metric);
      return null;
    }
    final value = rows.first['c'];
    if (value is int) return value;
    final parsed = int.tryParse('$value');
    if (parsed == null) unreadable.add(metric);
    return parsed;
  } catch (_) {
    unreadable.add(metric);
    return null;
  }
}

Future<bool> _tryHasDebugScenarioSignature(Database db) async {
  try {
    final rows = await db.rawQuery(
      'SELECT value FROM app_settings WHERE key = ? LIMIT 1',
      [kDebugScenarioSignatureSettingKey],
    );
    if (rows.isEmpty) return false;
    final value = (rows.first['value'] as String?)?.trim() ?? '';
    return value.isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// Η πιο πρόσφατη κλήση — ή `null`, που εδώ έχει **δύο** πιθανές σημασίες.
///
/// Κενό αποτέλεσμα σημαίνει «καμία κλήση» και είναι έγκυρη απάντηση· μόνο η
/// εξαίρεση σημαίνει «δεν διαβάστηκε».
/// Πότε γράφτηκε τελευταία φορά κάτι στο Ιστορικό αυτής της βάσης.
///
/// Δεν σημειώνει «μη αναγνώσιμο» σε αποτυχία: το Ιστορικό είναι συμπληρωματικό
/// στοιχείο ηλικίας, όχι μετρικό που δείχνεται σε πίνακα — μια βάση παλαιού
/// σχήματος χωρίς `audit_log` δεν είναι ελλιπής, απλώς δεν έχει να πει κάτι.
Future<DateTime?> _tryLatestAuditAt(Database db) async {
  try {
    final rows = await db.rawQuery('SELECT MAX(timestamp) AS v FROM audit_log');
    if (rows.isEmpty) return null;
    return DateTime.tryParse('${rows.first['v'] ?? ''}');
  } catch (_) {
    return null;
  }
}

Future<String?> _tryLatestCallDate(
  Database db,
  Set<DatabaseProfileMetric> unreadable,
) async {
  try {
    final rows = await db.rawQuery('SELECT MAX(date) AS d FROM calls');
    if (rows.isEmpty) return null;
    final value = (rows.first['d'] as String?)?.trim() ?? '';
    return value.isEmpty ? null : value;
  } catch (_) {
    unreadable.add(DatabaseProfileMetric.latestCall);
    return null;
  }
}

/// Τα ερωτήματα της ταξινόμησης, πάνω σε ήδη ανοιχτή και φυλαγμένη σύνδεση.
///
/// Ξεχωριστή από την [profileDatabaseFile] ώστε να μπορεί να μπει συνολικό όριο
/// χρόνου γύρω τους — και να κλείσει η σύνδεση αμέσως μόλις λήξει.
Future<DatabaseFileProfile> _collectProfile(Database db, String dbPath) async {
  final tableRows = await db.rawQuery(
    "SELECT name FROM sqlite_master "
    "WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%'",
  );
  final tables = <String>{
    for (final row in tableRows)
      ((row['name'] as String?)?.trim().toLowerCase() ?? ''),
  }..removeWhere((name) => name.isEmpty);

  // Διαβάζουμε το user_version ως μέρος της ταξινόμησης (χωρίς εγγραφή).
  final versionRows = await db.rawQuery('PRAGMA user_version');
  final userVersion = versionRows.isEmpty
      ? null
      : versionRows.first['user_version'] as int?;
  final applicationIdRows = await db.rawQuery('PRAGMA application_id');
  final applicationId = applicationIdRows.isEmpty
      ? null
      : applicationIdRows.first['application_id'] as int?;

  final hasCalls = tables.contains('calls');
  final lampTableHits = kLampSignatureTables
      .where((name) => tables.contains(name))
      .length;
  // Η Λάμπα μπορεί να αναγνωριστεί ΚΑΙ από μόνο τον `equipment`: το δικό της
  // έχει κλειδί `code`, ενώ ο ομώνυμος πίνακας της Καταγραφής έχει πάντα
  // `code_equipment`. Χωρίς αυτόν τον έλεγχο ένα απόσπασμα της Λάμπας με
  // μόνο τον εξοπλισμό θα περνούσε ως «άγνωστο σχήμα».
  final hasLampShapedEquipment = tables.contains('equipment')
      ? await _hasLampShapedEquipment(db)
      : false;
  final hasLampSignature = lampTableHits >= 2 || hasLampShapedEquipment;

  if (hasCalls && hasLampSignature) {
    return DatabaseFileProfile(
      kind: DatabaseFileKind.hybrid,
      hasLampSignature: true,
      userVersion: userVersion,
    );
  }

  if (hasLampSignature) {
    return DatabaseFileProfile(
      kind: DatabaseFileKind.lamp,
      hasLampSignature: true,
      userVersion: userVersion,
    );
  }

  if (hasCalls) {
    final missing = kCallLoggerCoreTables
        .where((name) => !tables.contains(name))
        .toList(growable: false);
    if (missing.isNotEmpty) {
      return DatabaseFileProfile(
        kind: DatabaseFileKind.incompleteCallLogger,
        missingCoreTables: missing,
        userVersion: userVersion,
      );
    }
    if (isLegacyGenerationDatabase(
      userVersion: userVersion,
      applicationId: applicationId,
    )) {
      return DatabaseFileProfile(
        kind: DatabaseFileKind.legacyCallLogger,
        userVersion: userVersion,
      );
    }
  } else {
    if (tables.isNotEmpty) {
      return DatabaseFileProfile(
        kind: DatabaseFileKind.unknown,
        userVersion: userVersion,
      );
    }
    return DatabaseFileProfile(
      kind: DatabaseFileKind.empty,
      userVersion: userVersion,
    );
  }

  // Το σχήμα στέκει. Απομένει το ερώτημα που κανένας έλεγχος πινάκων δεν
  // απαντά: στέκει και το ΠΕΡΙΕΧΟΜΕΝΟ; Ρωτιέται εδώ γιατί κάθε ροή που
  // κρίνει βάση περνά από αυτό το σημείο — η
  // επαναφορά, η απογραφή αντιγράφου, η αλλαγή αρχείου, η εκκίνηση. Ένας
  // έλεγχος παραπάνω εδώ σημαίνει ότι καμία από αυτές δεν μπορεί να τον
  // ξεχάσει.
  final integrity = await _readIntegrityQuietly(dbPath);

  // Πλήρες βασικό σχήμα: συμπληρώνουμε τα πλήθη που τροφοδοτούν τις
  // προειδοποιήσεις κατάστασης βάσης και τη σύγκριση αντιγράφων.
  //
  // Κάθε μέτρηση που αποτυγχάνει καταγράφεται ονομαστικά: η οθόνη δεν
  // μπορεί να ξεχωρίσει το «κενό» από το «δεν διαβάζεται» αν φτάσει εκεί
  // μόνο ένα `null`.
  final unreadable = <DatabaseProfileMetric>{};
  final calls = await _tryCount(
    db,
    'calls',
    DatabaseProfileMetric.calls,
    unreadable,
  );
  final users = await _tryCount(
    db,
    'users',
    DatabaseProfileMetric.users,
    unreadable,
  );
  final phones = await _tryCount(
    db,
    'phones',
    DatabaseProfileMetric.phones,
    unreadable,
  );
  final equipment = await _tryCount(
    db,
    'equipment',
    DatabaseProfileMetric.equipment,
    unreadable,
  );
  final departments = await _tryCount(
    db,
    'departments',
    DatabaseProfileMetric.departments,
    unreadable,
  );
  final latest = await _tryLatestCallDate(db, unreadable);
  final latestAudit = await _tryLatestAuditAt(db);

  return DatabaseFileProfile(
    kind: DatabaseFileKind.callLogger,
    userVersion: userVersion,
    contentIntegrity: integrity.status,
    integrityDetail: integrity.rawMessage,
    integritySnapshot: integrity.snapshot,
    unreadableMetrics: Set.unmodifiable(unreadable),
    callCount: calls,
    userCount: users,
    phoneCount: phones,
    equipmentCount: equipment,
    departmentCount: departments,
    latestCallDate: latest,
    latestAuditAt: latestAudit,
    hasDebugScenarioSignature: tables.contains('app_settings')
        ? await _tryHasDebugScenarioSignature(db)
        : false,
  );
}
