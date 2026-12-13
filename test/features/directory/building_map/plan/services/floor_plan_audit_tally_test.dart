// Ιστορικό του Χάρτη: τι μετρά η σύνοψη μιας συνεδρίας σχεδίασης και τι
// παίρνει δική του γραμμή (απόφαση 10/12/2026, επιλογή «Γ»).
//
//   flutter test test/features/directory/building_map/plan/services/floor_plan_audit_tally_test.dart

import 'package:call_logger/core/models/floor_plan_element.dart';
import 'package:call_logger/core/models/floor_plan_object.dart';
import 'package:call_logger/core/models/floor_plan_placement.dart';
import 'package:call_logger/core/models/floor_plan_port.dart';
import 'package:call_logger/features/directory/building_map/plan/services/floor_plan_audit_tally.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final names = FloorPlanAuditNames(
    placement: (p) => 'Θέση ${p.entityId}',
    cable: (c) => 'Καλώδιο ${c.id}',
  );

  FloorPlanElement wall(int id) => FloorPlanElement(
    id: id,
    floorId: 1,
    kind: FloorPlanElementKind.wall,
    points: const [Offset.zero, Offset(100, 0)],
  );

  FloorPlanPlacement phone(int id, Offset at, {int floorId = 1}) =>
      FloorPlanPlacement(
        id: id,
        type: FloorPlanPlacementType.phone,
        entityId: 2534,
        floorId: floorId,
        center: at,
      );

  FloorPlanObject printer(int id, {String? name, String? ip}) =>
      FloorPlanObject(
        id: id,
        floorId: 1,
        kindId: 1,
        center: Offset.zero,
        name: name,
        ip: ip,
      );

  FloorPlanCable cable(int id) => FloorPlanCable(
    id: id,
    portA: id * 10,
    sideA: 'front',
    portB: id * 10 + 1,
    sideB: 'front',
  );

  test('νέοι τοίχοι μετρούν στη σύνοψη χωρίς δική τους γραμμή', () {
    final tally = FloorPlanAuditTally();
    final events = tally.apply(
      FloorPlanAuditChange(elementsAfter: [wall(1), wall(2)]),
      names,
    );
    expect(events, isEmpty);
    expect(tally.counts.added[FloorPlanAuditCategory.wall], 2);
  });

  test('ό,τι σχεδιάστηκε και αναιρέθηκε δεν μετρά πουθενά', () {
    final tally = FloorPlanAuditTally()
      ..apply(FloorPlanAuditChange(elementsAfter: [wall(1)]), names)
      ..apply(FloorPlanAuditChange(elementsBefore: [wall(1)]), names);
    expect(tally.counts.isEmpty, isTrue);
  });

  test('μετακίνηση που αναιρέθηκε δεν είναι μετακίνηση', () {
    final moved = FloorPlanElement(
      id: 1,
      floorId: 1,
      kind: FloorPlanElementKind.wall,
      points: const [Offset(0, 50), Offset(100, 50)],
    );
    final tally = FloorPlanAuditTally()
      ..apply(
        FloorPlanAuditChange(elementsBefore: [wall(1)], elementsAfter: [moved]),
        names,
      );
    expect(tally.counts.changed[FloorPlanAuditCategory.wall], 1);
    tally.apply(
      FloorPlanAuditChange(elementsBefore: [moved], elementsAfter: [wall(1)]),
      names,
    );
    expect(tally.counts.isEmpty, isTrue);
  });

  test('νέα τοποθέτηση από τον Κατάλογο μετρά μόνο στη σύνοψη', () {
    final tally = FloorPlanAuditTally();
    final events = tally.apply(
      FloorPlanAuditChange(placementsAfter: [phone(5, Offset.zero)]),
      names,
    );
    expect(events, isEmpty);
    expect(tally.counts.added[FloorPlanAuditCategory.placement], 1);
  });

  test('θέση που υπήρχε και μετακινείται παίρνει δική της γραμμή, όχι '
      'νούμερο', () {
    final tally = FloorPlanAuditTally();
    final events = tally.apply(
      FloorPlanAuditChange(
        placementsBefore: [phone(5, Offset.zero)],
        placementsAfter: [phone(5, const Offset(40, 0))],
      ),
      names,
    );
    expect(events.single.kind, FloorPlanAuditEventKind.placementMoved);
    expect(events.single.name, 'Θέση 2534');
    expect(tally.counts.isEmpty, isTrue);
  });

  test('θέση που ήρθε από άλλον όροφο το λέει', () {
    final events = FloorPlanAuditTally().apply(
      FloorPlanAuditChange(
        placementsBefore: [phone(5, Offset.zero, floorId: 2)],
        placementsAfter: [phone(5, Offset.zero)],
      ),
      names,
    );
    expect(events.single.details, contains('άλλον όροφο'));
  });

  test('η αναίρεση αφαίρεσης θέσης γράφει επαναφορά', () {
    final tally = FloorPlanAuditTally();
    final removed = tally.apply(
      FloorPlanAuditChange(placementsBefore: [phone(5, Offset.zero)]),
      names,
    );
    final back = tally.apply(
      FloorPlanAuditChange(placementsAfter: [phone(5, Offset.zero)]),
      names,
    );
    expect(removed.single.kind, FloorPlanAuditEventKind.placementRemoved);
    expect(back.single.kind, FloorPlanAuditEventKind.placementRestored);
    expect(tally.counts.isEmpty, isTrue);
  });

  test('καλώδιο που υπήρχε και αποσυνδέεται παίρνει δική του γραμμή· νέο '
      'καλώδιο μετρά στη σύνοψη', () {
    final tally = FloorPlanAuditTally();
    final gone = tally.apply(
      FloorPlanAuditChange(cablesBefore: [cable(7)]),
      names,
    );
    final added = tally.apply(
      FloorPlanAuditChange(cablesAfter: [cable(8)]),
      names,
    );
    expect(gone.single.kind, FloorPlanAuditEventKind.cableDisconnected);
    expect(gone.single.name, 'Καλώδιο 7');
    expect(added, isEmpty);
    expect(tally.counts.added[FloorPlanAuditCategory.cable], 1);
    expect(tally.counts.removed[FloorPlanAuditCategory.cable], isNull);
  });

  test('αντικείμενο με όνομα που σβήνεται: μία γραμμή που λέει και τα '
      'καλώδιά του, όχι μία ανά καλώδιο', () {
    final events = FloorPlanAuditTally().apply(
      FloorPlanAuditChange(
        objectsBefore: [printer(3, name: 'SW-2', ip: '10.0.0.2')],
        cablesBefore: [cable(1), cable(2)],
      ),
      names,
    );
    expect(events.single.kind, FloorPlanAuditEventKind.objectDeleted);
    expect(events.single.name, 'SW-2');
    expect(events.single.details, contains('10.0.0.2'));
    expect(events.single.details, contains('2 καλώδια'));
  });

  test('αντικείμενο χωρίς όνομα και IP μετρά μόνο στη σύνοψη', () {
    final tally = FloorPlanAuditTally();
    final events = tally.apply(
      FloorPlanAuditChange(objectsBefore: [printer(3)]),
      names,
    );
    expect(events, isEmpty);
    expect(tally.counts.removed[FloorPlanAuditCategory.object], 1);
  });

  test('η σύνοψη διαβάζεται ως πρόταση', () {
    final tally = FloorPlanAuditTally()
      ..apply(FloorPlanAuditChange(elementsAfter: [wall(1), wall(2)]), names)
      ..notePatternChanged();
    expect(
      tally.counts.describe(),
      'Προστέθηκαν: 2 τοίχοι. Άλλαξε η εικόνα κάτοψης.',
    );
  });
}
