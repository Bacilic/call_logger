import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/app_config.dart';
import 'audit_diff_helper.dart';
import 'audit_service.dart';
import 'calls_search_index.dart';
import 'knowledge_base_repository.dart';
import 'operator_settings_repository.dart';
import 'settings_repository.dart';
import '../../features/knowledge/models/knowledge_article.dart';
import '../../features/tasks/models/task.dart';
import '../utils/lexicon_word_metrics.dart';
import '../utils/search_text_normalizer.dart';
import 'database_file_classifier.dart';
import 'database_foreign_keys.dart';
import 'database_helper.dart';
import 'database_init_result.dart';
import 'database_v1_schema.dart';
import 'dictionary_repository.dart';
import 'directory_audit_helpers.dart';
import 'operator_avatar_backfill.dart';
import 'sql_like.dart';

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

/// Δημιουργία σχήματος v1 (squashed): όλοι οι πίνακες σε μία δημιουργία.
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

/// Αναβάθμιση squashed σχήματος (π.χ. v1 → v2: στήλες `equipment.department_id`, `location`).
Future<void> onDatabaseUpgradeSquashed(
  Database db,
  int oldVersion,
  int newVersion,
) async {
  if (oldVersion >= newVersion) return;
  if (oldVersion == 0) return;
  // Sequential, idempotent migrations για άλματα εκδόσεων (π.χ. 2 -> 5).
  if (oldVersion < 2 && newVersion >= 2) {
    await migrateEquipmentDepartmentLocationColumns(db);
  }
  if (oldVersion < 3 && newVersion >= 3) {
    await migrateDepartmentPhonesTable(db);
  }
  if (oldVersion < 4 && newVersion >= 4) {
    await migrateDepartmentNameKey(db);
  }
  if (oldVersion < 5 && newVersion >= 5) {
    await migratePhonesDepartmentColumn(db);
  }
  if (oldVersion < 6 && newVersion >= 6) {
    await migrateUserDictionaryTable(db);
  }
  if (oldVersion < 7 && newVersion >= 7) {
    await migrateFullDictionaryTable(db);
  }
  if (oldVersion < 8 && newVersion >= 8) {
    await migrateUserDictionaryLanguageColumn(db);
  }
  if (oldVersion < 9 && newVersion >= 9) {
    await migrateLexiconWordMetricsColumns(db);
  }
  if (oldVersion < 10 && newVersion >= 10) {
    await migrateEquipmentRemoteParamsColumn(db);
  }
  if (oldVersion < 11 && newVersion >= 11) {
    await migrateDatabaseToV11(db);
  }
  if (oldVersion < 12 && newVersion >= 12) {
    await migrateDatabaseToV12(db);
  }
  if (oldVersion < 13 && newVersion >= 13) {
    await migrateDatabaseToV13(db);
  }
  if (oldVersion < 14 && newVersion >= 14) {
    await migrateDatabaseToV14(db);
  }
  if (oldVersion < 15 && newVersion >= 15) {
    await migrateDatabaseToV15(db);
  }
  if (oldVersion < 16 && newVersion >= 16) {
    await migrateDatabaseToV16(db);
  }
  if (oldVersion < 17 && newVersion >= 17) {
    await migrateDatabaseToV17(db);
  }
  if (oldVersion < 18 && newVersion >= 18) {
    await migrateDatabaseToV18(db);
  }
  if (oldVersion < 19 && newVersion >= 19) {
    await migrateDatabaseToV19(db);
  }
  if (oldVersion < 20 && newVersion >= 20) {
    await migrateDatabaseToV20(db);
  }
  if (oldVersion < 21 && newVersion >= 21) {
    await migrateDatabaseToV21(db);
  }
  if (oldVersion < 22 && newVersion >= 22) {
    await migrateDatabaseToV22(db);
  }
  if (oldVersion < 23 && newVersion >= 23) {
    await migrateDatabaseToV23(db);
  }
  if (oldVersion < 24 && newVersion >= 24) {
    await migrateDatabaseToV24(db);
  }
  if (oldVersion < 25 && newVersion >= 25) {
    await migrateDatabaseToV25(db);
  }
  if (oldVersion < 26 && newVersion >= 26) {
    await migrateDatabaseToV26(db);
  }
  if (oldVersion < 27 && newVersion >= 27) {
    await migrateDatabaseToV27(db);
  }
  if (oldVersion < 28 && newVersion >= 28) {
    await migrateDatabaseToV28(db);
  }
  if (oldVersion < 29 && newVersion >= 29) {
    await migrateDatabaseToV29(db);
  }
  if (oldVersion < 30 && newVersion >= 30) {
    await migrateDatabaseToV30(db);
  }
  if (oldVersion < 31 && newVersion >= 31) {
    await migrateDatabaseToV31(db);
  }
  if (oldVersion < 32 && newVersion >= 32) {
    await migrateDatabaseToV32(db);
  }
  if (oldVersion < 33 && newVersion >= 33) {
    await migrateDatabaseToV33(db);
  }
  if (oldVersion < 34 && newVersion >= 34) {
    await migrateDatabaseToV34(db);
  }
  if (oldVersion < 35 && newVersion >= 35) {
    await migrateDatabaseToV35(db);
  }
  if (oldVersion < 36 && newVersion >= 36) {
    await migrateDatabaseToV36(db);
  }
  if (oldVersion < 37 && newVersion >= 37) {
    await migrateDatabaseToV37(db);
  }
  if (oldVersion < 38 && newVersion >= 38) {
    final repaired = await migrateDatabaseToV38(db);
    await _logForeignKeyRepairs(db, repaired);
  }
  if (oldVersion < 39 && newVersion >= 39) {
    await migrateDatabaseToV39(db);
  }
  if (oldVersion < 40 && newVersion >= 40) {
    await migrateDatabaseToV40(db);
  }
  if (oldVersion < 41 && newVersion >= 41) {
    await migrateDatabaseToV41(db);
  }
  if (oldVersion < 42 && newVersion >= 42) {
    await migrateDatabaseToV42(db);
  }
  if (oldVersion < 43 && newVersion >= 43) {
    await migrateDatabaseToV43(db);
  }
  if (oldVersion < 44 && newVersion >= 44) {
    await migrateDatabaseToV44(db);
  }
  if (oldVersion < 45 && newVersion >= 45) {
    await migrateDatabaseToV45(db);
  }
  if (oldVersion < 46 && newVersion >= 46) {
    await migrateDatabaseToV46(db);
  }
  if (oldVersion < 47 && newVersion >= 47) {
    await migrateDatabaseToV47(db);
  }
  if (oldVersion < 48 && newVersion >= 48) {
    await migrateDatabaseToV48(db);
  }
  if (oldVersion < 49 && newVersion >= 49) {
    await migrateDatabaseToV49(db);
  }
  if (oldVersion < 50 && newVersion >= 50) {
    await migrateDatabaseToV50(db);
  }
  if (oldVersion < 51 && newVersion >= 51) {
    await migrateDatabaseToV51(db);
  }
  if (oldVersion < 52 && newVersion >= 52) {
    await migrateDatabaseToV52(db);
  }
  if (oldVersion < 53 && newVersion >= 53) {
    await migrateDatabaseToV53(db);
  }
  if (oldVersion < 54 && newVersion >= 54) {
    await migrateDatabaseToV54(db);
  }
  if (oldVersion < 55 && newVersion >= 55) {
    await migrateDatabaseToV55(db);
  }
  if (oldVersion < 56 && newVersion >= 56) {
    await migrateDatabaseToV56(db);
  }
  if (oldVersion < 57 && newVersion >= 57) {
    await migrateDatabaseToV57(db);
  }
  if (oldVersion < 58 && newVersion >= 58) {
    await migrateDatabaseToV58(db);
  }
  if (oldVersion < 59 && newVersion >= 59) {
    await migrateDatabaseToV59(db);
  }
  if (oldVersion < 60 && newVersion >= 60) {
    await migrateDatabaseToV60(db);
  }
  if (oldVersion < 61 && newVersion >= 61) {
    await migrateDatabaseToV61(db);
  }
  if (oldVersion < 62 && newVersion >= 62) {
    await migrateDatabaseToV62(db);
  }
  if (oldVersion < 63 && newVersion >= 63) {
    await migrateDatabaseToV63(db);
  }
  if (oldVersion < 64 && newVersion >= 64) {
    await migrateDatabaseToV64(db);
  }
  if (oldVersion < 65 && newVersion >= 65) {
    await migrateDatabaseToV65(db);
  }
  if (oldVersion < 66 && newVersion >= 66) {
    await migrateDatabaseToV66(db);
  }
  if (oldVersion < 67 && newVersion >= 67) {
    await migrateDatabaseToV67(db);
  }
  if (oldVersion < 68 && newVersion >= 68) {
    await migrateDatabaseToV68(db);
  }
  if (oldVersion < 69 && newVersion >= 69) {
    await migrateDatabaseToV69(db);
  }
  if (oldVersion < 70 && newVersion >= 70) {
    await migrateDatabaseToV70(db);
  }
  if (oldVersion < 71 && newVersion >= 71) {
    await migrateDatabaseToV71(db);
  }
  if (oldVersion < 72 && newVersion >= 72) {
    await migrateDatabaseToV72(db);
  }
  if (oldVersion < 73 && newVersion >= 73) {
    await migrateDatabaseToV73(db);
  }
  if (oldVersion < 74 && newVersion >= 74) {
    await migrateDatabaseToV74(db);
  }
  if (oldVersion < 75 && newVersion >= 75) {
    await migrateDatabaseToV75(db);
  }
  if (oldVersion < 76 && newVersion >= 76) {
    await migrateDatabaseToV76(db);
  }
  if (oldVersion < 77 && newVersion >= 77) {
    await migrateDatabaseToV77(db);
  }
  if (oldVersion < 78 && newVersion >= 78) {
    await migrateDatabaseToV78(db);
  }
  if (oldVersion < 79 && newVersion >= 79) {
    await migrateDatabaseToV79(db);
  }
  if (oldVersion < 80 && newVersion >= 80) {
    await migrateDatabaseToV80(db);
  }
  if (oldVersion < 81 && newVersion >= 81) {
    await migrateDatabaseToV81(db);
  }
  if (oldVersion < 82 && newVersion >= 82) {
    await migrateDatabaseToV82(db);
  }
  if (oldVersion < 83 && newVersion >= 83) {
    await migrateDatabaseToV83(db);
  }
  if (oldVersion < 84 && newVersion >= 84) {
    await migrateDatabaseToV84(db);
  }
}

/// v84: οι διαφορές με το Lansweeper όπου ο χρήστης κράτησε τη δική του τιμή.
///
/// Καθαρή προσθήκη πίνακα χωρίς δεσμούς· idempotent (`IF NOT EXISTS`).
Future<void> migrateDatabaseToV84(Database db) async {
  for (final statement in kLansweeperKeptValuesSchema) {
    await db.execute(statement);
  }
}

/// v83: οι τριμηνιαίες αναφορές εξοπλισμού του Lansweeper.
///
/// Καθαρή προσθήκη δύο πινάκων χωρίς δεσμούς: παλαιότερη έκδοση της εφαρμογής
/// τους αγνοεί. Idempotent (`IF NOT EXISTS`).
Future<void> migrateDatabaseToV83(Database db) async {
  for (final statement in kLansweeperInventorySchema) {
    await db.execute(statement);
  }
}

/// v82: ο αριθμός της σελίδας μιας συσκευής στο Lansweeper και το μοντέλο
/// κάθε συσκευής του χάρτη.
///
/// - `building_map_objects.lansweeper_asset_id`, `equipment.lansweeper_asset_id`:
///   ο αριθμός μετά το `AssetID=` της σελίδας του μηχανήματος.
/// - `building_map_objects.model`: το μοντέλο της συσκευής (π.χ. NWA130BE).
///
/// Όλα ξεκινούν κενά. Idempotent: κάθε στήλη μπαίνει μόνο αν λείπει.
Future<void> migrateDatabaseToV82(Database db) async {
  await migrateDatabaseToV81(db);
  Future<Set<String>> columnsOf(String table) async =>
      (await db.rawQuery('PRAGMA table_info($table)'))
          .map((r) => r['name'] as String)
          .toSet();
  final objectColumns = await columnsOf('building_map_objects');
  if (!objectColumns.contains('lansweeper_asset_id')) {
    await db.execute(
      'ALTER TABLE building_map_objects ADD COLUMN lansweeper_asset_id INTEGER',
    );
  }
  if (!objectColumns.contains('model')) {
    await db.execute('ALTER TABLE building_map_objects ADD COLUMN model TEXT');
  }
  // Κενό σύνολο = ο πίνακας δεν υπάρχει (βάση μόνο με τον χάρτη, π.χ. σε
  // τεστ): δεν υπάρχει τι να αναβαθμιστεί.
  final equipmentColumns = await columnsOf('equipment');
  if (equipmentColumns.isNotEmpty &&
      !equipmentColumns.contains('lansweeper_asset_id')) {
    await db.execute(
      'ALTER TABLE equipment ADD COLUMN lansweeper_asset_id INTEGER',
    );
  }
}

/// v81: ο τύπος καλωδίου — `building_map_cables.cable_type`.
///
/// Κενό = Cat 5e, η προεπιλογή (απόφαση 14/11/2026): τα υπάρχοντα καλώδια δεν
/// χρειάζονται καμία ενέργεια.
///
/// Idempotent: η στήλη μπαίνει μόνο αν λείπει.
Future<void> migrateDatabaseToV81(Database db) async {
  await migrateDatabaseToV80(db);
  final columns = (await db.rawQuery('PRAGMA table_info(building_map_cables)'))
      .map((r) => r['name'] as String)
      .toSet();
  if (!columns.contains('cable_type')) {
    await db.execute(
      'ALTER TABLE building_map_cables ADD COLUMN cable_type TEXT',
    );
  }
}

/// v80: ομάδες θυρών σε μία συσκευή.
///
/// - `building_map_objects.port_groups`: κενό = μία ομάδα, όπως ως τώρα.
/// - `building_map_ports.group_index`: 0 για όλες τις υπάρχουσες θύρες — όλες
///   μένουν στην πρώτη ομάδα, με τα ίδια ονόματα και τα καλώδιά τους.
/// - Το μοναδικό ευρετήριο (συσκευή, αριθμός) γίνεται (συσκευή, ομάδα,
///   αριθμός): η ομάδα των uplink ξαναμετρά από το 1.
///
/// Idempotent: οι στήλες μπαίνουν μόνο αν λείπουν, το παλιό ευρετήριο σβήνεται
/// μόνο αν υπάρχει.
Future<void> migrateDatabaseToV80(Database db) async {
  await migrateDatabaseToV79(db);
  final objectColumns = (await db.rawQuery(
    'PRAGMA table_info(building_map_objects)',
  )).map((r) => r['name'] as String).toSet();
  if (!objectColumns.contains('port_groups')) {
    await db.execute(
      'ALTER TABLE building_map_objects ADD COLUMN port_groups TEXT',
    );
  }
  final portColumns = (await db.rawQuery(
    'PRAGMA table_info(building_map_ports)',
  )).map((r) => r['name'] as String).toSet();
  if (!portColumns.contains('group_index')) {
    await db.execute(
      'ALTER TABLE building_map_ports '
      'ADD COLUMN group_index INTEGER NOT NULL DEFAULT 0',
    );
  }
  await db.execute('DROP INDEX IF EXISTS $kBuildingMapPortsLegacyIndexName');
  await db.execute(kCreateBuildingMapPortsGroupIndex);
}

/// v79: η αρίθμηση των U κάθε καμπίνας — `building_map_objects.rack_from_bottom`.
///
/// Προεπιλογή 0 (από πάνω): οι καμπίνες που υπάρχουν ήδη κρατούν τους αριθμούς
/// που έχουν (απόφαση 13/11/2026)· τις νέες τις γράφει «από κάτω» η εφαρμογή.
/// Καμία θέση δεν μετακινείται — το `rack_u` μετρά πάντα από πάνω.
///
/// Idempotent: η στήλη μπαίνει μόνο αν λείπει.
Future<void> migrateDatabaseToV79(Database db) async {
  await migrateDatabaseToV78(db);
  final columns = (await db.rawQuery('PRAGMA table_info(building_map_objects)'))
      .map((r) => r['name'] as String)
      .toSet();
  if (!columns.contains('rack_from_bottom')) {
    await db.execute(
      'ALTER TABLE building_map_objects '
      'ADD COLUMN rack_from_bottom INTEGER NOT NULL DEFAULT 0',
    );
  }
}

/// Τα σύμβολα που **δεν** έχουν IP ούτε όνομα Lansweeper από προεπιλογή —
/// ίδιος κανόνας με το `FloorPlanSymbol.defaultHasNetwork`. Γραμμένος εδώ ως
/// κλειδιά της βάσης, γιατί η αναβάθμιση δεν εξαρτάται από τα μοντέλα.
const List<String> kV78PassiveSymbolKeys = [
  'furniture',
  'cabinet',
  'riser',
  'patch_panel',
  'outlet',
  'ups',
];

/// v78: το διαχωριστικό θυρών του patch panel και το «έχει IP / Lansweeper»
/// κάθε είδους.
///
/// - `building_map_objects.port_separator`: κενό = η εφαρμογή διαλέγει μόνη
///   της, οπότε ό,τι υπάρχει ήδη δεν χρειάζεται καμία ενέργεια.
/// - `building_map_object_kinds.has_network`: «ναι» για όλα, εκτός από τα
///   παθητικά σύμβολα και όσα είδη δεν έχουν θύρες (αλλιώς θα έμοιαζαν
///   «ασύρματα») — **εκτός αν** κάποια συσκευή του είδους έχει ήδη γραμμένη
///   IP ή όνομα Lansweeper. Ό,τι έχει γραφτεί δεν κρύβεται.
///
/// Idempotent: οι στήλες μπαίνουν μόνο αν λείπουν, και οι προεπιλογές
/// γράφονται μόνο τη φορά που μπαίνει η στήλη.
Future<void> migrateDatabaseToV78(Database db) async {
  await migrateDatabaseToV77(db);
  final objectColumns = (await db.rawQuery(
    'PRAGMA table_info(building_map_objects)',
  )).map((r) => r['name'] as String).toSet();
  if (!objectColumns.contains('port_separator')) {
    await db.execute(
      'ALTER TABLE building_map_objects ADD COLUMN port_separator TEXT',
    );
  }
  final kindColumns = (await db.rawQuery(
    'PRAGMA table_info(building_map_object_kinds)',
  )).map((r) => r['name'] as String).toSet();
  if (!kindColumns.contains('has_network')) {
    await db.execute(
      'ALTER TABLE building_map_object_kinds '
      'ADD COLUMN has_network INTEGER NOT NULL DEFAULT 1',
    );
    final marks = List.filled(kV78PassiveSymbolKeys.length, '?').join(', ');
    await db.rawUpdate(
      'UPDATE building_map_object_kinds SET has_network = 0 '
      'WHERE (symbol IN ($marks) OR has_ports = 0) AND NOT EXISTS ('
      'SELECT 1 FROM building_map_objects o '
      'WHERE o.kind_id = building_map_object_kinds.id AND ('
      "TRIM(COALESCE(o.ip, '')) <> '' OR "
      "TRIM(COALESCE(o.lansweeper_name, '')) <> ''))",
      kV78PassiveSymbolKeys,
    );
  }
}

/// v77: κάθε τοίχος του νέου χάρτη αποκτά δικό του πάχος.
///
/// Μία στήλη με κενή προεπιλογή: κενό σημαίνει το πάχος που είχαν όλοι οι
/// τοίχοι ως τώρα, οπότε ό,τι έχει ήδη σχεδιαστεί δεν αλλάζει όψη.
///
/// Idempotent: η στήλη μπαίνει μόνο αν λείπει.
Future<void> migrateDatabaseToV77(Database db) async {
  await migrateDatabaseToV76(db);
  // Η αλυσίδα των προηγούμενων βημάτων δεν περνά από τον πίνακα του σχεδίου·
  // εδώ χρειάζεται να υπάρχει, με όλες τις ως τώρα στήλες του.
  await migrateDatabaseToV70(db);
  final info = await db.rawQuery(
    'PRAGMA table_info(building_map_plan_elements)',
  );
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('thickness_cm')) {
    await db.execute(
      'ALTER TABLE building_map_plan_elements ADD COLUMN thickness_cm REAL',
    );
  }
}

/// v76: η εικόνα πατρόν φεύγει από τη γραμμή κατάστασης του ορόφου σε δικό της
/// πίνακα — γιατί, το εξηγεί ο `kCreateBuildingMapFloorPatternsTable`.
///
/// Οι εικόνες που υπάρχουν μεταφέρονται αυτούσιες, οπότε το αποτύπωμα της
/// κατάστασης μένει σωστό και οι σταθμοί δεν ξανακατεβάζουν τίποτα χωρίς λόγο.
/// Η σβησμένη στήλη δεν αφήνει υπόλοιπο: μια αναβαθμισμένη βάση έχει το ίδιο
/// σχήμα με μια καινούρια.
///
/// Idempotent: η μεταφορά γίνεται μόνο όσο υπάρχει η παλιά στήλη.
Future<void> migrateDatabaseToV76(Database db) async {
  await migrateDatabaseToV75(db);
  await db.execute(kCreateBuildingMapFloorPatternsTable);
  final info = await db.rawQuery('PRAGMA table_info(building_map_floor_state)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('pattern_image')) return;
  await db.execute('''
    INSERT OR REPLACE INTO building_map_floor_patterns (floor_id, image_data)
    SELECT floor_id, pattern_image FROM building_map_floor_state
    WHERE pattern_image IS NOT NULL
  ''');
  await db.execute(
    'ALTER TABLE building_map_floor_state DROP COLUMN pattern_image',
  );
}

/// v75: το πρόθεμα των θυρών ενός switch στο πρότυπο Cisco (Fa, Gi, Te).
///
/// Μία στήλη στον πίνακα των αντικειμένων του χάρτη· κενό = Gi. Παλαιότερη
/// έκδοση της εφαρμογής αγνοεί ό,τι δεν ξέρει.
///
/// Idempotent: η στήλη μπαίνει μόνο αν λείπει.
Future<void> migrateDatabaseToV75(Database db) async {
  await migrateDatabaseToV74(db);
  final info = await db.rawQuery('PRAGMA table_info(building_map_objects)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('port_type')) {
    await db.execute(
      'ALTER TABLE building_map_objects ADD COLUMN port_type TEXT',
    );
  }
}

/// v74: το δίκτυο του νέου χάρτη — όλη η Φάση 3 σε μία αναβάθμιση.
///
/// Τα αντικείμενα αποκτούν θέση και ύψος σε U μέσα σε καμπίνα, και μονάδα
/// stack· μπαίνουν οι πίνακες θυρών και καλωδίων, άδειοι. Οι πίνακες του
/// Καταλόγου δεν αποκτούν καμία στήλη· παλαιότερη έκδοση της εφαρμογής
/// αγνοεί ό,τι δεν ξέρει.
///
/// Idempotent: οι στήλες μπαίνουν μόνο αν λείπουν — μια βάση που
/// δημιουργήθηκε στη v74 τις έχει ήδη από τη δημιουργία του πίνακα.
Future<void> migrateDatabaseToV74(Database db) async {
  await migrateDatabaseToV73(db);
  final info = await db.rawQuery('PRAGMA table_info(building_map_objects)');
  final columns = info.map((r) => r['name'] as String).toSet();
  for (final column in kBuildingMapObjectsRackColumns) {
    if (!columns.contains(column)) {
      await db.execute(
        'ALTER TABLE building_map_objects ADD COLUMN $column INTEGER',
      );
    }
  }
  for (final statement in kBuildingMapNetworkSchema) {
    await db.execute(statement);
  }
}

/// v73: κάθε είδος αντικειμένων ορίζει αν δείχνει πληροφορίες με το ποντίκι
/// (απόφαση 30/10/2026: τα έπιπλα έκαναν θόρυβο).
///
/// Μία στήλη με προεπιλογή «ναι»: τα είδη που υπάρχουν συνεχίζουν όπως ως
/// τώρα.
///
/// Idempotent: η στήλη μπαίνει μόνο αν λείπει.
Future<void> migrateDatabaseToV73(Database db) async {
  await migrateDatabaseToV72(db);
  final info = await db.rawQuery(
    'PRAGMA table_info(building_map_object_kinds)',
  );
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('show_info')) {
    await db.execute(
      'ALTER TABLE building_map_object_kinds '
      'ADD COLUMN show_info INTEGER NOT NULL DEFAULT 1',
    );
  }
}

/// v72: οι θέσεις του Καταλόγου στον χάρτη αποκτούν κλίση — υπολογιστής,
/// τηλέφωνο και άνθρωπος γυρίζουν όπως τα αντικείμενα (απόφαση 29/10/2026).
///
/// Μία στήλη με προεπιλογή 0: ό,τι τοποθετήθηκε ως τώρα μένει όρθιο.
///
/// Idempotent: η στήλη μπαίνει μόνο αν λείπει — μια βάση που δημιουργήθηκε
/// στη v71 την έχει ήδη από τη δημιουργία του πίνακα.
Future<void> migrateDatabaseToV72(Database db) async {
  await migrateDatabaseToV71(db);
  final info = await db.rawQuery('PRAGMA table_info(building_map_placements)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('rotation_degrees')) {
    await db.execute(
      'ALTER TABLE building_map_placements '
      'ADD COLUMN rotation_degrees REAL NOT NULL DEFAULT 0',
    );
  }
}

/// v71: ο νέος χάρτης αποκτά αντικείμενα — τα είδη τους, τα ίδια τα
/// αντικείμενα, και τις θέσεις υπαλλήλων, τηλεφώνων και εξοπλισμού.
///
/// **Μόνο νέοι πίνακες, άδειοι.** Οι πίνακες του Καταλόγου δεν αποκτούν καμία
/// στήλη· παλαιότερη έκδοση της εφαρμογής αγνοεί τους νέους.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες.
Future<void> migrateDatabaseToV71(Database db) async {
  for (final statement in kBuildingMapObjectsSchema) {
    await db.execute(statement);
  }
}

/// v70: το όνομα ενός χώρου του νέου χάρτη μετακινείται από το κέντρο του.
///
/// Δύο στήλες με κενή προεπιλογή: κενό σημαίνει «στο κέντρο», δηλαδή ό,τι
/// ίσχυε ως τώρα για κάθε χώρο. Παλαιότερη έκδοση της εφαρμογής τις αγνοεί.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες — οι στήλες μπαίνουν μόνο αν
/// λείπουν.
Future<void> migrateDatabaseToV70(Database db) async {
  await migrateDatabaseToV69(db);
  final info = await db.rawQuery(
    'PRAGMA table_info(building_map_plan_elements)',
  );
  final columns = info.map((r) => r['name'] as String).toSet();
  for (final column in const ['label_dx', 'label_dy']) {
    if (!columns.contains(column)) {
      await db.execute(
        'ALTER TABLE building_map_plan_elements ADD COLUMN $column REAL',
      );
    }
  }
}

/// v69: ο νέος, σχεδιασμένος χάρτης αποκτά τους δύο πίνακές του.
///
/// **Μόνο προσθήκες.** Ο παλιός χάρτης (κουτάκια τμημάτων πάνω σε εικόνα)
/// συνεχίζει ανέγγιχτος σε κάθε όροφο ώσπου ο ίδιος ο όροφος να ενεργοποιηθεί
/// στον νέο· παλαιότερη έκδοση της εφαρμογής αγνοεί τους νέους πίνακες.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες.
Future<void> migrateDatabaseToV69(Database db) async {
  await db.execute(kCreateBuildingMapPlanElementsTable);
  await db.execute(kCreateBuildingMapPlanElementsFloorIndex);
  await db.execute(kCreateBuildingMapFloorStateTable);
}

/// v68: η εικόνα κάθε κάτοψης μπαίνει μέσα στη βάση.
///
/// Ως τώρα κάθε σταθμός κρατούσε δικό του αντίγραφο της εικόνας δίπλα στο
/// πρόγραμμα· η αλλαγή μιας κάτοψης δεν έφτανε στους άλλους, και άλλη εικόνα
/// με το ίδιο όνομα έριχνε τα τμήματα σε λάθος δωμάτια.
///
/// **Ο πίνακας ξεκινά άδειος, επίτηδες.** Οι σημερινές εικόνες ζουν σε κάθε
/// σταθμό χωριστά και μπορεί να διαφέρουν· ποια είναι η σωστή το ξέρει μόνο ο
/// διαχειριστής, που τις ανεβάζει ρητά από τον δικό του σταθμό.
///
/// **Η ανεβασμένη έκδοση είναι μέρος της δουλειάς:** σταθμός με παλιότερη
/// εφαρμογή θα συνέχιζε να δείχνει τη δική του τοπική εικόνα. Ο φρουρός
/// «νεότερο αρχείο» τον σταματά και του λέει να ενημερωθεί.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες.
Future<void> migrateDatabaseToV68(Database db) async {
  await db.execute(kCreateBuildingMapFloorImagesTable);
}

/// v67: τα κλειδιά API παύουν να είναι αναγνώσιμα μέσα στο αρχείο της βάσης.
///
/// Σφραγίζει ό,τι γράφτηκε πριν μπει το σφράγισμα — τα δύο κοινά κλειδιά και
/// το προσωπικό κλειδί ΤΝ κάθε χρήστη. Από εδώ και πέρα το σφράγισμα γίνεται
/// στην ίδια την εγγραφή, οπότε αυτή η μετάπτωση αφορά μόνο το παρελθόν.
///
/// **Η ανεβασμένη έκδοση είναι μέρος της δουλειάς, όχι τυπικότητα.** Ένας
/// σταθμός με παλιότερη εφαρμογή θα διάβαζε τη σφραγισμένη τιμή σαν να ήταν
/// το κλειδί και θα την έστελνε στο Lansweeper. Με την αύξηση, ο φρουρός
/// «νεότερο αρχείο» τον σταματά και του λέει να ενημερωθεί.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες — ό,τι φέρει ήδη σφραγίδα
/// προσπερνιέται.
Future<void> migrateDatabaseToV67(Database db) async {
  await SettingsRepository(db).sealUnsealedSecrets();
  await OperatorSettingsRepository(db).sealUnsealedSecrets();
}

/// v66: η κλήση θυμάται τον τίτλο της.
///
/// Η φόρμα του Lansweeper παράγει εδώ και καιρό μια σύντομη περίληψη — με την
/// «Πρόταση ΤΝ» ή με το χέρι — και την έστελνε στο ticket χωρίς να την κρατά.
/// Το πρόσφατο ιστορικό έδειχνε ολόκληρη την περιγραφή, της οποίας το πρώτο
/// μισό είναι συχνά το «Το τμήμα Χ αναφέρει ότι…» που ο αναγνώστης ήδη ξέρει.
///
/// **Χωρίς ευρετήριο, επίτηδες.** Ο τίτλος δεν φιλτράρει και δεν ταξινομεί
/// καμία λίστα: διαβάζεται μαζί με την κλήση που έχει ήδη βρεθεί από το `id`
/// ή από το ευρετήριο αναζήτησης.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες — η στήλη μπαίνει μόνο αν λείπει.
Future<void> migrateDatabaseToV66(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(calls)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('title')) {
    await db.execute('ALTER TABLE calls ADD COLUMN title TEXT');
  }
}

/// v65: η εκκρεμότητα θυμάται το αίτημά της στο Lansweeper.
///
/// Οι ίδιες τρεις στήλες που κρατά ήδη η κλήση — κατάσταση, αριθμός αιτήματος,
/// ώρα τελευταίας αποστολής. Χωρίς αυτές η εκκρεμότητα θα ξεχνούσε ότι στάλθηκε
/// μόλις έκλεινε το παράθυρο, και η επόμενη αποστολή θα γεννούσε δεύτερο αίτημα
/// χωρίς να το υποψιαστεί κανείς.
///
/// **Χωρίς ευρετήριο, επίτηδες.** Η κατάσταση δεν φιλτράρει καμία λίστα: το
/// μόνο ερώτημα που τη διαβάζει ξεκινά από συγκεκριμένη εκκρεμότητα ή από
/// `call_id`, δηλαδή από κλειδιά που έχουν ήδη τον δικό τους δρόμο. Ένα
/// ευρετήριο σε στήλη με τέσσερις διακριτές τιμές δεν θα επιτάχυνε τίποτα και
/// θα διεκδικούσε ερωτήματα που σήμερα λύνονται σωστά.
///
/// **Χωρίς δεσμό ξένου κλειδιού**, όπως κάθε άλλη προσθήκη στον πίνακα: παλιά
/// έκδοση της εφαρμογής που αγνοεί τις στήλες συνεχίζει να ανοίγει τη βάση και
/// να γράφει κανονικά.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες — κάθε στήλη μπαίνει μόνο αν
/// λείπει.
Future<void> migrateDatabaseToV65(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(tasks)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('lansweeper_state')) {
    await db.execute(
      "ALTER TABLE tasks ADD COLUMN lansweeper_state TEXT NOT NULL "
      "DEFAULT 'unsent'",
    );
  }
  if (!columns.contains('lansweeper_main_ticket_id')) {
    await db.execute(
      'ALTER TABLE tasks ADD COLUMN lansweeper_main_ticket_id TEXT',
    );
  }
  if (!columns.contains('lansweeper_last_sync_at')) {
    await db.execute(
      'ALTER TABLE tasks ADD COLUMN lansweeper_last_sync_at TEXT',
    );
  }
}

/// v63: ξαναχτίζει τα ευρετήρια αναζήτησης που έμειναν σε παλιό κανόνα.
///
/// Το ευρετήριο κάθε κλήσης και εκκρεμότητας γράφεται **μία φορά**, τη στιγμή
/// της καταγραφής. Στις 30/06/2026 η κανονικοποίηση άρχισε να μετατρέπει το
/// τελικό «ς» σε «σ», ώστε «Δρόσος» και «δρόσος» να ταιριάζουν — αλλά ό,τι
/// είχε ήδη γραφτεί κράτησε τη μορφή της ημέρας του. Από τότε η πληκτρολόγηση
/// ψάχνει «δροσοσ» ενώ τα παλιά ευρετήρια λένε «δροσος»: η αναζήτηση αδειάζει
/// μόλις γράψεις ολόκληρη λέξη που τελειώνει σε «ς».
///
/// Δεν αρκεί να διορθωθεί το «ς»: ξαναχτίζουμε **ολόκληρο** το ευρετήριο από
/// τα σημερινά δεδομένα, ώστε η ίδια μετάπτωση να καλύψει και κάθε άλλη
/// απόκλιση που έχει προκύψει στο μεταξύ.
///
/// Γράφει **μόνο** όσες γραμμές πράγματι διαφέρουν — μια βάση που είναι ήδη
/// συνεπής δεν ακουμπιέται καθόλου.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες.
Future<void> migrateDatabaseToV63(Database db) async {
  await _v63RebuildCallsSearchIndex(db);
  await _v63RebuildTasksSearchIndex(db);
  await _v63RebuildKnowledgeBaseSearchIndex(db);
}

Future<void> _v63RebuildCallsSearchIndex(Database db) async {
  final index = CallsSearchIndex(db);
  await db.transaction((txn) async {
    final rows = await txn.query('calls');
    for (final row in rows) {
      final id = row['id'];
      if (id is! int) continue;
      final expected = await index.buildCallSearchIndex(
        txn,
        Map<String, dynamic>.from(row),
      );
      if (expected == (row['search_index'] as String? ?? '')) continue;
      await txn.update(
        'calls',
        {'search_index': expected},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  });
}

Future<void> _v63RebuildTasksSearchIndex(Database db) async {
  await db.transaction((txn) async {
    final rows = await txn.query('tasks');
    for (final row in rows) {
      final id = row['id'];
      if (id is! int) continue;
      final expected = SearchTextNormalizer.normalizeForSearch(
        Task.fromMap(row).combinedSearchText,
      );
      if (expected == (row['search_index'] as String? ?? '')) continue;
      await txn.update(
        'tasks',
        {'search_index': expected},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  });
}

/// Η Βάση Γνώσης απέκτησε ευρετήριο στην v42· βάσεις που δεν πέρασαν ακόμη
/// από εκεί δεν έχουν τη στήλη, οπότε δεν υπάρχει τίποτα να ξαναχτιστεί.
Future<void> _v63RebuildKnowledgeBaseSearchIndex(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(knowledge_base)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('search_index')) return;
  await db.transaction((txn) async {
    final rows = await txn.query('knowledge_base');
    for (final row in rows) {
      final id = row['id'];
      if (id is! int) continue;
      final expected = KnowledgeBaseRepository.buildSearchIndex(
        KnowledgeArticle.fromMap(row),
      );
      if (expected == (row['search_index'] as String? ?? '')) continue;
      await txn.update(
        'knowledge_base',
        {'search_index': expected},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  });
}

/// v62: `task_notifications` — τι περιμένει κάθε άνθρωπο να δει.
///
/// Ως τώρα η ανάθεση και το κλείσιμο ξένης εκκρεμότητας ήταν αόρατα για τον
/// άνθρωπο που την κατείχε: το ίχνος υπήρχε στο Ιστορικό, αλλά κανείς δεν
/// ανοίγει το Ιστορικό για να μάθει τι του ανατέθηκε.
///
/// **Η ειδοποίηση ζει στη βάση και όχι στη μνήμη** — γι' αυτό περιμένει και
/// όταν ο παραλήπτης έχει την εφαρμογή κλειστή, και τον βρίσκει στο επόμενο
/// άνοιγμα. Σβήνεται μόλις τη δει· το μόνιμο ίχνος μένει στο `audit_log`.
///
/// Καθαρή προσθήκη πίνακα: παλαιότερη έκδοση της εφαρμογής που τον αγνοεί
/// συνεχίζει να ανοίγει τη βάση και να γράφει κανονικά — απλώς δεν αφήνει και
/// δεν διαβάζει ειδοποιήσεις.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες.
Future<void> migrateDatabaseToV62(Database db) async {
  await db.execute(kCreateTaskNotificationsTable);
  await db.execute(kCreateTaskNotificationsRecipientIndex);
}

/// v61: `tasks.closed_by_operator_id` — ποιος ολοκλήρωσε την εκκρεμότητα.
///
/// Η ομάδα δουλεύει με βάρδιες, οπότε η εκκρεμότητα του ενός κλείνει συχνά από
/// τον άλλον. Ως τώρα το ίχνος υπήρχε **μόνο** στο Ιστορικό: η κάρτα συνέχιζε
/// να δείχνει τον υπεύθυνο και όποιος τη διάβαζε αύριο συμπέραινε ότι εκείνος
/// την έκλεισε.
///
/// Κρατιέται **id** και όχι όνομα, για τον ίδιο λόγο με τις άλλες δύο σφραγίδες
/// χρήστη: μια μετονομασία προφίλ δεν πρέπει να αποσυνδέει την εκκρεμότητα.
///
/// Οι ήδη κλεισμένες μένουν κενές — η απάντηση για εκείνες ζει στο Ιστορικό,
/// και το να αποδοθούν στον υπεύθυνο θα ήταν ακριβώς το λάθος που διορθώνουμε.
///
/// Καθαρή προσθήκη στήλης: παλαιότερη έκδοση της εφαρμογής που αγνοεί το
/// `closed_by_operator_id` συνεχίζει να ανοίγει τη βάση και να γράφει κανονικά.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες — η στήλη μπαίνει μόνο αν λείπει.
Future<void> migrateDatabaseToV61(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(tasks)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('closed_by_operator_id')) {
    await db.execute(
      'ALTER TABLE tasks ADD COLUMN closed_by_operator_id INTEGER',
    );
  }
}

/// v60: `operator_presence.app_version` — ποια έκδοση της εφαρμογής τρέχει
/// κάθε ανοιχτή συνεδρία.
///
/// Η λίστα «ποιοι κρατούν τη βάση ανοιχτή τώρα» απαντά και στο ερώτημα που
/// έρχεται αμέσως μετά: **τρέχουν όλοι την ίδια έκδοση;** Πριν από μια
/// αναβάθμιση σχήματος αυτό είναι η διαφορά ανάμεσα στο «προχώρα» και στο
/// «ο συνάδελφος δεν θα μπορεί να ανοίξει τη βάση μετά».
///
/// Οι υπάρχουσες γραμμές μένουν με κενή στήλη: κρατούν την τελευταία τους
/// σύνδεση ως ιστορικό, και η έκδοση συμπληρώνεται μόλις γράψει ο πρώτος
/// παλμός — δηλαδή μόνο για όποιον έχει όντως την εφαρμογή ανοιχτή.
///
/// Καθαρή προσθήκη στήλης: παλαιότερη έκδοση της εφαρμογής που αγνοεί το
/// `app_version` συνεχίζει να ανοίγει τη βάση και να γράφει κανονικά.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες — η στήλη μπαίνει μόνο αν λείπει.
Future<void> migrateDatabaseToV60(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(operator_presence)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('app_version')) {
    await db.execute(
      'ALTER TABLE operator_presence ADD COLUMN app_version TEXT',
    );
  }
}

/// v59: το πώς φωνάζουν τον άνθρωπο αποκτά δικό του πεδίο.
///
/// Ως τώρα το ψευδώνυμο χωνόταν σε παρένθεση μέσα στο «Όνομα» — «(Γωγώ)
/// Γεωργία» — γιατί δεν υπήρχε αλλού να μπει. Αυτό κρύβει σιωπηλά πραγματικά
/// διπλότυπα: ο έλεγχος δεδομένων συγκρίνει το πεδίο ολόκληρο, οπότε η
/// «Γεωργία» και η «(Γωγώ) Γεωργία» του ίδιου επωνύμου περνούν για δύο
/// διαφορετικοί άνθρωποι.
///
/// **Καμία υπάρχουσα εγγραφή δεν πειράζεται εδώ.** Η μεταφορά του ψευδωνύμου
/// από την παρένθεση στο νέο πεδίο είναι απόφαση του χρήστη, μία-μία, μέσα από
/// τον «Έλεγχο δεδομένων» — μια αυτόματη μαζική επέμβαση σε ονόματα ανθρώπων
/// δεν έχει τρόπο να ξεχωρίσει το ψευδώνυμο από μια παρένθεση που σημαίνει
/// κάτι άλλο.
///
/// Καθαρή προσθήκη στήλης: παλαιότερη έκδοση της εφαρμογής που αγνοεί το
/// `nickname` συνεχίζει να ανοίγει τη βάση και να γράφει κανονικά.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες — η στήλη μπαίνει μόνο αν λείπει.
Future<void> migrateDatabaseToV59(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(users)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('nickname')) {
    await db.execute('ALTER TABLE users ADD COLUMN nickname TEXT');
  }
}

/// v58: κάθε τμήμα δηλώνει τι είναι — νοσοκομείο, εταιρεία ή εξωτερική μονάδα.
///
/// Οι εξωτερικές εταιρείες (DataMed, Evorad, CCS) καταχωρούνταν ως υπάλληλοι
/// χωρίς τμήμα, επειδή δεν υπήρχε τίποτα άλλο να τις κρατήσει. Στην πράξη όμως
/// κουβαλούν ανθρώπους και τηλέφωνα — δηλαδή συμπεριφέρονται σαν τμήμα. Από
/// εδώ και πέρα είναι τμήματα, και η στήλη λέει ποια από αυτά δεν ανήκουν στο
/// νοσοκομείο, ώστε να μένουν έξω από την κάτοψη και τα ticket Lansweeper.
///
/// **Όλα τα υπάρχοντα τμήματα γίνονται «νοσοκομείο».** Είναι η μόνη ανάγνωση
/// που δεν αλλάζει τίποτα σε καμία βάση: ό,τι ζωγραφιζόταν στον χάρτη
/// εξακολουθεί να ζωγραφίζεται.
///
/// Καθαρή προσθήκη στήλης με προεπιλογή: παλαιότερη έκδοση της εφαρμογής που
/// αγνοεί το `kind` συνεχίζει να ανοίγει τη βάση και να γράφει κανονικά.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες — η στήλη μπαίνει μόνο αν λείπει.
Future<void> migrateDatabaseToV58(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(departments)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('kind')) {
    await db.execute(
      "ALTER TABLE departments ADD COLUMN kind TEXT NOT NULL DEFAULT 'hospital'",
    );
  }
}

/// v57: κάθε χρήστης αποκτά το δικό του εικονίδιο.
///
/// Η στήλη κρατά **κλειδί καταλόγου** (`gorilla`), όχι διαδρομή αρχείου: έτσι
/// τα αρχεία μπορούν να μετακινηθούν ή να αλλάξουν μορφή χωρίς να πειραχτεί
/// καμία εγγραφή.
///
/// Τα προφίλ που υπάρχουν ήδη παίρνουν κι αυτά εικονίδιο, εδώ. Χωρίς αυτό, μια
/// βάση με πέντε συναδέλφους θα έδειχνε πέντε ίδια ανθρωπάκια μέχρι να μπει ο
/// καθένας στην καρτέλα του — δηλαδή η λειτουργία θα φαινόταν σπασμένη σε
/// όλους όσους την περίμεναν.
///
/// Η ανάθεση σέβεται το ίδιο συμβόλαιο με τη ζωντανή εφαρμογή: **δύο ενεργά
/// προφίλ δεν κρατούν ποτέ το ίδιο εικονίδιο**, και όταν τα εικονίδια
/// τελειώσουν τα υπόλοιπα προφίλ μένουν με το κλασικό ανθρωπάκι.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες — η στήλη μπαίνει μόνο αν λείπει,
/// και το γέμισμα αφορά μόνο όσα προφίλ δεν έχουν ήδη εικονίδιο.
Future<void> migrateDatabaseToV57(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(operators)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('avatar_key')) {
    await db.execute('ALTER TABLE operators ADD COLUMN avatar_key TEXT');
  }
  await assignAvatarsToExistingOperators(db);
}

/// v56: πίνακας διακομιστών με στοιχεία διαχειριστή.
///
/// Γενικός επίτηδες — ένας διακομιστής είναι απλώς μηχάνημα με λογαριασμό
/// διαχειριστή. Η πρώτη λειτουργία που τον χρησιμοποιεί είναι η αποσύνδεση
/// χρήστη· η επόμενη (π.χ. επανεκκίνηση) δεν θα χρειαστεί αλλαγή σχήματος,
/// γι' αυτό δεν υπάρχει στήλη «ικανοτήτων».
///
/// Καθαρή προσθήκη πίνακα: παλαιότερη έκδοση της εφαρμογής που αγνοεί τον
/// `servers` συνεχίζει να ανοίγει τη βάση κανονικά.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες — το seed κοιτά αν ο πίνακας
/// είναι κενός.
Future<void> migrateDatabaseToV56(Database db) async {
  await db.execute(kCreateServersTable);
  await seedServersIfEmpty(db);
}

/// v55: κάθε εργαλείο απομακρυσμένης δηλώνει πόσο αργεί να ανοίξει.
///
/// Το κουμπί σύνδεσης κλείδωνε μόνο όσο κρατούσε η **παράδοση** της διεργασίας
/// στα Windows — λίγα χιλιοστά του δευτερολέπτου — ενώ η απομακρυσμένη
/// επιφάνεια εμφανιζόταν δεκάδες δευτερόλεπτα αργότερα. Στο ενδιάμεσο κενό,
/// κάθε πάτημα άνοιγε **νέα συνεδρία**: επτά πατήματα, επτά συνεδρίες.
///
/// Η στήλη κρατά την **κοινή αφετηρία ανά εργαλείο** (το RDP αργεί, το AnyDesk
/// όχι). Ο πραγματικός χρόνος αλλάζει από μηχάνημα σε μηχάνημα, γι' αυτό ο
/// καθένας τον παρακάμπτει τοπικά — η παράκαμψη ζει στις προτιμήσεις του
/// υπολογιστή, όχι εδώ.
///
/// Καθαρή προσθήκη με `DEFAULT`: παλαιότερη έκδοση της εφαρμογής που γράφει
/// στον πίνακα χωρίς να ξέρει τη στήλη δεν σκοντάφτει στο `NOT NULL`.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες.
Future<void> migrateDatabaseToV55(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(remote_tools)');
  if (info.isEmpty) return;
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('connect_wait_seconds')) {
    await db.execute(
      'ALTER TABLE remote_tools '
      'ADD COLUMN connect_wait_seconds INTEGER NOT NULL DEFAULT 30',
    );
  }
}

/// v54: οι κλήσεις μαθαίνουν ποιος τις κατέγραψε.
///
/// Ίδιο σχέδιο με τη v53 των εκκρεμοτήτων, για τους ίδιους λόγους: σκέτο id
/// χωρίς δεσμό προς `operators` (ο `calls` είναι γνωστός σε παλαιότερες
/// εκδόσεις της εφαρμογής), και οι υπάρχουσες γραμμές μένουν κενές — κανείς
/// δεν ξέρει ποιος τις κατέγραψε, και το να αποδοθούν σε κάποιον θα ήταν
/// εφεύρεση.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες.
Future<void> migrateDatabaseToV54(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(calls)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('created_by_operator_id')) {
    await db.execute(
      'ALTER TABLE calls ADD COLUMN created_by_operator_id INTEGER',
    );
  }
}

/// v53: οι εκκρεμότητες μαθαίνουν ποιος τις άνοιξε και σε ποιον ανήκουν.
///
/// **Χωρίς foreign key προς `operators`, σκόπιμα.** Ο `tasks` είναι πίνακας που
/// γνωρίζει και παλαιότερη έκδοση της εφαρμογής· δέσμευση προς πίνακα που
/// εκείνη αγνοεί θα της απαγόρευε τη βάση. Ακολουθείται το μοτίβο των ήδη
/// υπαρχουσών `caller_id` / `department_id`: σκέτο id, χωρίς δεσμό.
///
/// Κρατιέται **id** και όχι όνομα, για δύο λόγους: μια μετονομασία προφίλ δεν
/// αποσυνδέει τις εκκρεμότητές του, και η σύγκριση δεν πέφτει στην παγίδα του
/// `COLLATE NOCASE`, που αγνοεί πεζά/κεφαλαία μόνο στα λατινικά.
///
/// Οι υπάρχουσες γραμμές μένουν κενές και διαβάζονται «Χωρίς χρήστη»: κανείς
/// δεν ξέρει ποιος τις άνοιξε, και το να αποδοθούν στον πρώτο τυχόντα θα ήταν
/// εφεύρεση.
///
/// Το `assigned_operator_id` γράφεται από τη 2η φάση της ανάθεσης — μπαίνει
/// τώρα ώστε η κοινόχρηστη βάση να μη χρειαστεί δεύτερο γύρο αναβάθμισης σε
/// όλα τα μηχανήματα.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες.
Future<void> migrateDatabaseToV53(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(tasks)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('created_by_operator_id')) {
    await db.execute(
      'ALTER TABLE tasks ADD COLUMN created_by_operator_id INTEGER',
    );
  }
  if (!columns.contains('assigned_operator_id')) {
    await db.execute(
      'ALTER TABLE tasks ADD COLUMN assigned_operator_id INTEGER',
    );
  }
}

/// v52: `operator_presence.instance` — ποιο ανοιχτό αντίγραφο κρατά το ίχνος.
///
/// Το ίχνος ανήκε στο πρόσωπο και όχι στο ανοιχτό παράθυρο, οπότε μια «Αλλαγή
/// χρήστη» άφηνε δύο ανθρώπους να φαίνονται συνδεδεμένοι στον ίδιο υπολογιστή
/// ταυτόχρονα, ώσπου να παλιώσει το ίχνος του προηγούμενου.
///
/// Οι υπάρχουσες γραμμές μένουν με κενή στήλη: κρατούν την τελευταία τους
/// σύνδεση ως ιστορικό, αλλά κανείς δεν λέγεται «συνδεδεμένος τώρα» μέχρι να
/// γράψει ο πρώτος παλμός — και μόνο όποιος έχει όντως την εφαρμογή ανοιχτή θα
/// γράψει.
Future<void> migrateDatabaseToV52(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(operator_presence)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('instance')) {
    await db.execute('ALTER TABLE operator_presence ADD COLUMN instance TEXT');
  }
}

/// v51: ο υπάλληλος λέγεται «Υπάλληλος» και μέσα στην αναζήτηση (μόνο δεδομένα).
///
/// Η οθόνη μετονομάστηκε όταν η λέξη «Χρήστης» δόθηκε σε όσους χειρίζονται την
/// εφαρμογή· το ευρετήριο και το όνομα της ενέργειας έμειναν πίσω. Επειδή και
/// τα δύο γράφονται τη στιγμή της καταγραφής, οι ήδη γραμμένες εγγραφές τα
/// κουβαλούν — μια εγγραφή που η οθόνη δείχνει ως «Υπάλληλος» δεν βρισκόταν με
/// τη λέξη «υπάλληλος».
///
/// Η μετονομασία δένεται ρητά στον τύπο `user`. Η λέξη «ΧΡΗΣΤΗ» δεν είναι πια
/// άδεια: την πήραν τα προφίλ χειριστών, που γράφουν «ΤΡΟΠΟΠΟΙΗΣΗ ΧΡΗΣΤΗ» με
/// τύπο `operator`. Χωρίς τη δέσμευση, μια δεύτερη εκτέλεση της αναβάθμισης θα
/// βάφτιζε τα προφίλ «ΥΠΑΛΛΗΛΟΥ» και θα έλεγαν για πάντα το λάθος πράγμα.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες.
Future<void> migrateDatabaseToV51(Database db) async {
  const renames = <String, String>{
    'ΤΡΟΠΟΠΟΙΗΣΗ ΧΡΗΣΤΗ': AuditActions.modifyUser,
    'ΔΗΜΙΟΥΡΓΙΑ ΧΡΗΣΤΗ': AuditActions.createUser,
  };
  for (final entry in renames.entries) {
    await db.update(
      'audit_log',
      {'action': entry.value},
      where: 'action = ? AND entity_type = ?',
      whereArgs: [entry.key, AuditEntityTypes.user],
    );
  }
  await AuditService.migrateRebuildAuditSearchTextIndex(db);
}

/// v50: πίνακας `operator_presence` — ποιος είδε τη βάση, από ποιον σταθμό,
/// πότε τελευταία φορά.
///
/// Καθαρή προσθήκη, χωρίς δεσμούς και χωρίς καμία εγγραφή: οι γραμμές γεννιούνται
/// μόνες τους μόλις κάποιος συνδεθεί. Παλαιότερη έκδοση της εφαρμογής αγνοεί τον
/// πίνακα και ανοίγει τη βάση κανονικά.
Future<void> migrateDatabaseToV50(Database db) async {
  await db.execute(kCreateOperatorPresenceTable);
}

/// Κλειδιά που δεν διαβάζει καμία ροή της εφαρμογής και φεύγουν στην v49.
///
/// Επαληθεύτηκαν ένα προς ένα: μηδέν αναφορές στο `lib/`. Το `test_target_ip`
/// είναι η λεπτή περίπτωση — ως **στήλη** του `remote_tools` είναι ζωντανή και
/// σε χρήση (πεδίο δοκιμής IP ανά εργαλείο)· ως **κλειδί ρυθμίσεων** δεν το
/// γράφει ούτε το διαβάζει κανείς. Η διαγραφή αφορά μόνο το κλειδί.
const List<String> kDeadAppSettingKeysV49 = <String>[
  // Κωδικός σε απλό κείμενο, μέσα σε πίνακα ορατό από την Περιήγηση Βάσης.
  'vnc_password',
  // Σημαίες παλιών μεταπτώσεων, ολοκληρωμένων προ πολλού.
  'departments_migration_done',
  'phones_m2m_migration_done',
  'users_normalized_v1',
  'test_target_ip',
];

/// v49: καθαρισμός νεκρών κλειδιών από το `app_settings` (μόνο δεδομένα).
///
/// Idempotent και ακίνδυνη: αν τα κλειδιά δεν υπάρχουν, δεν αλλάζει τίποτα.
/// Καμία δομή δεν αγγίζεται, οπότε παλαιότερη έκδοση της εφαρμογής συνεχίζει
/// να ανοίγει τη βάση κανονικά.
Future<void> migrateDatabaseToV49(Database db) async {
  final existing = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'app_settings'",
  );
  if (existing.isEmpty) return;
  final placeholders = List<String>.filled(
    kDeadAppSettingKeysV49.length,
    '?',
  ).join(', ');
  await db.delete(
    'app_settings',
    where: 'key IN ($placeholders)',
    whereArgs: kDeadAppSettingKeysV49,
  );
}

/// v48: πίνακας `operator_settings` — οι προσωπικές ρυθμίσεις κάθε χρήστη.
///
/// Καθαρή προσθήκη, χωρίς δεσμούς, όπως και ο `operators`: παλαιότερη έκδοση
/// της εφαρμογής αγνοεί τον πίνακα και ανοίγει τη βάση κανονικά. Καμία εγγραφή
/// δεν δημιουργείται εδώ — οι τιμές γεννιούνται όταν ο κάθε χρήστης πρωτοδεί
/// (ή πρωτοαλλάξει) τις ρυθμίσεις του.
Future<void> migrateDatabaseToV48(Database db) async {
  await db.execute(kCreateOperatorSettingsTable);
}

/// v47: πίνακας `operators` — οι χρήστες της ίδιας της εφαρμογής.
///
/// Καθαρή προσθήκη: κανένας υπάρχων πίνακας δεν αγγίζεται και καμία εγγραφή δεν
/// δημιουργείται. Το πρώτο προφίλ γεννιέται στην εκκίνηση, από τον λογαριασμό
/// Windows εκείνου που ανοίγει τη βάση — όχι εδώ, γιατί η μετάπτωση δεν ξέρει
/// ποιος τρέχει και θα έγραφε λάθος όνομα.
Future<void> migrateDatabaseToV47(Database db) async {
  await db.execute(kCreateOperatorsTable);
  await db.execute(kCreateOperatorsWindowsAccountIndex);
}

/// v46: καθάρισμα των ρυθμίσεων της καταργημένης «Αυτόματης σύνδεσης Help
/// Desk» (μόνο δεδομένα, idempotent).
///
/// Η λειτουργία αφαιρέθηκε γιατί δεν μπορούσε να δουλέψει: η εφαρμογή δεν
/// μεταφέρει συνεδρία στον εξωτερικό περιηγητή. Μαζί της φεύγει και ο κωδικός
/// web console που φύλαγε το `app_settings` σε απλό κείμενο — καμία ροή δεν
/// τον διαβάζει πια, οπότε δεν έχει λόγο να μείνει στο αρχείο.
Future<void> migrateDatabaseToV46(Database db) async {
  final existing = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'app_settings'",
  );
  if (existing.isEmpty) return;
  await db.delete(
    'app_settings',
    where: 'key IN (?, ?, ?, ?)',
    whereArgs: [
      'lansweeper_helpdesk_auto_login',
      'lansweeper_helpdesk_login_url',
      'lansweeper_helpdesk_web_username',
      'lansweeper_helpdesk_web_password',
    ],
  );
}

/// v45: `departments.lansweeper_usernames` — οι γενικοί λογαριασμοί που
/// χρεώνονται τα αιτήματα ενός τμήματος όταν ο καλών είναι άγνωστος.
///
/// Κενή από προεπιλογή: όσο δεν συμπληρωθεί, το ticket βγαίνει όπως πριν.
Future<void> migrateDatabaseToV45(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(departments)');
  final columns = info.map((r) => r['name'] as String).toSet();
  if (!columns.contains('lansweeper_usernames')) {
    await db.execute(
      'ALTER TABLE departments ADD COLUMN lansweeper_usernames TEXT',
    );
  }
}

/// v44: αναγνωριστικά Lansweeper — `users.lansweeper_username` (τομέας\όνομα ή
/// email) και `equipment.lansweeper_asset_name` (όνομα asset).
///
/// Κενές από προεπιλογή: ο εξοπλισμός καλύπτεται από τον κανόνα «PC + κωδικός»
/// χωρίς συμπλήρωση, ενώ ο χρήστης χωρίς αναγνωριστικό απλώς δεν μπαίνει ως
/// αιτών — το ticket βγαίνει όπως πριν.
Future<void> migrateDatabaseToV44(Database db) async {
  final usersInfo = await db.rawQuery('PRAGMA table_info(users)');
  final userColumns = usersInfo.map((r) => r['name'] as String).toSet();
  if (!userColumns.contains('lansweeper_username')) {
    await db.execute('ALTER TABLE users ADD COLUMN lansweeper_username TEXT');
  }

  final equipmentInfo = await db.rawQuery('PRAGMA table_info(equipment)');
  final equipmentColumns = equipmentInfo
      .map((r) => r['name'] as String)
      .toSet();
  if (!equipmentColumns.contains('lansweeper_asset_name')) {
    await db.execute(
      'ALTER TABLE equipment ADD COLUMN lansweeper_asset_name TEXT',
    );
  }
}

/// v39: ανακατασκευή `search_text` μετά τη συμπλήρωση των ελληνικών ετικετών
/// πεδίων (idempotent).
///
/// Το ευρετήριο αναζήτησης γράφεται τη στιγμή της εγγραφής, οπότε οι παλιές
/// γραμμές κουβαλούν ακόμη τα αγγλικά κλειδιά (`equipment code`). Χωρίς αυτό,
/// αναζήτηση για «κωδικός εξοπλισμού» θα έβρισκε μόνο ό,τι γράφτηκε από εδώ
/// και πέρα.
Future<void> migrateDatabaseToV39(Database db) async {
  await AuditService.migrateRebuildAuditSearchTextIndex(db);
}

/// v40: `tasks.completed_at` — η στιγμή που ολοκληρώθηκε η εκκρεμότητα.
///
/// Το `updated_at` ξαναγράφεται σε κάθε αποθήκευση, οπότε η αναίρεση της
/// ολοκλήρωσης έσβηνε την ίδια πληροφορία που θέλει να δείξει μετά. Οι ήδη
/// κλειστές εγγραφές κρατούν το `updated_at` τους ως αφετηρία.
Future<void> migrateDatabaseToV40(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(tasks)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('completed_at')) {
    await db.execute('ALTER TABLE tasks ADD COLUMN completed_at TEXT');
  }
  await db.rawUpdate(
    "UPDATE tasks SET completed_at = updated_at "
    "WHERE status = 'closed' AND completed_at IS NULL",
  );
}

/// v41: το εξευγενισμένο κείμενο του ticket επιστρέφει στην κλήση.
///
/// Το `issue` κρατά αυτούσιο ό,τι γράφτηκε στο τηλέφωνο — τηλεγραφικά και
/// ανορθόγραφα. Είναι το κλειδί με το οποίο θα ξαναειπωθεί το ίδιο πρόβλημα την
/// επόμενη φορά, οπότε δεν αντικαθίσταται ποτέ· το καθαρό κείμενο ζει δίπλα του.
///
/// Η στήλη `solution` είχε καταργηθεί στην v0.9.2 μαζί με το χειροκίνητο πεδίο
/// «Λύση» της καρτέλας — εκεί ήταν άδειο πεδίο προς συμπλήρωση. Επιστρέφει με
/// άλλο ρόλο: γεμίζει από τη φόρμα Lansweeper, όπου το κείμενο γράφεται έτσι κι
/// αλλιώς. Βάσεις που πρόλαβαν την παλιά στήλη τη βρίσκουν εδώ κενή.
Future<void> migrateDatabaseToV41(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(calls)');
  final names = info.map((r) => r['name'] as String).toSet();
  const columns = ['issue_refined', 'solution', 'refined_source', 'refined_at'];
  for (final column in columns) {
    if (names.contains(column)) continue;
    await db.execute('ALTER TABLE calls ADD COLUMN $column TEXT');
  }
}

/// v42: ο `knowledge_base` από τέσσερις άδειες στήλες γίνεται Βάση Γνώσης.
///
/// Ο πίνακας υπήρχε από την αρχή αλλά καμία ροή δεν έγραψε ποτέ σε αυτόν, οπότε
/// στην πράξη είναι άδειος παντού. Όταν είναι, ξαναχτίζεται καθαρά με το πλήρες
/// σχήμα (συμπεριλαμβανομένων των foreign keys, που το `ALTER TABLE` δεν μπορεί
/// να προσθέσει). Αν κάποια βάση έχει εντούτοις γραμμές, τις κρατά και δέχεται
/// μόνο τις στήλες που λείπουν — δεδομένα δεν πετιούνται ποτέ από μετάπτωση.
Future<void> migrateDatabaseToV42(Database db) async {
  final existing = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'knowledge_base'",
  );
  if (existing.isEmpty) {
    await db.execute(kCreateKnowledgeBaseTable);
    return;
  }

  final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM knowledge_base');
  final count = (rows.first['c'] as int?) ?? 0;
  if (count == 0) {
    await db.execute('DROP TABLE knowledge_base');
    await db.execute(kCreateKnowledgeBaseTable);
    return;
  }

  final info = await db.rawQuery('PRAGMA table_info(knowledge_base)');
  final names = info.map((r) => r['name'] as String).toSet();
  const textColumns = [
    'symptom',
    'last_used_at',
    'created_at',
    'updated_at',
    'search_index',
  ];
  for (final column in textColumns) {
    if (names.contains(column)) continue;
    await db.execute('ALTER TABLE knowledge_base ADD COLUMN $column TEXT');
  }
  for (final column in ['category_id', 'source_call_id']) {
    if (names.contains(column)) continue;
    await db.execute('ALTER TABLE knowledge_base ADD COLUMN $column INTEGER');
  }
  if (!names.contains('times_used')) {
    await db.execute(
      'ALTER TABLE knowledge_base ADD COLUMN times_used INTEGER NOT NULL DEFAULT 0',
    );
  }
}

/// v43: κάθε κλήση έχει ΜΙΑ Περιγραφή — η `issue_refined` καταργείται.
///
/// Το μοντέλο «ωμό + καθαρό δίπλα-δίπλα» της v41 αναιρείται συνειδητά
/// (απόφαση 10/08/2026): το ωμό το γράφει μόνο ο χρήστης, βιαστικά και
/// δυσλεξικά, και από τη στιγμή που υπάρχει καθαρό κείμενο δεν έχει αξία για
/// κανέναν. Όπου υπάρχει καθαρό, γίνεται η νέα τιμή του `issue` — το πρόχειρο
/// χάνεται οριστικά — και το ευρετήριο αναζήτησης ξαναχτίζεται ώστε να
/// δεικτοδοτεί μόνο το κείμενο που πλέον υπάρχει.
Future<void> migrateDatabaseToV43(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(calls)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('issue_refined')) return;

  // Τα ids ΠΡΙΝ από την αντικατάσταση: μετά το DROP δεν υπάρχει τρόπος να
  // ξεχωρίσεις ποιες κλήσεις χρειάζονται νέο ευρετήριο.
  final affected = await db.rawQuery(
    "SELECT id FROM calls WHERE issue_refined IS NOT NULL AND trim(issue_refined) != ''",
  );
  await db.execute(
    "UPDATE calls SET issue = issue_refined "
    "WHERE issue_refined IS NOT NULL AND trim(issue_refined) != ''",
  );
  await db.execute('ALTER TABLE calls DROP COLUMN issue_refined');

  final searchIndex = CallsSearchIndex(db);
  for (final row in affected) {
    final id = row['id'];
    if (id is! int) continue;
    await searchIndex.rebuildSearchIndexForCallIdInTxn(db, id);
  }
}

/// Καταγράφει στο Ιστορικό τι αποσυνδέθηκε ή σβήστηκε από την αναβάθμιση v38.
///
/// Μία εγγραφή ανά είδος με το πλήθος, και όχι μία ανά γραμμή: η αναβάθμιση δεν
/// είναι ενέργεια χρήστη, και «3 συσχετίσεις χρήστη-τηλεφώνου με ανύπαρκτο
/// χρήστη» λέει ό,τι χρειάζεται. Σιωπηλή διόρθωση όμως δεν γίνεται — ο χρήστης
/// πρέπει να μπορεί να δει γιατί μια σύνδεση δεν υπάρχει πια.
Future<void> _logForeignKeyRepairs(
  Database db,
  Map<String, int> repaired,
) async {
  if (repaired.isEmpty) return;
  final user = AuditService.performingUser();
  for (final entry in repaired.entries) {
    await AuditService.log(
      db,
      action: DatabaseHelper.auditActionIntegrityFix,
      userPerforming: user,
      details:
          'Αναβάθμιση σχήματος v38: ${entry.value} ${entry.key} '
          '— δεν αντιστοιχούσαν σε υπαρκτή εγγραφή.',
      newValues: <String, dynamic>{'count': entry.value},
    );
  }
}

/// v37: προσθήκη του Lansweeper ticket στο `calls.search_index` (μόνο δεδομένα).
///
/// Ξαναχτίζει το ευρετήριο ΜΟΝΟ των κλήσεων που έχουν ticket — οι υπόλοιπες
/// δεν αλλάζουν, οπότε η μετάπτωση κοστίζει όσο το πλήθος των περασμένων.
Future<void> migrateDatabaseToV37(Database db) async {
  await db.transaction((txn) async {
    final rows = await txn.query(
      'calls',
      columns: ['id'],
      where:
          "lansweeper_main_ticket_id IS NOT NULL "
          "AND TRIM(lansweeper_main_ticket_id) <> ''",
    );
    final index = CallsSearchIndex(db);
    for (final row in rows) {
      final id = row['id'];
      if (id is! int) continue;
      await index.rebuildSearchIndexForCallIdInTxn(txn, id);
    }
  });
}

/// v36: ανακατασκευή search_text με ελληνικές ετικέτες audit (idempotent).
Future<void> migrateDatabaseToV36(Database db) async {
  await AuditService.migrateRebuildAuditSearchTextIndex(db);
}

/// v35: αναδρομικός καθαρισμός παλιών εγγραφών audit (μόνο δεδομένα, idempotent).
Future<void> migrateDatabaseToV35(Database db) async {
  await db.transaction((txn) async {
    var mergedCount = 0;
    var deletedCount = 0;

    deletedCount += await _v35CleanupSideEntityLinkRows(txn);
    mergedCount += await _v35MergeEquipmentRemoteParamsPairs(txn);
    final mergeResult = await _v35MergeDuplicateModifyRows(txn);
    mergedCount += mergeResult.merged;
    deletedCount += mergeResult.deleted;

    await AuditService.rebuildAllSearchTexts(txn);

    if (mergedCount > 0 || deletedCount > 0) {
      final user = AuditService.performingUser();
      await AuditService.log(
        txn,
        action: 'ΕΠΙΔΙΟΡΘΩΣΗ ΑΚΕΡΑΙΟΤΗΤΑΣ',
        userPerforming: user,
        entityType: AuditEntityTypes.maintenance,
        details: 'auditHistoryCleanupV35',
        newValues: {'rows_merged': mergedCount, 'rows_deleted': deletedCount},
      );
    }
  });
}

const int _kAuditMergeWindowSeconds = 2;

bool _v35IsModifyAction(String? action) {
  if (action == null) return false;
  final t = action.trim();
  if (t.isEmpty) return false;
  if (AuditActions.isGenericModifyAction(t)) return true;
  return t.startsWith('ΤΡΟΠΟΠΟΙΗΣΗ');
}

DateTime? _v35ParseTimestamp(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  return DateTime.tryParse(raw.trim());
}

bool _v35WithinMergeWindow(String? tsA, String? tsB) {
  final a = _v35ParseTimestamp(tsA);
  final b = _v35ParseTimestamp(tsB);
  if (a == null || b == null) return false;
  return a.difference(b).inSeconds.abs() <= _kAuditMergeWindowSeconds;
}

bool _v35GroupWithinWindow(List<Map<String, Object?>> rows) {
  if (rows.length < 2) return false;
  DateTime? minTs;
  DateTime? maxTs;
  for (final row in rows) {
    final ts = _v35ParseTimestamp(row['timestamp'] as String?);
    if (ts == null) return false;
    minTs = minTs == null || ts.isBefore(minTs) ? ts : minTs;
    maxTs = maxTs == null || ts.isAfter(maxTs) ? ts : maxTs;
  }
  if (minTs == null || maxTs == null) return false;
  return maxTs.difference(minTs).inSeconds <= _kAuditMergeWindowSeconds;
}

Map<String, dynamic>? _v35DecodeJsonMap(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) {
      return decoded.map((k, v) => MapEntry(k.toString(), v));
    }
  } catch (_) {}
  return null;
}

int _v35RowId(Map<String, Object?> row) {
  final idRaw = row['id'];
  if (idRaw is int) return idRaw;
  return (idRaw as num).toInt();
}

String _v35EntityTablePrefix(String entityType) {
  switch (entityType) {
    case AuditEntityTypes.user:
      return 'users';
    case AuditEntityTypes.department:
      return 'departments';
    case AuditEntityTypes.equipment:
      return 'equipment';
    case AuditEntityTypes.phone:
      return 'phones';
    case AuditEntityTypes.category:
      return 'categories';
    case AuditEntityTypes.call:
      return 'calls';
    case AuditEntityTypes.task:
      return 'tasks';
    default:
      return entityType;
  }
}

bool _v35HasLinkedUserPayload(
  Map<String, dynamic>? oldMap,
  Map<String, dynamic>? newMap,
) {
  return oldMap?.containsKey('linked_user_id') == true ||
      newMap?.containsKey('linked_user_id') == true;
}

bool _v35IsSideEntityLinkRow(Map<String, Object?> row) {
  final entityType = (row['entity_type'] as String?)?.trim();
  if (entityType != AuditEntityTypes.phone &&
      entityType != AuditEntityTypes.equipment) {
    return false;
  }
  final oldMap = _v35DecodeJsonMap(row['old_values_json'] as String?);
  final newMap = _v35DecodeJsonMap(row['new_values_json'] as String?);
  if (entityType == AuditEntityTypes.phone) {
    return _v35HasLinkedUserPayload(oldMap, newMap);
  }
  final details = (row['details'] as String?)?.toLowerCase() ?? '';
  if (details.contains('σύνδεση χρήστη') ||
      details.contains('αποσύνδεση χρήστη')) {
    return true;
  }
  return oldMap?.containsKey('linked_users') == true ||
      newMap?.containsKey('linked_users') == true;
}

bool _v35IsUserSideLinkRow(Map<String, Object?> row) {
  if ((row['entity_type'] as String?)?.trim() != AuditEntityTypes.user) {
    return false;
  }
  if (!_v35IsModifyAction(row['action'] as String?)) return false;
  final details = (row['details'] as String?) ?? '';
  if (details.contains('Προσθήκη τηλεφών') ||
      details.contains('Αποσύνδεση τηλεφών') ||
      details.contains('Προσθήκη εξοπλισμ') ||
      details.contains('Αποσύνδεση εξοπλισμ')) {
    return true;
  }
  final oldMap = _v35DecodeJsonMap(row['old_values_json'] as String?);
  final newMap = _v35DecodeJsonMap(row['new_values_json'] as String?);
  return oldMap?.containsKey('linked_phone_numbers') == true ||
      newMap?.containsKey('linked_phone_numbers') == true ||
      oldMap?.containsKey('linked_equipment') == true ||
      newMap?.containsKey('linked_equipment') == true;
}

String _v35MergeDetailsIfMissing(String? base, String? extra) {
  final b = base?.trim() ?? '';
  final e = extra?.trim() ?? '';
  if (e.isEmpty) return b;
  if (b.isEmpty) return e;
  if (b.contains(e)) return b;
  return '$b · $e';
}

Future<int> _v35CleanupSideEntityLinkRows(DatabaseExecutor txn) async {
  final rows = await txn.query('audit_log', orderBy: 'timestamp ASC, id ASC');
  if (rows.isEmpty) return 0;

  final userRows = rows.where(_v35IsUserSideLinkRow).toList();
  if (userRows.isEmpty) return 0;

  var deleted = 0;
  for (final sideRow in rows.where(_v35IsSideEntityLinkRow)) {
    final sideTs = sideRow['timestamp'] as String?;
    Map<String, Object?>? matchedUser;
    for (final userRow in userRows) {
      if (!_v35WithinMergeWindow(sideTs, userRow['timestamp'] as String?)) {
        continue;
      }
      if (sideRow['entity_type'] == AuditEntityTypes.phone) {
        final sideOld = _v35DecodeJsonMap(
          sideRow['old_values_json'] as String?,
        );
        final sideNew = _v35DecodeJsonMap(
          sideRow['new_values_json'] as String?,
        );
        final linkedUserId =
            sideNew?['linked_user_id'] ?? sideOld?['linked_user_id'];
        final userEntityId = userRow['entity_id'];
        if (linkedUserId != null &&
            userEntityId != null &&
            '$linkedUserId' == '$userEntityId') {
          matchedUser = userRow;
          break;
        }
      } else {
        matchedUser = userRow;
        break;
      }
    }
    if (matchedUser == null) continue;

    final sideDetails = sideRow['details'] as String?;
    final userDetails = matchedUser['details'] as String?;
    final mergedDetails = _v35MergeDetailsIfMissing(userDetails, sideDetails);
    if (mergedDetails != (userDetails ?? '')) {
      await txn.update(
        'audit_log',
        {'details': mergedDetails},
        where: 'id = ?',
        whereArgs: [_v35RowId(matchedUser)],
      );
    }

    await txn.delete(
      'audit_log',
      where: 'id = ?',
      whereArgs: [_v35RowId(sideRow)],
    );
    deleted++;
  }
  return deleted;
}

bool _v35IsRemoteParamsRemoval(
  Map<String, dynamic>? oldMap,
  Map<String, dynamic>? newMap,
) {
  if (oldMap == null || newMap == null) return false;
  if (!oldMap.containsKey('remote_params')) return false;
  if (!newMap.containsKey('remote_params')) return false;
  final oldVal = oldMap['remote_params'];
  final newVal = newMap['remote_params'];
  final oldEmpty =
      oldVal == null ||
      '$oldVal'.trim().isEmpty ||
      '$oldVal' == '{}' ||
      '$oldVal' == '[]';
  final newEmpty =
      newVal == null ||
      '$newVal'.trim().isEmpty ||
      '$newVal' == '{}' ||
      '$newVal' == '[]';
  return !oldEmpty && newEmpty;
}

bool _v35IsRemoteParamsAddition(
  Map<String, dynamic>? oldMap,
  Map<String, dynamic>? newMap,
) {
  if (oldMap == null || newMap == null) return false;
  if (!oldMap.containsKey('remote_params')) return false;
  if (!newMap.containsKey('remote_params')) return false;
  final oldVal = oldMap['remote_params'];
  final newVal = newMap['remote_params'];
  final oldEmpty =
      oldVal == null ||
      '$oldVal'.trim().isEmpty ||
      '$oldVal' == '{}' ||
      '$oldVal' == '[]';
  final newEmpty =
      newVal == null ||
      '$newVal'.trim().isEmpty ||
      '$newVal' == '{}' ||
      '$newVal' == '[]';
  return oldEmpty && !newEmpty;
}

Future<int> _v35MergeEquipmentRemoteParamsPairs(DatabaseExecutor txn) async {
  final rows = await txn.query(
    'audit_log',
    where: 'entity_type = ?',
    whereArgs: [AuditEntityTypes.equipment],
    orderBy: 'entity_id ASC, timestamp ASC, id ASC',
  );
  if (rows.length < 2) return 0;

  final byEntity = <int, List<Map<String, Object?>>>{};
  for (final row in rows) {
    if (!_v35IsModifyAction(row['action'] as String?)) continue;
    final entityId = row['entity_id'];
    if (entityId == null) continue;
    final id = entityId is int ? entityId : (entityId as num).toInt();
    byEntity.putIfAbsent(id, () => []).add(row);
  }

  var merged = 0;
  for (final group in byEntity.values) {
    if (group.length < 2) continue;
    for (var i = 0; i < group.length - 1; i++) {
      final a = group[i];
      for (var j = i + 1; j < group.length; j++) {
        final b = group[j];
        if (!_v35WithinMergeWindow(
          a['timestamp'] as String?,
          b['timestamp'] as String?,
        )) {
          continue;
        }
        final aOld = _v35DecodeJsonMap(a['old_values_json'] as String?);
        final aNew = _v35DecodeJsonMap(a['new_values_json'] as String?);
        final bOld = _v35DecodeJsonMap(b['old_values_json'] as String?);
        final bNew = _v35DecodeJsonMap(b['new_values_json'] as String?);

        Map<String, Object?>? removeRow;
        Map<String, Object?>? addRow;
        if (_v35IsRemoteParamsRemoval(aOld, aNew) &&
            _v35IsRemoteParamsAddition(bOld, bNew)) {
          removeRow = a;
          addRow = b;
        } else if (_v35IsRemoteParamsRemoval(bOld, bNew) &&
            _v35IsRemoteParamsAddition(aOld, aNew)) {
          removeRow = b;
          addRow = a;
        }
        if (removeRow == null || addRow == null) continue;

        final removeOld = _v35DecodeJsonMap(
          removeRow['old_values_json'] as String?,
        );
        final addNew = _v35DecodeJsonMap(addRow['new_values_json'] as String?);
        final mergedOld = <String, dynamic>{
          if (removeOld != null) 'remote_params': removeOld['remote_params'],
        };
        final mergedNew = <String, dynamic>{
          if (addNew != null) 'remote_params': addNew['remote_params'],
        };
        final entityId = removeRow['entity_id'] as int?;
        final keepId = _v35RowId(removeRow);
        final deleteId = _v35RowId(addRow);
        final details = AuditDiffHelper.buildMultiChangeDetails(
          entityType: AuditEntityTypes.equipment,
          entityId: entityId ?? 0,
          oldDiff: mergedOld,
          newDiff: mergedNew,
          baseDetails: 'equipment id=${entityId ?? 0}',
        );

        await txn.update(
          'audit_log',
          {
            'old_values_json': jsonEncode(mergedOld),
            'new_values_json': jsonEncode(mergedNew),
            'details': details,
          },
          where: 'id = ?',
          whereArgs: [keepId],
        );
        await txn.delete('audit_log', where: 'id = ?', whereArgs: [deleteId]);
        group.remove(addRow);
        merged++;
        break;
      }
    }
  }
  return merged;
}

Future<({int merged, int deleted})> _v35MergeDuplicateModifyRows(
  DatabaseExecutor txn,
) async {
  final rows = await txn.query(
    'audit_log',
    orderBy: 'entity_type ASC, entity_id ASC, timestamp ASC, id ASC',
  );
  if (rows.isEmpty) return (merged: 0, deleted: 0);

  final byEntity = <String, List<Map<String, Object?>>>{};
  for (final row in rows) {
    if (!_v35IsModifyAction(row['action'] as String?)) continue;
    final entityType = (row['entity_type'] as String?)?.trim();
    final entityId = row['entity_id'];
    if (entityType == null ||
        entityType.isEmpty ||
        entityId == null ||
        entityType == AuditEntityTypes.maintenance) {
      continue;
    }
    final key = '$entityType#$entityId';
    byEntity.putIfAbsent(key, () => []).add(row);
  }

  var merged = 0;
  var deleted = 0;
  for (final group in byEntity.values) {
    if (group.length < 2) continue;

    final clusters = <List<Map<String, Object?>>>[];
    for (final row in group) {
      var placed = false;
      for (final cluster in clusters) {
        if (_v35WithinMergeWindow(
              row['timestamp'] as String?,
              cluster.first['timestamp'] as String?,
            ) &&
            _v35GroupWithinWindow([...cluster, row])) {
          cluster.add(row);
          placed = true;
          break;
        }
      }
      if (!placed) {
        clusters.add([row]);
      }
    }

    for (final cluster in clusters) {
      if (cluster.length < 2) continue;
      cluster.sort((a, b) => _v35RowId(a).compareTo(_v35RowId(b)));
      final keep = cluster.first;
      final chain = cluster
          .map(
            (row) => (
              oldMap: _v35DecodeJsonMap(row['old_values_json'] as String?),
              newMap: _v35DecodeJsonMap(row['new_values_json'] as String?),
            ),
          )
          .toList();
      final diff = AuditDiffHelper.computeChainedDiff(chain);
      if (diff.oldDiff.isEmpty && diff.newDiff.isEmpty) continue;

      final entityType = (keep['entity_type'] as String?)?.trim() ?? '';
      final entityIdRaw = keep['entity_id'];
      final entityId = entityIdRaw is int
          ? entityIdRaw
          : (entityIdRaw as num?)?.toInt() ?? 0;
      final baseDetails = '${_v35EntityTablePrefix(entityType)} id=$entityId';
      final details = AuditDiffHelper.buildMultiChangeDetails(
        entityType: entityType,
        entityId: entityId,
        oldDiff: diff.oldDiff,
        newDiff: diff.newDiff,
        baseDetails: baseDetails,
      );

      await txn.update(
        'audit_log',
        {
          'old_values_json': jsonEncode(diff.oldDiff),
          'new_values_json': jsonEncode(diff.newDiff),
          'details': details,
        },
        where: 'id = ?',
        whereArgs: [_v35RowId(keep)],
      );

      for (var i = 1; i < cluster.length; i++) {
        await txn.delete(
          'audit_log',
          where: 'id = ?',
          whereArgs: [_v35RowId(cluster[i])],
        );
        deleted++;
      }
      merged++;
    }
  }
  return (merged: merged, deleted: deleted);
}

/// v34: μετονομασία γενικών ενεργειών audit σε ενέργειες ανά οντότητα (idempotent).
Future<void> migrateDatabaseToV34(Database db) async {
  final rows = await db.query(
    'audit_log',
    columns: ['id', 'action', 'entity_type'],
    where: "action IN ('ΤΡΟΠΟΠΟΙΗΣΗ', 'Τροποποίηση', 'τροποποίηση')",
  );
  if (rows.isEmpty) return;

  final batch = db.batch();
  var pending = 0;
  for (final row in rows) {
    final idRaw = row['id'];
    if (idRaw == null) continue;
    final id = idRaw is int ? idRaw : (idRaw as num).toInt();
    final entityType = row['entity_type'] as String?;
    final next = AuditActions.modifyActionForEntityType(entityType);
    if (next == null) continue;
    batch.update(
      'audit_log',
      {'action': next},
      where: 'id = ? AND action IN (?, ?, ?)',
      whereArgs: [id, 'ΤΡΟΠΟΠΟΙΗΣΗ', 'Τροποποίηση', 'τροποποίηση'],
    );
    pending++;
  }
  if (pending > 0) {
    await batch.commit(noResult: true);
  }
}

/// v33: ανακατασκευή ευρετηρίου `search_text` του audit_log (μόνο δεδομένα) —
/// καθαρίζει ετικέτες πεδίων που μπήκαν από ψευδο-αλλαγές αριθμητικών τιμών.
Future<void> migrateDatabaseToV33(Database db) async {
  await AuditService.migrateRebuildAuditSearchTextIndex(db);
}

/// v32: κανονικοποίηση παλιών εγγραφών audit «συσχέτιση από κλήση: …» (μόνο δεδομένα).
Future<void> migrateDatabaseToV32(Database db) async {
  const legacyPrefix = 'συσχέτιση από κλήση:';
  final rows = await db.query(
    'audit_log',
    columns: ['id', 'action', 'details'],
    where: 'action ${SqlLike.op}',
    whereArgs: [SqlLike.startsWith(legacyPrefix)],
  );
  if (rows.isEmpty) return;

  final batch = db.batch();
  var pending = 0;
  for (final row in rows) {
    final idRaw = row['id'];
    if (idRaw == null) continue;
    final id = idRaw is int ? idRaw : (idRaw as num).toInt();
    final action = (row['action'] as String?) ?? '';
    final normalized = normalizeLegacyCallAssociationAuditRow(
      action: action,
      details: row['details'] as String?,
    );
    if (normalized == null) continue;
    batch.update(
      'audit_log',
      {'action': normalized.action, 'details': normalized.details},
      where: 'id = ?',
      whereArgs: [id],
    );
    pending++;
  }
  if (pending > 0) {
    await batch.commit(noResult: true);
  }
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

/// Πίνακας προσωπικών λέξεων ορθογραφίας (Windows / custom lexicon).
Future<void> migrateUserDictionaryTable(Database db) async {
  await db.execute('''
      CREATE TABLE IF NOT EXISTS user_dictionary (
        word TEXT PRIMARY KEY
      )
    ''');
}

/// v8: στήλη `language` + backfill με [DictionaryRepository.detectDictionaryLanguage].
Future<void> migrateUserDictionaryLanguageColumn(Database db) async {
  final info = await db.rawQuery(
    'PRAGMA table_info(${AppConfig.userDictionaryTable})',
  );
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('language')) {
    await db.execute(
      'ALTER TABLE ${AppConfig.userDictionaryTable} ADD COLUMN language TEXT',
    );
  }
  final rows = await db.query(
    AppConfig.userDictionaryTable,
    columns: ['word', 'language'],
  );
  final batch = db.batch();
  var pending = 0;
  for (final r in rows) {
    final w = (r['word'] as String?)?.trim() ?? '';
    if (w.isEmpty) continue;
    final next = DictionaryRepository.detectDictionaryLanguage(w);
    final cur = r['language'] as String? ?? '';
    if (cur == next) continue;
    batch.update(
      AppConfig.userDictionaryTable,
      {'language': next},
      where: 'word = ?',
      whereArgs: [w],
    );
    pending++;
  }
  if (pending > 0) await batch.commit(noResult: true);
}

/// v9: `letters_count`, `diacritic_mark_count` + backfill + ευρετήρια.
Future<void> migrateLexiconWordMetricsColumns(Database db) async {
  Future<void> ensureColumns(String table) async {
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final names = info.map((r) => r['name'] as String).toSet();
    if (!names.contains('letters_count')) {
      await db.execute(
        'ALTER TABLE $table ADD COLUMN letters_count INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!names.contains('diacritic_mark_count')) {
      await db.execute(
        'ALTER TABLE $table ADD COLUMN diacritic_mark_count INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  await ensureColumns(AppConfig.fullDictionaryTable);
  await ensureColumns(AppConfig.userDictionaryTable);

  Future<void> backfillTable(String table, {required bool hasRowId}) async {
    final rows = await db.query(
      table,
      columns: hasRowId ? ['id', 'word'] : ['word'],
    );
    const chunk = 400;
    for (var i = 0; i < rows.length; i += chunk) {
      final end = (i + chunk > rows.length) ? rows.length : i + chunk;
      final slice = rows.sublist(i, end);
      final batch = db.batch();
      for (final r in slice) {
        final w = (r['word'] as String?) ?? '';
        final m = LexiconWordMetrics.compute(w);
        if (hasRowId) {
          final idRaw = r['id'];
          final id = idRaw is int ? idRaw : (idRaw as num).toInt();
          batch.update(
            table,
            {
              'letters_count': m.lettersCount,
              'diacritic_mark_count': m.diacriticMarkCount,
            },
            where: 'id = ?',
            whereArgs: [id],
          );
        } else {
          batch.update(
            table,
            {
              'letters_count': m.lettersCount,
              'diacritic_mark_count': m.diacriticMarkCount,
            },
            where: 'word = ?',
            whereArgs: [w],
          );
        }
      }
      await batch.commit(noResult: true);
    }
  }

  await backfillTable(AppConfig.fullDictionaryTable, hasRowId: true);
  await backfillTable(AppConfig.userDictionaryTable, hasRowId: false);

  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_full_dictionary_letters_count ON ${AppConfig.fullDictionaryTable}(letters_count)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_full_dictionary_diacritic_mark_count ON ${AppConfig.fullDictionaryTable}(diacritic_mark_count)',
  );
}

/// Πίνακας master λεξικού (v7).
Future<void> migrateFullDictionaryTable(Database db) async {
  await db.execute('''
      CREATE TABLE IF NOT EXISTS full_dictionary (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        word TEXT NOT NULL UNIQUE,
        normalized_word TEXT NOT NULL,
        source TEXT NOT NULL,
        language TEXT NOT NULL,
        category TEXT NOT NULL,
        created_at TEXT NOT NULL DEFAULT (datetime('now'))
      )
    ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_full_dictionary_norm ON full_dictionary(normalized_word)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_full_dictionary_filters ON full_dictionary(language, source, category)',
  );
}

/// v10: στήλη `equipment.remote_params` για JSON παραμέτρων ανά εργαλείο.
Future<void> migrateEquipmentRemoteParamsColumn(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(equipment)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('remote_params')) {
    await db.execute('ALTER TABLE equipment ADD COLUMN remote_params TEXT');
  }
}

/// Προσθέτει στήλες τμήμα/τοποθεσία στον πίνακα `equipment` αν λείπουν (idempotent).
Future<void> migrateEquipmentDepartmentLocationColumns(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(equipment)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('department_id')) {
    await db.execute('ALTER TABLE equipment ADD COLUMN department_id INTEGER');
  }
  if (!names.contains('location')) {
    await db.execute('ALTER TABLE equipment ADD COLUMN location TEXT');
  }
}

/// Δημιουργεί πίνακα `department_phones` αν λείπει (idempotent).
Future<void> migrateDepartmentPhonesTable(Database db) async {
  await db.execute('''
      CREATE TABLE IF NOT EXISTS department_phones (
        department_id INTEGER NOT NULL,
        phone_id INTEGER NOT NULL,
        PRIMARY KEY (department_id, phone_id)
      )
    ''');
}

const String _kDepartmentsNameKeyColumn = 'name_key';

/// Προσθέτει `departments.name_key` και το γεμίζει για υπάρχουσες εγγραφές.
Future<void> migrateDepartmentNameKey(Database db) async {
  const tableName = 'departments';
  final info = await db.rawQuery('PRAGMA table_info($tableName)');
  if (info.isEmpty) {
    throw Exception(
      'Μετάβαση σχήματος: δεν υπάρχει ο πίνακας `$tableName` (PRAGMA table_info '
      'επέστρεψε κενό). no such table: $tableName',
    );
  }
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains(_kDepartmentsNameKeyColumn)) {
    const stmt = 'ALTER TABLE departments ADD COLUMN name_key TEXT';
    try {
      await db.execute(stmt);
    } catch (e) {
      throw Exception(
        'Μετάβαση σχήματος απέτυχε: πίνακας `$tableName`, εντολή: `$stmt`. $e',
      );
    }
  }

  final rows = await db.query(
    'departments',
    columns: ['id', 'name', 'name_key'],
  );
  for (final r in rows) {
    final id = r['id'] as int?;
    if (id == null) continue;
    final existing = (r['name_key'] as String?)?.trim() ?? '';
    if (existing.isNotEmpty) continue;
    final name = (r['name'] as String?)?.trim() ?? '';
    final key = SearchTextNormalizer.normalizeForSearch(name);
    if (key.isEmpty) continue;
    await db.update(
      'departments',
      {_kDepartmentsNameKeyColumn: key},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  await db.execute(
    'CREATE UNIQUE INDEX IF NOT EXISTS idx_departments_name_key ON departments(name_key)',
  );
}

/// Προσθέτει `phones.department_id` για πολιτική shared-location.
Future<void> migratePhonesDepartmentColumn(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(phones)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('department_id')) {
    await db.execute('ALTER TABLE phones ADD COLUMN department_id INTEGER');
  }
}

/// v64: τα φίλτρα του Ιστορικού παύουν να ταξινομούν στο χέρι.
///
/// **Το πρόβλημα:** η οθόνη του Ιστορικού φιλτράρει κατά είδος ή ενέργεια και
/// **πάντα** ταξινομεί κατά χρόνο. Τα ευρετήρια που υπήρχαν έπιαναν μόνο τη
/// στήλη του φίλτρου, οπότε η βάση έβρισκε μεν γρήγορα τις γραμμές αλλά μετά
/// έφτιαχνε προσωρινό δέντρο για να τις βάλει σε σειρά — σε κάθε αλλαγή
/// φίλτρου, από την αρχή.
///
/// **Μετρημένο σε 200.000 γραμμές:** φίλτρο είδους 249 ms → 0,3 ms, φίλτρο
/// ενέργειας 108 ms → 0,4 ms.
///
/// **Το `ANALYZE` στο τέλος δεν είναι καλλωπισμός.** Χωρίς αυτό, το SQLite
/// βλέπει δύο ευρετήρια που ξεκινούν από `entity_type` και διαλέγει λάθος:
/// μετρημένο, το «ιστορικό αυτής της καρτέλας» έπεφτε από 4 ms σε 138 ms —
/// η αλλαγή θα επιτάχυνε ένα ερώτημα χαλώντας ένα άλλο. Με τα στατιστικά
/// μπροστά του διαλέγει σωστά και στις δύο περιπτώσεις.
///
/// Το παλιό `idx_audit_log_action` αφαιρείται: καλύπτεται πλήρως από το νέο,
/// που ξεκινά από την ίδια στήλη. Έτσι το καθαρό κόστος σε χώρο πέφτει στο
/// 2,5% αντί για 7%.
///
/// Idempotent: ξανατρέχει χωρίς παρενέργειες.
Future<void> migrateDatabaseToV64(Database db) async {
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_audit_log_entity_type_timestamp '
    'ON audit_log(entity_type, timestamp)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_audit_log_action_timestamp '
    'ON audit_log(action, timestamp)',
  );
  await db.execute('DROP INDEX IF EXISTS idx_audit_log_action');

  // Χωρίς αυτό η προσθήκη κάνει ζημιά — βλ. παραπάνω.
  await db.execute('ANALYZE');
}
