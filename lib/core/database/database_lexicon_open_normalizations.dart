import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'database_foreign_keys.dart';

/// Ό,τι χρειάζεται κάθε σύνδεση τη στιγμή που ανοίγει (`onOpen`).
///
/// Μόνο ρυθμίσεις της **σύνδεσης** μένουν εδώ. Οι διορθώσεις δεδομένων που
/// έτρεχαν σε κάθε άνοιγμα πριν από την εφαρμογή 1.0 έγιναν μία φορά, στη
/// μετατροπή σε v1 (`tool/convert_to_v1.dart`).
Future<void> applyLexiconOpenNormalizations(Database db) async {
  // Οι κανόνες σχέσεων είναι ρύθμιση της σύνδεσης, όχι ιδιότητα του αρχείου.
  // Η SQLite τους ξεκινά σβηστούς — αν ξεχαστεί εδώ, η βάση κουβαλά κανόνες
  // που δεν επιβάλλει κανείς.
  await enableForeignKeys(db);
}
