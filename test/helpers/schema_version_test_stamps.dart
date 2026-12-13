// Σφραγίδες έκδοσης για βάσεις που στήνουν τα τεστ με το χέρι.
//
// Από την εφαρμογή 1.0 μια βάση της Καταγραφής φέρει ΔΥΟ σφραγίδες: την
// έκδοση σχήματος (`user_version`) και το σήμα γενιάς (`application_id`).
// Αρχείο με έκδοση αλλά χωρίς σήμα είναι από πριν την 1.0 και απορρίπτεται.

import 'package:call_logger/core/database/database_schema_version.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Σφραγίζει τη βάση ως βάση της τρέχουσας γενιάς, στην έκδοση [version]
/// (προεπιλογή: η τρέχουσα).
Future<void> stampCurrentGeneration(
  DatabaseExecutor db, {
  int version = kDatabaseSchemaVersion,
}) async {
  await db.execute('PRAGMA application_id = $kDatabaseApplicationId');
  await db.execute('PRAGMA user_version = $version');
}

// Τεστ του μηχανισμού αναβάθμισης θέλουν βάση της ΙΔΙΑΣ γενιάς, αλλά
// παλιότερης έκδοσης σχήματος. Στην πρώτη έκδοση (v1) τέτοια βάση δεν
// υπάρχει: πριν από την 1 δεν υπάρχει άλλη έκδοση, και ό,τι γράφτηκε πριν
// από την εφαρμογή 1.0 είναι άλλη γενιά, που απορρίπτεται. Τα τεστ αυτά
// παραλείπονται ώσπου το σχήμα να φτάσει στη v2· τότε ενεργοποιούνται μόνα
// τους, χωρίς αλλαγή.

/// Η αμέσως προηγούμενη έκδοση σχήματος της τρέχουσας γενιάς.
const int kPreviousSchemaVersion = kDatabaseSchemaVersion - 1;

/// Λόγος παράλειψης όσο δεν υπάρχει προηγούμενη έκδοση· `null` από τη v2.
const String? kSkipUntilPreviousSchemaVersionExists = kDatabaseSchemaVersion < 2
    ? 'Η v1 δεν έχει προηγούμενη έκδοση της ίδιας γενιάς — '
          'ο έλεγχος ενεργοποιείται μόνος του από τη v2.'
    : null;
