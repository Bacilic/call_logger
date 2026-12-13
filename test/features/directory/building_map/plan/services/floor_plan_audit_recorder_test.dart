// Ιστορικό του Χάρτη: μία γραμμή-σύνοψη ανά συνεδρία σχεδίασης, που
// ξαναγράφεται όσο κρατά η συνεδρία, και νέα συνεδρία μετά από 30′ παύση.
//
//   flutter test test/features/directory/building_map/plan/services/floor_plan_audit_recorder_test.dart

import 'package:call_logger/core/database/floor_plan_audit_repository.dart';
import 'package:call_logger/core/models/floor_plan_element.dart';
import 'package:call_logger/core/models/floor_plan_placement.dart';
import 'package:call_logger/features/directory/building_map/plan/services/floor_plan_audit_recorder.dart';
import 'package:call_logger/features/directory/building_map/plan/services/floor_plan_audit_tally.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../../../test_setup.dart';

void main() {
  late Database db;
  late DateTime clock;
  final errors = <String>[];

  setUp(() async {
    initSqfliteFfiForTests();
    db = await openDatabase(inMemoryDatabasePath, singleInstance: false);
    await db.execute('''
      CREATE TABLE audit_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        action TEXT, timestamp TEXT, user_performing TEXT, details TEXT,
        entity_type TEXT, entity_id INTEGER, entity_name TEXT,
        search_text TEXT, old_values_json TEXT, new_values_json TEXT
      )''');
    clock = DateTime(2026, 12, 10, 14, 10);
    errors.clear();
  });

  tearDown(() async => db.close());

  FloorPlanAuditRecorder recorder() => FloorPlanAuditRecorder(
    repository: FloorPlanAuditRepository(db),
    floorId: 2,
    floorLabel: '2ος όροφος',
    onError: errors.add,
    now: () => clock,
  );

  final names = FloorPlanAuditNames(
    placement: (p) => 'Τηλέφωνο ${p.entityId}',
    cable: (c) => 'Καλώδιο ${c.id}',
  );

  FloorPlanElement wall(int id) => FloorPlanElement(
    id: id,
    floorId: 2,
    kind: FloorPlanElementKind.wall,
    points: const [Offset.zero, Offset(100, 0)],
  );

  Future<List<Map<String, Object?>>> rows() =>
      db.query('audit_log', orderBy: 'id');

  test('δύο κινήσεις στην ίδια συνεδρία ξαναγράφουν την ίδια σύνοψη', () async {
    final r = recorder()
      ..record(FloorPlanAuditChange(elementsAfter: [wall(1)]), names);
    clock = clock.add(const Duration(minutes: 25));
    r.record(FloorPlanAuditChange(elementsAfter: [wall(2)]), names);
    await r.idle;

    final all = await rows();
    expect(all, hasLength(1));
    expect(all.single['action'], FloorPlanAuditActions.session);
    expect(all.single['entity_type'], 'building_map');
    expect(all.single['entity_name'], '2ος όροφος');
    expect(all.single['details'], '14:10–14:35. Προστέθηκαν: 2 τοίχοι.');
    expect(errors, isEmpty);
  });

  test('μετά από πάνω από 30′ χωρίς αλλαγή ξεκινά νέα συνεδρία', () async {
    final r = recorder()
      ..record(FloorPlanAuditChange(elementsAfter: [wall(1)]), names);
    clock = clock.add(const Duration(minutes: 31));
    r.record(FloorPlanAuditChange(elementsAfter: [wall(2)]), names);
    await r.idle;

    final all = await rows();
    expect(all, hasLength(2));
    expect(all.last['details'], '14:41–14:41. Προστέθηκαν: 1 τοίχος.');
  });

  test('μετακίνηση θέσης που υπήρχε γράφει μόνο τη δική της γραμμή', () async {
    final before = FloorPlanPlacement(
      id: 9,
      type: FloorPlanPlacementType.phone,
      entityId: 2534,
      floorId: 2,
      center: Offset.zero,
    );
    final r = recorder()
      ..record(
        FloorPlanAuditChange(
          placementsBefore: [before],
          placementsAfter: [before.copyWith(center: const Offset(80, 0))],
        ),
        names,
      );
    await r.idle;

    final all = await rows();
    expect(all, hasLength(1));
    expect(all.single['action'], 'ΜΕΤΑΚΙΝΗΣΗ ΣΤΟΝ ΧΑΡΤΗ');
    expect(all.single['entity_name'], 'Τηλέφωνο 2534');
    expect(all.single['details'], startsWith('Όροφος: 2ος όροφος.'));
  });
}
