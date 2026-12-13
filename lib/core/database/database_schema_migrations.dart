// Το άνοιγμα της βάσης ως προς την έκδοση σχήματος: δημιουργία, αναβάθμιση,
// άρνηση νεότερης.
//
// Με την εφαρμογή 1.0 η αρίθμηση ξεκίνησε από την αρχή (v1) και η αλυσίδα των
// βημάτων αναβάθμισης άδειασε. Οι βάσεις πριν από την 1.0 δεν φτάνουν ποτέ
// εδώ: τις αρνείται η ταξινόμηση του αρχείου, και μετατρέπονται μία φορά με
// το `tool/convert_to_v1.dart`.

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'database_file_classifier.dart';
import 'database_init_result.dart';
import 'database_v1_schema.dart';

// Ο αριθμός ζει σε δικό του αρχείο χωρίς imports, ώστε το εργαλείο
// δημοσίευσης να μην σέρνει από εδώ ολόκληρο το Flutter. Προωθείται για να
// συνεχίσει να διαβάζεται από όσους τον έπαιρναν πάντα από αυτό το αρχείο.
export 'database_schema_version.dart' show kDatabaseSchemaVersion;

/// Επαληθεύει ότι υπάρχουν όλοι οι [kCallLoggerCoreTables].
/// Αλλιώς ρίχνει [DatabaseInitException] με ονομαστική λίστα ελλείψεων.
Future<void> validateDatabaseSchema(Database db, String dbPath) async {
  final tableRows = await db.rawQuery(
    "SELECT name FROM sqlite_master "
    "WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
  );
  final tables = <String>{
    for (final row in tableRows)
      ((row['name'] as String?)?.trim().toLowerCase() ?? ''),
  }..removeWhere((name) => name.isEmpty);

  final missing = kCallLoggerCoreTables
      .where((name) => !tables.contains(name))
      .toList(growable: false);
  if (missing.isEmpty) return;

  final fileName = p.basename(dbPath);
  throw DatabaseInitException(
    DatabaseInitResult.corruptedOrInvalid(
      dbPath,
      'Το αρχείο «$fileName» είναι ελλιπής βάση της Καταγραφής Κλήσεων — '
      'λείπουν οι πίνακες: ${missing.join(', ')}.',
    ),
  );
}

/// Δημιουργία σχήματος: όλοι οι πίνακες της τρέχουσας έκδοσης σε μία δημιουργία.
Future<void> onDatabaseCreate(Database db, int version) async {
  await applyDatabaseV1Schema(db);
}

/// Μήνυμα αναντιστοιχίας user_version (αρχείο) έναντι έκδοσης σχήματος εφαρμογής.
///
/// Όταν το αρχείο είναι ΝΕΟΤΕΡΟ από την εφαρμογή, το πιθανότερο αίτιο είναι
/// ξεχασμένο παλαιότερο αντίγραφο της εφαρμογής που ανοίγει βάση ήδη
/// αναβαθμισμένη από νεότερη εγκατάσταση. Η πρώτη διέξοδος που ονομάζεται
/// είναι η αναβάθμιση της ίδιας της εφαρμογής — η μόνη που λύνει την αιτία
/// αντί να την παρακάμπτει· οι υπόλοιπες ακολουθούν ως υποχωρήσεις.
String schemaVersionMismatchUserMessage({
  required String fileName,
  required int fileUserVersion,
  required int appSchemaVersion,
}) {
  final header =
      'Το αρχείο της βάσης σας $fileName είναι στην έκδοση '
      '$fileUserVersion. Η εφαρμογή τρέχει την έκδοση $appSchemaVersion';

  if (fileUserVersion > appSchemaVersion) {
    // Υποβάθμιση: ΔΕΝ υπάρχει «script μετασχηματισμού» προς τα πίσω — οι
    // πραγματικές διέξοδοι είναι η νεότερη εγκατάσταση ή η υποβάθμιση,
    // όταν το επιτρέπει η σύγκριση σχήματος.
    return '$header — δεν μπορεί να ανοίξει βάση νεότερης έκδοσης.\n\n'
        'Πιθανότερο αίτιο: τρέχετε παλαιότερο αντίγραφο της εφαρμογής, ενώ '
        'ένα νεότερο έχει ήδη αναβαθμίσει αυτή τη βάση.\n\n'
        'Μπορείτε να:\n'
        '• Αναβαθμίσετε την εφαρμογή — αν υπάρχει έτοιμο πακέτο στον φάκελο '
        'ενημερώσεων, η αναβάθμιση προσφέρεται με κουμπί στον διάλογο '
        'ανάκαμψης. Είναι η μόνη διέξοδος που λύνει την αιτία.\n'
        '• Ανοίξετε τη βάση με τη νεότερη εγκατάσταση της εφαρμογής — στην '
        'κάρτα «Αντίγραφα της εφαρμογής» (Ρυθμίσεις → Βάση Δεδομένων) '
        'φαίνεται ποιες εγκαταστάσεις υπάρχουν στον υπολογιστή.\n'
        '• Επιλέξετε άλλο αρχείο βάσης (μέσα από τις ρυθμίσεις).\n'
        '• Επαναφέρετε τη βάση από αντίγραφο ασφαλείας.\n'
        '• Υποβαθμίσετε τη βάση — ή αντίγραφό της — στην έκδοση της '
        'εφαρμογής, εφόσον προσφέρεται.';
  }

  return '$header.\n\n'
      'Μπορείτε να:\n'
      '• Μετασχηματίσετε την βάση σας στη σωστή έκδοση με κάποιο script.\n'
      '• Να εντοπίσετε το σωστό αρχείο βάσης (μέσα από τις ρυθμίσεις).\n'
      '• Να δημιουργήσετε μια νέα βάση χωρίς δεδομένα (μέσα από τις ρυθμίσεις).';
}

/// Αναβάθμιση σχήματος από παλαιότερη έκδοση της νέας αρίθμησης.
///
/// **Η αλυσίδα είναι άδεια:** η v1 είναι η πρώτη έκδοση. Κάθε επόμενη αλλαγή
/// σχήματος μπαίνει εδώ ως ένα βήμα `if (oldVersion < N && newVersion >= N)`,
/// idempotent, και το σχήμα της δημιουργίας ([onDatabaseCreate]) την έχει ήδη.
Future<void> onDatabaseUpgradeSquashed(
  Database db,
  int oldVersion,
  int newVersion,
) async {
  if (oldVersion >= newVersion) return;
  if (oldVersion == 0) return;
}

/// Δίχτυ ασφαλείας για αρχείο με νεότερο user_version.
///
/// Στην κανονική ροή δεν φτάνει ποτέ εδώ: ο φρουρός έκδοσης του
/// `DatabaseHelper` σταματά το άνοιγμα ΠΡΙΝ το sqflite αγγίξει το αρχείο.
/// Αν κάποια άλλη διαδρομή τον παρακάμψει, το σφάλμα βγαίνει με το ίδιο
/// μήνυμα και το ίδιο είδος ανάκαμψης — όχι ως ακατανόητο γενικό σφάλμα.
Future<void> onDatabaseDowngradeSquashed(
  Database db,
  int oldVersion,
  int newVersion,
) async {
  throw DatabaseInitException(
    DatabaseInitResult(
      status: DatabaseStatus.applicationError,
      message: schemaVersionMismatchUserMessage(
        fileName: p.basename(db.path),
        fileUserVersion: oldVersion,
        appSchemaVersion: newVersion,
      ),
      path: db.path,
      recoveryKind: DatabaseInitRecoveryKind.databaseNewerThanApp,
      technicalCode: '$oldVersion→$newVersion',
    ),
  );
}
