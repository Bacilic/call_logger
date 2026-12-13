import 'dart:io';

import 'package:call_logger/core/database/database_schema_version.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../tool/convert_to_v1/legacy_v84_converter.dart';

/// Η μετατροπή της βάσης πριν από την 1.0 (84) στη v1, πάνω σε δείγμα που
/// χτίστηκε με το σχήμα της εφαρμογής 0.74.0 (`fixtures/legacy_v84.db`).
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;
  final now = DateTime(2026, 12, 12, 12);

  late Directory dir;
  late String source;
  late String target;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('convert_to_v1_');
    source = p.join(dir.path, 'Hospital.db');
    File(p.join('test', 'tool', 'fixtures', 'legacy_v84.db')).copySync(source);
    target = p.join(dir.path, 'Hospital.v1.db');
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<Database> open(String path) => factory.openDatabase(
    path,
    options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
  );

  test(
    'η βάση 84 γίνεται v1 με το σήμα της νέας γενιάς και ίδια δεδομένα',
    () async {
      final result = await convertLegacyDatabase(
        factory,
        sourcePath: source,
        targetPath: target,
        now: now,
      );
      expect(result.problems, isEmpty);
      expect(result.ok, isTrue);

      final db = await open(target);
      addTearDown(db.close);
      expect(
        (await db.rawQuery('PRAGMA user_version')).single.values.single,
        kDatabaseSchemaVersion,
      );
      expect(
        (await db.rawQuery('PRAGMA application_id')).single.values.single,
        kDatabaseApplicationId,
      );
      final calls = await db.query('calls', orderBy: 'id');
      expect(calls.map((r) => r['id']), [1, 2]);
      expect(calls.first['issue'], 'Δεν έχει δίκτυο');
      // Οι προεπιλεγμένοι διακομιστές της καινούριας βάσης δεν διπλασιάζονται.
      expect(await db.query('servers'), hasLength(2));
    },
  );

  test('οι εκκρεμότητες από κλήση παίρνουν την κατηγορία της κλήσης', () async {
    await convertLegacyDatabase(
      factory,
      sourcePath: source,
      targetPath: target,
      now: now,
    );
    final db = await open(target);
    addTearDown(db.close);
    final tasks = await db.query('tasks', orderBy: 'id');
    expect(tasks[0]['category_id'], 1);
    expect(tasks[0]['category_text'], 'Δίκτυο');
    expect(tasks[1]['category_id'], isNull);
    expect(tasks[1]['category_text'], 'Εκτυπώσεις');
    expect(tasks[2]['category_text'], isNull);
  });

  test('ένα σβησμένο id δεν ξαναδίνεται μετά τη μετατροπή', () async {
    await convertLegacyDatabase(
      factory,
      sourcePath: source,
      targetPath: target,
      now: now,
    );
    final db = await factory.openDatabase(
      target,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(db.close);
    final id = await db.insert('calls', {'date': '2026-12-12'});
    expect(id, 4);
  });

  test('οι καταργημένες στήλες δεν περνούν, και η απώλεια λέγεται', () async {
    final result = await convertLegacyDatabase(
      factory,
      sourcePath: source,
      targetPath: target,
      now: now,
    );
    expect(result.inspection.droppedValues['equipment.type'], 1);
    expect(result.inspection.droppedValues['knowledge_base.times_used'], 1);

    final db = await open(target);
    addTearDown(db.close);
    final equipment = await db.rawQuery('PRAGMA table_info(equipment)');
    expect(equipment.map((r) => r['name']), isNot(contains('type')));
    final kb = await db.rawQuery('PRAGMA table_info(knowledge_base)');
    expect(kb.map((r) => r['name']), isNot(contains('times_used')));
  });

  test('οι διορθώσεις που έκανε κάθε άνοιγμα γίνονται μία φορά εδώ', () async {
    await convertLegacyDatabase(
      factory,
      sourcePath: source,
      targetPath: target,
      now: now,
    );
    final db = await open(target);
    addTearDown(db.close);
    final pc = await db.query('equipment', where: 'id = 1');
    expect(pc.single['default_remote_tool'], isNull);
    final words = await db.query('full_dictionary');
    expect(words.map((r) => r['source']), everyElement('imported'));
    expect(words.map((r) => r['category']), everyElement('Γενική'));
    final keys = (await db.query('app_settings')).map((r) => r['key']);
    expect(keys, contains('update_folder_path'));
    expect(keys, isNot(contains('department_floor_id_backfill_v1_done')));
  });

  test('οι σημαίες παλιών μετατροπών και τα προσωπικά αντίτυπα ρυθμίσεων '
      'αντιγράφων δεν περνούν', () async {
    final db = await factory.openDatabase(
      source,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final operatorId = (await db.query('operators', limit: 1)).single['id'];
    for (final key in kRetiredAppSettingKeys) {
      await db.insert('app_settings', {'key': key, 'value': '1'});
    }
    await db.insert('operator_settings', {
      'operator_id': operatorId,
      'key': kRetiredPersonalBackupSettingsKey,
      'value': '{}',
    });
    await db.insert('operator_settings', {
      'operator_id': operatorId,
      'key': 'show_lamp_nav',
      'value': '1',
    });
    await db.close();

    final result = await convertLegacyDatabase(
      factory,
      sourcePath: source,
      targetPath: target,
      now: now,
    );
    expect(result.problems, isEmpty);
    expect(result.ok, isTrue);

    final v1 = await open(target);
    addTearDown(v1.close);
    final appKeys = (await v1.query('app_settings')).map((r) => r['key']);
    for (final key in kRetiredAppSettingKeys) {
      expect(appKeys, isNot(contains(key)));
    }
    final personal = (await v1.query('operator_settings')).map((r) => r['key']);
    expect(personal, isNot(contains(kRetiredPersonalBackupSettingsKey)));
    expect(personal, contains('show_lamp_nav'));
  });

  test(
    'η λίστα σταθμών δείχνει μόνο όσους άνοιξαν τη βάση τον τελευταίο μήνα',
    () async {
      final inspection = await inspectLegacyDatabase(factory, source, now: now);
      expect(inspection.stations.map((s) => s.station), ['PC-NIKOS']);
      expect(inspection.stations.single.appVersion, '0.74.0');
    },
  );

  test('η παλιά βάση μένει ανέγγιχτη', () async {
    final before = File(source).readAsBytesSync();
    await convertLegacyDatabase(
      factory,
      sourcePath: source,
      targetPath: target,
      now: now,
    );
    expect(File(source).readAsBytesSync(), before);
  });

  test('βάση 85: η κατηγορία των εκκρεμοτήτων περνά όπως είναι, χωρίς '
      'δεύτερο γέμισμα', () async {
    // Η βάση του σπιτιού: η κατηγορία υπάρχει ήδη. Η εκκρεμότητα 1 άλλαξε
    // κατηγορία από της κλήσης της, και ο χρήστης έσβησε της 2.
    final db = await factory.openDatabase(
      source,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await db.execute('ALTER TABLE tasks ADD COLUMN category_id INTEGER');
    await db.execute('ALTER TABLE tasks ADD COLUMN category_text TEXT');
    await db.update('tasks', {
      'category_id': null,
      'category_text': 'Medico',
    }, where: 'id = 1');
    await db.execute('PRAGMA user_version = 85');
    await db.close();

    final result = await convertLegacyDatabase(
      factory,
      sourcePath: source,
      targetPath: target,
      now: now,
    );
    expect(result.problems, isEmpty);
    expect(result.ok, isTrue);

    final v1 = await open(target);
    addTearDown(v1.close);
    final tasks = await v1.query('tasks', orderBy: 'id');
    expect(tasks[0]['category_text'], 'Medico');
    expect(tasks[0]['category_id'], isNull);
    expect(
      tasks[1]['category_text'],
      isNull,
      reason: 'Ό,τι έσβησε ο χρήστης δεν ξαναγεμίζει από την κλήση',
    );
  });

  test(
    'άλλη έκδοση από την 84 δεν μετατρέπεται και δεν γράφεται αρχείο',
    () async {
      final db = await factory.openDatabase(
        source,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await db.execute('PRAGMA user_version = 83');
      await db.close();

      final result = await convertLegacyDatabase(
        factory,
        sourcePath: source,
        targetPath: target,
        now: now,
      );
      expect(result.ok, isFalse);
      expect(result.inspection.problems.single, contains('έκδοση 83'));
      expect(File(target).existsSync(), isFalse);
    },
  );

  test('στήλη με δεδομένα που δεν ξέρει η v1 σταματά τη μετατροπή', () async {
    final db = await factory.openDatabase(
      source,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await db.execute('ALTER TABLE calls ADD COLUMN mystery TEXT');
    await db.update('calls', {'mystery': 'κάτι'});
    await db.close();

    final result = await convertLegacyDatabase(
      factory,
      sourcePath: source,
      targetPath: target,
      now: now,
    );
    expect(result.ok, isFalse);
    expect(result.inspection.problems.single, contains('calls.mystery'));
    expect(File(target).existsSync(), isFalse);
  });

  test('βάση που έχει ήδη μετατραπεί δεν ξαναμετατρέπεται', () async {
    await convertLegacyDatabase(
      factory,
      sourcePath: source,
      targetPath: target,
      now: now,
    );
    final again = await inspectLegacyDatabase(factory, target, now: now);
    expect(again.canConvert, isFalse);
    expect(again.problems.single, contains('ήδη της νέας αρίθμησης'));
  });
}
