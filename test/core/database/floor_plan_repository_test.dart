// Ο νέος, σχεδιασμένος χάρτης: τι γράφεται στη βάση, και τι επιστρέφει με
// την αναίρεση. Και η αναβάθμιση v69 που φτιάχνει τους πίνακές του.
//
//   flutter test test/core/database/floor_plan_repository_test.dart

import 'dart:typed_data';

import 'package:call_logger/core/database/database_v1_schema.dart';
import 'package:call_logger/core/database/floor_plan_repository.dart';
import 'package:call_logger/core/models/floor_plan_element.dart';
import 'package:call_logger/core/models/floor_plan_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

void main() {
  late Database db;
  late FloorPlanRepository repo;

  setUp(() async {
    initSqfliteFfiForTests();
    db = await openDatabase(inMemoryDatabasePath, singleInstance: false);
    await applyDatabaseV1Schema(db);
    repo = FloorPlanRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  FloorPlanElement wall(int floorId, Offset a, Offset b) => FloorPlanElement(
    id: 0,
    floorId: floorId,
    kind: FloorPlanElementKind.wall,
    points: [a, b],
  );

  group('Στοιχεία σχεδίου', () {
    test('ο τοίχος γράφεται με τα σημεία του σε εκατοστά', () async {
      await repo.insertElement(
        wall(1, const Offset(10, 20), const Offset(430, 20)),
      );
      final stored = (await repo.listElements(1)).single;
      expect(stored.kind, FloorPlanElementKind.wall);
      expect(stored.points, [const Offset(10, 20), const Offset(430, 20)]);
    });

    test('κάθε όροφος βλέπει μόνο τα δικά του στοιχεία', () async {
      await repo.insertElement(wall(1, Offset.zero, const Offset(100, 0)));
      await repo.insertElement(wall(2, Offset.zero, const Offset(200, 0)));
      expect(await repo.listElements(1), hasLength(1));
      expect(await repo.listElements(2), hasLength(1));
    });

    test('η διαγραφή τοίχου παίρνει μαζί τα ανοίγματά του', () async {
      final wallId = await repo.insertElement(
        wall(1, Offset.zero, const Offset(500, 0)),
      );
      await repo.insertElement(
        FloorPlanElement(
          id: 0,
          floorId: 1,
          kind: FloorPlanElementKind.opening,
          points: const [Offset(100, 0), Offset(190, 0)],
          parentId: wallId,
        ),
      );

      final removed = await repo.deleteElements([wallId]);

      expect(removed, hasLength(2));
      expect(await repo.listElements(1), isEmpty);
    });

    test('ό,τι σβήστηκε επιστρέφει με τα ίδια id', () async {
      final wallId = await repo.insertElement(
        wall(1, Offset.zero, const Offset(500, 0)),
      );
      await repo.insertElement(
        FloorPlanElement(
          id: 0,
          floorId: 1,
          kind: FloorPlanElementKind.opening,
          points: const [Offset(100, 0), Offset(190, 0)],
          parentId: wallId,
        ),
      );
      final removed = await repo.deleteElements([wallId]);

      await repo.restoreElements(removed);

      final back = await repo.listElements(1);
      expect(back.map((e) => e.id), removed.map((e) => e.id));
      expect(
        back.firstWhere((e) => e.kind == FloorPlanElementKind.opening).parentId,
        wallId,
      );
    });

    test('σε ποιους ορόφους έχει χώρο ένα τμήμα', () async {
      FloorPlanElement room(int floorId, int departmentId) => FloorPlanElement(
        id: 0,
        floorId: floorId,
        kind: FloorPlanElementKind.room,
        points: const [Offset(0, 0), Offset(100, 0), Offset(100, 100)],
        departmentId: departmentId,
      );
      await repo.insertElement(room(1, 5));
      await repo.insertElement(room(1, 5));
      await repo.insertElement(room(3, 5));
      await repo.insertElement(room(2, 6));

      expect(await repo.floorsWithRoomOfDepartment(5), {1, 3});
      expect(await repo.floorsWithRoomOfDepartment(9), isEmpty);
    });

    test('είδος που δεν ξέρει αυτή η έκδοση αγνοείται, δεν ρίχνει', () async {
      await db.insert('building_map_plan_elements', {
        'floor_id': 1,
        'kind': 'object',
        'points_json': '[[0,0],[100,0],[100,100]]',
      });
      await repo.insertElement(wall(1, Offset.zero, const Offset(100, 0)));
      final listed = await repo.listElements(1);
      expect(listed.single.kind, FloorPlanElementKind.wall);
    });
  });

  group('Πατρόν', () {
    final image = Uint8List.fromList(List.generate(64, (i) => i));

    test('όροφος χωρίς εγγραφή: προεπιλογές, χωρίς πατρόν', () async {
      final state = await repo.readState(3);
      expect(state.hasPattern, isFalse);
      expect(state.patternCalibrated, isFalse);
      expect(state.isActive, isFalse);
    });

    test('φόρτωση, βαθμονόμηση και αφαίρεση κρατούν την κλίμακα', () async {
      await repo.setPattern(3, image, const FloorPlanState(floorId: 3));
      expect(await repo.readPatternImage(3), image);

      final loaded = await repo.readState(3);
      await repo.savePatternPlacement(
        loaded.copyWith(
          cmPerPixel: 2.5,
          patternCenter: const Offset(40, -60),
          patternRotationDegrees: 1.5,
          patternCalibrated: true,
        ),
      );
      await repo.clearPattern(3);

      final after = await repo.readState(3);
      expect(after.hasPattern, isFalse);
      expect(await repo.readPatternImage(3), isNull);
      expect(after.cmPerPixel, 2.5);
      expect(after.patternCalibrated, isTrue);
      expect(after.patternCenter, const Offset(40, -60));
    });

    // Η βάση περνά μέσα από όσα βρίσκονται πριν από τη στήλη που ζητήθηκε, και
    // κάθε αλλαγή ξαναδιαβάζει όλη τη γραμμή. Αν τα bytes της εικόνας ζουν σε
    // αυτή τη γραμμή, κάθε άνοιγμα ορόφου και κάθε αλλαγή στον χάρτη τα
    // κατεβάζει από το δίκτυο, όποιες στήλες κι αν ζητήσει ο κώδικας.
    test('η γραμμή κατάστασης δεν κρατά τα bytes της εικόνας', () async {
      await repo.setPattern(3, image, const FloorPlanState(floorId: 3));

      final row = (await db.query(
        'building_map_floor_state',
        where: 'floor_id = 3',
      )).single;

      expect(row.values.whereType<Uint8List>(), isEmpty);
      expect((await repo.readState(3)).hasPattern, isTrue);
    });

    test('νέα εικόνα αντικαθιστά την παλιά του ίδιου ορόφου', () async {
      final other = Uint8List.fromList(List.generate(64, (i) => 200 - i));
      await repo.setPattern(3, image, const FloorPlanState(floorId: 3));
      final before = (await repo.readState(3)).patternHash;

      await repo.setPattern(3, other, const FloorPlanState(floorId: 3));

      expect(await repo.readPatternImage(3), other);
      expect((await repo.readState(3)).patternHash, isNot(before));
      expect(await db.query('building_map_floor_patterns'), hasLength(1));
    });

    test('η αφαίρεση του πατρόν και η διαγραφή ορόφου σβήνουν την εικόνα, '
        'χωρίς να αγγίζουν άλλον όροφο', () async {
      await repo.setPattern(3, image, const FloorPlanState(floorId: 3));
      await repo.setPattern(4, image, const FloorPlanState(floorId: 4));
      await repo.setPattern(5, image, const FloorPlanState(floorId: 5));

      await repo.clearPattern(3);
      await repo.deleteFloorPlan(db, 4);

      final left = await db.query('building_map_floor_patterns');
      expect(left.map((r) => r['floor_id']), [5]);
    });
  });

  group('Ενεργοποίηση ορόφου', () {
    FloorPlanElement room(int floorId, int departmentId) => FloorPlanElement(
      id: 0,
      floorId: floorId,
      kind: FloorPlanElementKind.room,
      points: const [Offset(0, 0), Offset(100, 0), Offset(100, 100)],
      departmentId: departmentId,
    );

    test('ενεργός γίνεται μόνο ο όροφος που ενεργοποιήθηκε', () async {
      await repo.insertElement(wall(1, Offset.zero, const Offset(100, 0)));
      await repo.insertElement(wall(2, Offset.zero, const Offset(100, 0)));
      await repo.setActive(2);
      expect(await repo.activeFloorIds(), {2});
      expect((await repo.readState(2)).isActive, isTrue);
      expect((await repo.readState(1)).isActive, isFalse);
    });

    test('χώροι τμήματος: μετρούν μόνο οι ενεργοί όροφοι', () async {
      await repo.insertElement(room(1, 5));
      await repo.insertElement(room(2, 5));
      await repo.insertElement(room(2, 6));
      await repo.setActive(2);

      final found = await repo.activeFloorsWithRoomsOf({5, 6, 7});
      expect(found, {
        5: {2},
        6: {2},
      });
    });

    test('το αποτύπωμα αλλάζει με κάθε σχεδίαση — έτσι το βλέπουν οι άλλοι '
        'σταθμοί', () async {
      await repo.insertElement(wall(1, Offset.zero, const Offset(100, 0)));
      final before = await repo.floorStamps();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await repo.insertElement(wall(1, Offset.zero, const Offset(0, 100)));
      expect(await repo.floorStamps(), isNot(before));
    });
  });
}
