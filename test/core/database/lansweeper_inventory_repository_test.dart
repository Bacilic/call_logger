// Οι αναφορές του Lansweeper στη βάση και οι εγγραφές της διασταύρωσης.
//
//   flutter test test/core/database/lansweeper_inventory_repository_test.dart

import 'dart:io';

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/lansweeper_inventory_repository.dart';
import 'package:call_logger/features/lansweeper_inventory/models/lansweeper_inventory_asset.dart';
import 'package:call_logger/features/lansweeper_inventory/models/lansweeper_inventory_finding.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

void main() {
  late Database db;
  late LansweeperInventoryRepository repo;

  setUpAll(() async {
    initSqfliteFfiForTests();
    final dir = await Directory.systemTemp.createTemp('lansweeper_inventory_');
    await DatabaseHelper.bindTestDatabaseFile('${dir.path}/inventory.db');
    db = await DatabaseHelper.instance.database;
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.closeConnection();
    DatabaseHelper.releaseTestDatabaseBinding();
  });

  setUp(() async {
    await seedIsolatedTestDatabase();
    for (final table in [
      'audit_log',
      'equipment',
      'lansweeper_inventory_reports',
      'lansweeper_inventory_assets',
      'building_map_objects',
      'building_map_object_kinds',
      'building_map_floors',
    ]) {
      await db.delete(table);
    }
    activateTestOperator('Διαχειριστής Δοκιμών');
    repo = LansweeperInventoryRepository(db);
  });

  tearDown(resetTestOperator);

  LansweeperInventoryReportHeader header(String hash, DateTime exported) =>
      LansweeperInventoryReportHeader(
        exportedAt: exported,
        importedAt: DateTime(2026, 12, 8, 15),
        importedBy: 'Διαχειριστής Δοκιμών',
        fileName: 'report.csv',
        contentHash: hash,
      );

  test('η αναφορά γράφεται με όλες τις συσκευές· το ίδιο αποτύπωμα δεύτερη '
      'φορά απορρίπτεται', () async {
    final first = await repo.insertReport(
      header('abc', DateTime(2026, 12, 8)),
      [
        const LansweeperInventoryAsset(
          assetId: 290,
          name: 'PC3438',
          ip: '1.1.1.1',
        ),
        const LansweeperInventoryAsset(assetId: 673, name: 'PC2828'),
      ],
    );
    expect(first, isNotNull);
    expect(first!.assetCount, 2);
    expect((await repo.assetsOf(first.id)).map((a) => a.name), [
      'PC3438',
      'PC2828',
    ]);

    final again = await repo.insertReport(
      header('abc', DateTime(2026, 12, 9)),
      [const LansweeperInventoryAsset(assetId: 1, name: 'X')],
    );
    expect(again, isNull);
    expect(await repo.listReports(), hasLength(1));
  });

  test(
    'οι αναφορές έρχονται η νεότερη πρώτη, κατά ημερομηνία εξαγωγής',
    () async {
      await repo.insertReport(header('new', DateTime(2026, 12, 8)), [
        const LansweeperInventoryAsset(assetId: 1),
      ]);
      await repo.insertReport(header('old', DateTime(2026, 9, 8)), [
        const LansweeperInventoryAsset(assetId: 1),
      ]);
      final reports = await repo.listReports();
      expect(reports.map((r) => r.exportedAt.month), [12, 9]);
    },
  );

  test('ο αριθμός του εξοπλισμού γράφεται και μπαίνει στο Ιστορικό', () async {
    final id = await db.insert('equipment', {'code_equipment': '3438'});
    final outcome = await repo.applyChanges([
      LansweeperFieldChange(
        kind: LansweeperSubjectKind.equipment,
        subjectId: id,
        field: LansweeperField.assetId,
        expected: null,
        value: 290,
      ),
    ]);
    expect(outcome, (applied: 1, skipped: 0));
    final row = (await db.query(
      'equipment',
      where: 'id = ?',
      whereArgs: [id],
    )).single;
    expect(row['lansweeper_asset_id'], 290);
    final audit = await db.query(
      'audit_log',
      where: 'entity_type = ? AND entity_id = ?',
      whereArgs: ['equipment', id],
    );
    expect(audit, hasLength(1));
    expect(audit.single['user_performing'], 'Διαχειριστής Δοκιμών');
  });

  test('πεδίο που άλλαξε στο μεταξύ δεν γράφεται', () async {
    final id = await db.insert('equipment', {
      'code_equipment': '3438',
      'lansweeper_asset_id': 111,
    });
    final outcome = await repo.applyChanges([
      LansweeperFieldChange(
        kind: LansweeperSubjectKind.equipment,
        subjectId: id,
        field: LansweeperField.assetId,
        expected: 25369,
        value: 290,
      ),
    ]);
    expect(outcome, (applied: 0, skipped: 1));
    final row = (await db.query(
      'equipment',
      where: 'id = ?',
      whereArgs: [id],
    )).single;
    expect(row['lansweeper_asset_id'], 111);
  });

  test('IP και μοντέλο γράφονται στη συσκευή του χάρτη', () async {
    final floorId = await db.insert('building_map_floors', {
      'label': '0 - Ισόγειο',
      'image_path': '',
    });
    final kindId = await db.insert('building_map_object_kinds', {
      'name': 'Μεταγωγέας',
      'name_key': 'μεταγωγεασ',
      'symbol': 'switch',
    });
    final objectId = await db.insert('building_map_objects', {
      'floor_id': floorId,
      'kind_id': kindId,
      'x': 0,
      'y': 0,
      'name': 'SWT3529',
      'lansweeper_name': 'Cisco-C9300L-24-3529-IP11.gnk.local',
      'ip': '10.10.32.99',
    });

    final rows = await repo.mapObjectRows();
    expect(rows.single.floorLabel, '0 - Ισόγειο');

    final outcome = await repo.applyChanges([
      LansweeperFieldChange(
        kind: LansweeperSubjectKind.mapObject,
        subjectId: objectId,
        field: LansweeperField.ip,
        expected: '10.10.32.99',
        value: '10.10.32.11',
      ),
      LansweeperFieldChange(
        kind: LansweeperSubjectKind.mapObject,
        subjectId: objectId,
        field: LansweeperField.model,
        expected: null,
        value: 'C9300L-24UXG-4X',
      ),
    ]);
    expect(outcome, (applied: 2, skipped: 0));
    final row = (await db.query(
      'building_map_objects',
      where: 'id = ?',
      whereArgs: [objectId],
    )).single;
    expect(row['ip'], '10.10.32.11');
    expect(row['model'], 'C9300L-24UXG-4X');
  });

  test('ο εξοπλισμός εξωτερικής μονάδας διαβάζεται ως «εκτός νοσοκομείου», '
      'ο εξοπλισμός τμήματος του νοσοκομείου όχι', () async {
    Future<int> department(String name, String kind) => db.insert(
      'departments',
      {'name': name, 'name_key': name.toLowerCase(), 'kind': kind},
    );
    final unit = await department('Κέντρο Υγείας Δοκιμής', 'external_unit');
    final ward = await department('Τμήμα Δοκιμής', 'hospital');
    await db.insert('equipment', {
      'code_equipment': '7001',
      'department_id': unit,
    });
    await db.insert('equipment', {
      'code_equipment': '7002',
      'department_id': ward,
    });
    final rows = {for (final r in await repo.equipmentRows()) r.code: r};
    expect(rows['7001']!.outsideHospital, isTrue);
    expect(rows['7002']!.outsideHospital, isFalse);
  });

  test('η διεύθυνση της αναφοράς έχει αρχική τιμή και αλλάζει', () async {
    await db.delete(
      'app_settings',
      where: 'key = ?',
      whereArgs: [LansweeperInventoryRepository.reportUrlSettingKey],
    );
    expect(
      await repo.reportUrl(),
      LansweeperInventoryRepository.defaultReportUrl,
    );
    await repo.saveReportUrl(' http://lansweeper.test/report ');
    expect(await repo.reportUrl(), 'http://lansweeper.test/report');
  });

  test('η απόφαση «κράτα τη δική μου» γράφεται, και σβήνεται όταν γραφτεί '
      'η τιμή του Lansweeper', () async {
    await db.delete('lansweeper_inventory_kept_values');
    final id = await db.insert('equipment', {
      'code_equipment': '3438',
      'lansweeper_asset_id': 25369,
    });
    await repo.keepValue(
      LansweeperKeptValue(
        kind: LansweeperSubjectKind.equipment,
        subjectId: id,
        field: LansweeperField.assetId,
        keptValue: '25369',
        lansweeperValue: 'λείπει|290',
      ),
      keptBy: 'Διαχειριστής Δοκιμών',
      keptAt: DateTime(2026, 12, 8),
    );
    final stored = (await repo.keptValues()).single;
    expect(stored.subjectId, id);
    expect(stored.lansweeperValue, 'λείπει|290');

    await repo.applyChanges([
      LansweeperFieldChange(
        kind: LansweeperSubjectKind.equipment,
        subjectId: id,
        field: LansweeperField.assetId,
        expected: 25369,
        value: 290,
      ),
    ]);
    expect(await repo.keptValues(), isEmpty);
  });
}
