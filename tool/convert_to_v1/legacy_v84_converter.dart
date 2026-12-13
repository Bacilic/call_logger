// Η μοναδική γέφυρα από τις βάσεις πριν από την εφαρμογή 1.0 (έκδοση σχήματος
// 84, ή 85 της έκδοσης ανάπτυξης) προς τη νέα αρίθμηση (v1).
//
// Ζει έξω από το `lib/` επίτηδες: η εφαρμογή δεν κρατά κανένα παλιό βήμα
// αναβάθμισης. Το καλεί το `tool/convert_to_v1.dart`, μία φορά για τη βάση του
// νοσοκομείου και, αν χρειαστεί ποτέ, για ένα παλιό αντίγραφο ασφαλείας.
//
// Τρόπος: νέο αρχείο από το τελικό σχήμα και αντιγραφή των δεδομένων πίνακα
// προς πίνακα, με τα ίδια id. Το πρωτότυπο μόνο διαβάζεται. Αν αποτύχει
// οποιοσδήποτε έλεγχος, το νέο αρχείο σβήνεται.

import 'dart:io';

import 'package:call_logger/core/database/database_schema_version.dart';
import 'package:call_logger/core/database/database_v1_schema.dart';
import 'package:sqflite_common/sqlite_api.dart';

/// Οι εκδόσεις που δέχεται η μετατροπή.
///
/// - **84:** της εφαρμογής 0.74.0 — η βάση του νοσοκομείου.
/// - **85:** της έκδοσης ανάπτυξης πριν από την 1.0 — η βάση του σπιτιού. Η
///   μόνη διαφορά της από την 84 είναι η κατηγορία της εκκρεμότητας, που εκεί
///   υπάρχει ήδη και μεταφέρεται όπως είναι.
const Set<int> kLegacySourceSchemaVersions = {84, 85};

/// Η έκδοση στην οποία η κατηγορία της εκκρεμότητας υπάρχει ήδη.
const int _kTaskCategorySchemaVersion = 85;

/// Στήλες της 84 που δεν υπάρχουν στη v1. Οι τιμές τους δεν μεταφέρονται —
/// η εφαρμογή ούτε τις γράφει ούτε τις διαβάζει πια.
const Map<String, Set<String>> kColumnsDroppedInV1 = {
  // Ο τύπος εξοπλισμού καταργήθηκε 19/11/2026.
  'equipment': {'type'},
  // Ο μετρητής χρήσης της Βάσης Γνώσης καταργήθηκε 24/10/2026.
  'knowledge_base': {'times_used', 'last_used_at'},
};

/// Στήλες της v1 που η 84 δεν έχει. Γεμίζουν στη μετατροπή
/// ([_applyFinalTransforms]) ή μένουν κενές.
const Map<String, Set<String>> kColumnsAddedInV1 = {
  // Η κατηγορία της εκκρεμότητας — η τελευταία αλλαγή πριν από τη v1.
  'tasks': {'category_id', 'category_text'},
};

/// Ρυθμίσεις που δείχνουν ότι έτρεξαν μία φορά τα παλιά βήματα εκκίνησης. Η
/// μετατροπή τις ζητά (αλλιώς η βάση δεν έχει φτάσει στην τελική της μορφή) και
/// δεν τις μεταφέρει: η v1 δεν έχει πια τα βήματα που τις διάβαζαν.
const Set<String> kRequiredLegacyDoneFlags = {
  'department_floor_id_backfill_v1_done',
  'department_name_key_final_sigma_backfill_v1_done',
};

/// Σημαίες «έγινε» μετατροπών που η εφαρμογή έτρεχε μόνη της πριν από την
/// 1.0 και η v1 δεν έχει πια. Σβήνονται αν υπάρχουν· δεν απαιτούνται.
const Set<String> kRetiredAppSettingKeys = {
  // Παλιά πεδία των εργαλείων απομακρυσμένης σύνδεσης → παράμετροι.
  'remote_tools_v2_migrated',
  // Επιστροφή των ρυθμίσεων αντιγράφων από προσωπικές σε κοινές.
  'database_backup_settings_shared_migration_v1',
};

/// Προσωπικά αντίτυπα των ρυθμίσεων αντιγράφων ασφαλείας. Από τότε που οι
/// ρυθμίσεις έγιναν κοινές, η εφαρμογή δεν τα διαβάζει.
const String kRetiredPersonalBackupSettingsKey = 'database_backup_settings_v1';

/// Ό,τι σβήνει η μετατροπή, ανά πίνακα: τιμές της στήλης `key`. Ο έλεγχος
/// πληθών ([_verify]) τις αφαιρεί από το «πριν».
final Map<String, Set<String>> _kRetiredKeysByTable = {
  'app_settings': {...kRequiredLegacyDoneFlags, ...kRetiredAppSettingKeys},
  'operator_settings': {kRetiredPersonalBackupSettingsKey},
};

/// Παράθυρο για τη λίστα των σταθμών που άνοιξαν τη βάση.
const Duration kRecentStationsWindow = Duration(days: 30);

/// Ένας σταθμός που είδε τη βάση πρόσφατα — για τη λίστα ελέγχου πριν από τη
/// μετατροπή: κάθε όνομα εδώ πρέπει να έχει ήδη την εφαρμογή 1.0.
class LegacyStationSeen {
  const LegacyStationSeen({
    required this.station,
    required this.lastSeenAt,
    required this.appVersion,
  });

  final String station;
  final DateTime lastSeenAt;
  final String appVersion;
}

/// Τι βρέθηκε στην παλιά βάση πριν από οποιαδήποτε εγγραφή.
class LegacySourceInspection {
  const LegacySourceInspection({
    required this.userVersion,
    required this.applicationId,
    required this.problems,
    required this.droppedValues,
    required this.stations,
  });

  final int userVersion;
  final int applicationId;

  /// Λόγοι για τους οποίους η μετατροπή **δεν** επιτρέπεται. Κενή = εντάξει.
  final List<String> problems;

  /// Πόσες μη κενές τιμές έχει κάθε στήλη που δεν περνά στη v1
  /// («πίνακας.στήλη» → πλήθος). Αναμενόμενη απώλεια, λέγεται όμως ρητά.
  final Map<String, int> droppedValues;

  final List<LegacyStationSeen> stations;

  bool get canConvert => problems.isEmpty;
}

/// Το αποτέλεσμα της μετατροπής.
class LegacyConversionResult {
  const LegacyConversionResult({
    required this.inspection,
    required this.problems,
    required this.rowCounts,
  });

  final LegacySourceInspection inspection;

  /// Αποτυχίες ελέγχων μετά την αντιγραφή. Κενή = το νέο αρχείο είναι έτοιμο.
  final List<String> problems;

  /// Γραμμές ανά πίνακα στο νέο αρχείο.
  final Map<String, int> rowCounts;

  bool get ok => inspection.canConvert && problems.isEmpty;
}

/// Ελέγχει την παλιά βάση χωρίς να γράψει τίποτα.
Future<LegacySourceInspection> inspectLegacyDatabase(
  DatabaseFactory factory,
  String sourcePath, {
  DateTime? now,
}) async {
  final source = await factory.openDatabase(
    sourcePath,
    options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
  );
  try {
    final expected = await _freshV1Columns(factory);
    return await _inspect(source, expected, now ?? DateTime.now());
  } finally {
    await source.close();
  }
}

/// Μετατρέπει το [sourcePath] (έκδοση 84) σε νέο αρχείο v1 στο [targetPath].
///
/// Το [targetPath] δεν πρέπει να υπάρχει. Σε κάθε αποτυχία το νέο αρχείο
/// σβήνεται· το [sourcePath] μόνο διαβάζεται, σε κάθε περίπτωση.
Future<LegacyConversionResult> convertLegacyDatabase(
  DatabaseFactory factory, {
  required String sourcePath,
  required String targetPath,
  DateTime? now,
}) async {
  final inspection = await inspectLegacyDatabase(factory, sourcePath, now: now);
  if (!inspection.canConvert) {
    return LegacyConversionResult(
      inspection: inspection,
      problems: const [],
      rowCounts: const {},
    );
  }
  if (File(targetPath).existsSync()) {
    return LegacyConversionResult(
      inspection: inspection,
      problems: ['Το αρχείο προορισμού υπάρχει ήδη: $targetPath'],
      rowCounts: const {},
    );
  }

  final problems = <String>[];
  final counts = <String, int>{};
  final target = await factory.openDatabase(
    targetPath,
    options: OpenDatabaseOptions(
      version: kDatabaseSchemaVersion,
      onCreate: (db, _) => applyDatabaseV1Schema(db),
      singleInstance: false,
    ),
  );
  try {
    await _copyAll(target, sourcePath);
    await _applyFinalTransforms(
      target,
      fillTaskCategories: inspection.userVersion < _kTaskCategorySchemaVersion,
    );
    problems.addAll(await _verify(factory, target, sourcePath, counts));
  } catch (e) {
    problems.add('Η αντιγραφή σταμάτησε: $e');
  } finally {
    await target.close();
  }

  if (problems.isNotEmpty) {
    _deleteDatabaseFiles(targetPath);
  }
  return LegacyConversionResult(
    inspection: inspection,
    problems: problems,
    rowCounts: counts,
  );
}

// ---------------------------------------------------------------------------

Future<LegacySourceInspection> _inspect(
  Database source,
  Map<String, List<String>> expected,
  DateTime now,
) async {
  final problems = <String>[];
  final userVersion = await _pragmaInt(source, 'user_version');
  final applicationId = await _pragmaInt(source, 'application_id');

  if (applicationId == kDatabaseApplicationId) {
    problems.add(
      'Η βάση είναι ήδη της νέας αρίθμησης (έκδοση $userVersion) — δεν '
      'χρειάζεται μετατροπή.',
    );
  } else if (applicationId != 0) {
    problems.add(
      'Το αρχείο δεν είναι βάση της Καταγραφής Κλήσεων (σήμα $applicationId).',
    );
  }
  if (problems.isNotEmpty) {
    // Δεν είναι παλιά βάση της εφαρμογής: ό,τι άλλο θα έβρισκε ο έλεγχος θα
    // ήταν θόρυβος γύρω από τη μία πραγματική αιτία.
    return LegacySourceInspection(
      userVersion: userVersion,
      applicationId: applicationId,
      problems: problems,
      droppedValues: const {},
      stations: const [],
    );
  }
  if (!kLegacySourceSchemaVersions.contains(userVersion)) {
    problems.add(
      'Η βάση είναι στην έκδοση $userVersion. Η μετατροπή δέχεται μόνο την '
      'έκδοση 84 (εφαρμογή 0.74.0) ή την 85: άνοιξέ την πρώτα με την 0.74.0, '
      'ώστε να φτάσει στην 84.',
    );
  }

  final actual = await _tableColumns(source);
  final droppedValues = <String, int>{};
  for (final table in expected.keys) {
    final have = actual[table];
    if (have == null) {
      problems.add('Λείπει ο πίνακας «$table».');
      continue;
    }
    for (final column in expected[table]!) {
      final added = kColumnsAddedInV1[table]?.contains(column) ?? false;
      if (!have.contains(column) && !added) {
        problems.add('Λείπει η στήλη «$table.$column».');
      }
    }
    for (final column in have) {
      if (expected[table]!.contains(column)) continue;
      final dropped = kColumnsDroppedInV1[table]?.contains(column) ?? false;
      final values = _firstInt(
        await source.rawQuery(
          'SELECT COUNT(*) FROM "$table" '
          'WHERE "$column" IS NOT NULL AND TRIM("$column") <> \'\'',
        ),
      );
      if (dropped) {
        droppedValues['$table.$column'] = values;
      } else if (values > 0) {
        // Στήλη που δεν ξέρει η v1 και έχει δεδομένα: απώλεια που κανείς δεν
        // αποφάσισε. Η μετατροπή σταματά αντί να τη σβήσει σιωπηλά.
        problems.add(
          'Η στήλη «$table.$column» έχει $values τιμές και δεν υπάρχει στη v1.',
        );
      }
    }
  }
  for (final table in actual.keys) {
    if (expected.containsKey(table)) continue;
    final rows = _firstInt(
      await source.rawQuery('SELECT COUNT(*) FROM "$table"'),
    );
    if (rows > 0) {
      problems.add(
        'Ο πίνακας «$table» έχει $rows γραμμές και δεν υπάρχει στη v1.',
      );
    }
  }

  if (actual.containsKey('app_settings')) {
    for (final flag in kRequiredLegacyDoneFlags) {
      final rows = await source.rawQuery(
        'SELECT value FROM app_settings WHERE key = ?',
        [flag],
      );
      final value = rows.isEmpty ? null : rows.first['value']?.toString();
      if (value?.trim() != '1') {
        problems.add(
          'Δεν έχει τρέξει το βήμα εκκίνησης «$flag»: άνοιξε τη βάση μία φορά '
          'με την 0.74.0 και ξανατρέξε τη μετατροπή.',
        );
      }
    }
  }

  return LegacySourceInspection(
    userVersion: userVersion,
    applicationId: applicationId,
    problems: problems,
    droppedValues: droppedValues,
    stations: actual.containsKey('operator_presence')
        ? await _recentStations(source, now)
        : const [],
  );
}

Future<List<LegacyStationSeen>> _recentStations(
  Database source,
  DateTime now,
) async {
  final rows = await source.rawQuery(
    'SELECT station, MAX(last_seen_at) AS seen, app_version '
    'FROM operator_presence GROUP BY station ORDER BY station',
  );
  final cutoff = now.subtract(kRecentStationsWindow);
  final out = <LegacyStationSeen>[];
  for (final row in rows) {
    final seen = DateTime.tryParse(row['seen']?.toString() ?? '');
    if (seen == null || seen.isBefore(cutoff)) continue;
    out.add(
      LegacyStationSeen(
        station: row['station']?.toString() ?? '',
        lastSeenAt: seen,
        appVersion: row['app_version']?.toString() ?? '',
      ),
    );
  }
  return out;
}

/// Αντιγράφει κάθε πίνακα της v1 από την παλιά βάση, με τα ίδια id.
Future<void> _copyAll(Database target, String sourcePath) async {
  // Οι κανόνες σχέσεων ελέγχονται στο τέλος, μία φορά για όλα· κατά την
  // αντιγραφή η σειρά των πινάκων δεν έχει σημασία.
  await target.execute('PRAGMA foreign_keys = OFF');
  await target.execute(
    "ATTACH DATABASE '${sourcePath.replaceAll("'", "''")}' AS legacy",
  );
  try {
    final columns = await _tableColumns(target);
    await target.transaction((txn) async {
      for (final table in columns.keys) {
        // Το καινούριο σχήμα γεμίζει προεπιλογές (εργαλεία σύνδεσης,
        // διακομιστές)· η βάση του νοσοκομείου έχει τις δικές της.
        await txn.execute('DELETE FROM main."$table"');
        final legacyInfo = await txn.rawQuery(
          'PRAGMA legacy.table_info("$table")',
        );
        final legacyColumns = {for (final c in legacyInfo) c['name']};
        final list = columns[table]!
            .where(legacyColumns.contains)
            .map((c) => '"$c"')
            .join(', ');
        await txn.execute(
          'INSERT INTO main."$table" ($list) '
          'SELECT $list FROM legacy."$table"',
        );
      }
      // Οι μετρητές των id: όπως ήταν, ώστε ένα σβησμένο id να μην ξαναδοθεί.
      await txn.execute('DELETE FROM main.sqlite_sequence');
      await txn.execute(
        'INSERT INTO main.sqlite_sequence (name, seq) '
        'SELECT name, seq FROM legacy.sqlite_sequence '
        'WHERE name IN (SELECT name FROM main.sqlite_master '
        "WHERE type = 'table')",
      );
    });
  } finally {
    await target.execute('DETACH DATABASE legacy');
  }
}

/// Ό,τι έκαναν τα βήματα και οι διορθώσεις ανοίγματος που η v1 δεν έχει πια.
///
/// [fillTaskCategories]: μόνο για την 84. Στην 85 η κατηγορία της εκκρεμότητας
/// έχει ήδη γεμίσει και μπορεί από τότε να άλλαξε ή να σβήστηκε επίτηδες· ένα
/// δεύτερο γέμισμα θα έφερνε πίσω ό,τι έσβησε ο χρήστης.
Future<void> _applyFinalTransforms(
  Database target, {
  required bool fillTaskCategories,
}) async {
  await target.transaction((txn) async {
    // Η κατηγορία της εκκρεμότητας (η τελευταία αναβάθμιση πριν από τη v1):
    // όσες γεννήθηκαν από κλήση παίρνουν την κατηγορία της κλήσης.
    if (fillTaskCategories) {
      await txn.execute('''
        UPDATE tasks SET
          category_id = (SELECT c.category_id FROM calls c WHERE c.id = tasks.call_id),
          category_text = (
            SELECT COALESCE(NULLIF(TRIM(cat.name), ''), NULLIF(TRIM(c.category_text), ''))
            FROM calls c
            LEFT JOIN categories cat ON cat.id = c.category_id
            WHERE c.id = tasks.call_id
          )
        WHERE call_id IS NOT NULL
          AND category_id IS NULL
          AND COALESCE(TRIM(category_text), '') = ''
      ''');
    }
    // Το «κύριο εργαλείο» υπολογίζεται· η παλιά αποθηκευμένη τιμή είναι νεκρή.
    await txn.execute(
      'UPDATE equipment SET default_remote_tool = NULL '
      'WHERE default_remote_tool IS NOT NULL',
    );
    // Παλιές ετικέτες του λεξικού.
    await txn.execute(
      "UPDATE full_dictionary SET source = 'imported' WHERE source = 'system'",
    );
    await txn.execute(
      "UPDATE full_dictionary SET category = 'Γενική' "
      "WHERE category IN ('general', 'user')",
    );
    for (final MapEntry(key: table, value: keys)
        in _kRetiredKeysByTable.entries) {
      await txn.delete(
        table,
        where: 'key IN (${List.filled(keys.length, '?').join(', ')})',
        whereArgs: keys.toList(),
      );
    }
  });
}

Future<List<String>> _verify(
  DatabaseFactory factory,
  Database target,
  String sourcePath,
  Map<String, int> counts,
) async {
  final problems = <String>[];

  final source = await factory.openDatabase(
    sourcePath,
    options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
  );
  try {
    final columns = await _tableColumns(target);
    for (final table in columns.keys) {
      final after = _firstInt(
        await target.rawQuery('SELECT COUNT(*) FROM "$table"'),
      );
      counts[table] = after;
      var before = _firstInt(
        await source.rawQuery('SELECT COUNT(*) FROM "$table"'),
      );
      final retired = _kRetiredKeysByTable[table];
      if (retired != null) {
        before -= _firstInt(
          await source.rawQuery(
            'SELECT COUNT(*) FROM "$table" WHERE key IN '
            '(${List.filled(retired.length, '?').join(', ')})',
            retired.toList(),
          ),
        );
      }
      if (before != after) {
        problems.add('Πίνακας «$table»: $before γραμμές πριν, $after μετά.');
      }
    }
  } finally {
    await source.close();
  }

  final integrity = await target.rawQuery('PRAGMA integrity_check');
  final verdict = integrity.isEmpty
      ? ''
      : integrity.first.values.first?.toString();
  if (verdict != 'ok') {
    problems.add('Έλεγχος ακεραιότητας: $verdict');
  }

  final broken = await target.rawQuery('PRAGMA foreign_key_check');
  if (broken.isNotEmpty) {
    final byTable = <String, int>{};
    for (final row in broken) {
      final table = row['table']?.toString() ?? '?';
      byTable[table] = (byTable[table] ?? 0) + 1;
    }
    problems.add(
      'Σπασμένες σχέσεις: '
      '${byTable.entries.map((e) => '${e.key} (${e.value})').join(', ')}',
    );
  }

  if (await _pragmaInt(target, 'user_version') != kDatabaseSchemaVersion) {
    problems.add(
      'Η έκδοση του νέου αρχείου δεν είναι $kDatabaseSchemaVersion.',
    );
  }
  if (await _pragmaInt(target, 'application_id') != kDatabaseApplicationId) {
    problems.add('Το νέο αρχείο δεν έχει το σήμα της νέας γενιάς.');
  }
  if (await _schemaSignature(target) != await _freshSchemaSignature(factory)) {
    problems.add('Το σχήμα του νέου αρχείου διαφέρει από μια καινούρια βάση.');
  }
  return problems;
}

Future<Map<String, List<String>>> _freshV1Columns(DatabaseFactory f) async {
  final fresh = await _openFreshV1(f);
  try {
    return await _tableColumns(fresh);
  } finally {
    await fresh.close();
  }
}

Future<String> _freshSchemaSignature(DatabaseFactory f) async {
  final fresh = await _openFreshV1(f);
  try {
    return await _schemaSignature(fresh);
  } finally {
    await fresh.close();
  }
}

Future<Database> _openFreshV1(DatabaseFactory f) => f.openDatabase(
  inMemoryDatabasePath,
  options: OpenDatabaseOptions(
    version: kDatabaseSchemaVersion,
    onCreate: (db, _) => applyDatabaseV1Schema(db),
    singleInstance: false,
  ),
);

Future<String> _schemaSignature(Database db) async {
  final rows = await db.rawQuery(
    "SELECT type, name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' "
    'ORDER BY type, name',
  );
  return rows.map((r) => '${r['type']}|${r['name']}|${r['sql']}').join('\n');
}

Future<Map<String, List<String>>> _tableColumns(DatabaseExecutor db) async {
  final tables = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    "AND name NOT LIKE 'sqlite_%' ORDER BY name",
  );
  final out = <String, List<String>>{};
  for (final row in tables) {
    final name = row['name']! as String;
    final info = await db.rawQuery('PRAGMA table_info("$name")');
    out[name] = [for (final c in info) c['name']! as String];
  }
  return out;
}

Future<int> _pragmaInt(DatabaseExecutor db, String pragma) async =>
    _firstInt(await db.rawQuery('PRAGMA $pragma'));

int _firstInt(List<Map<String, Object?>> rows) {
  if (rows.isEmpty) return 0;
  final value = rows.first.values.first;
  return value is int ? value : int.tryParse('$value') ?? 0;
}

void _deleteDatabaseFiles(String path) {
  for (final suffix in const ['', '-journal', '-wal', '-shm']) {
    final file = File('$path$suffix');
    try {
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }
}
