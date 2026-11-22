// Ο κανόνας «κανένα αντικείμενο μέσα σε τοίχο»: πότε κάθεται σε τοίχο,
// προς τα πού και πόσο σπρώχνεται, και πότε δεν χωρά πουθενά.
//
//   flutter test test/features/directory/building_map/plan/floor_plan_wall_clearance_test.dart

import 'dart:ui';

import 'package:call_logger/features/directory/building_map/plan/floor_plan_geometry.dart';
import 'package:call_logger/features/directory/building_map/plan/floor_plan_objects.dart';
import 'package:call_logger/features/directory/building_map/plan/floor_plan_wall_clearance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Οριζόντιος τοίχος πάχους 20: το σώμα του πιάνει y από -10 ως 10.
  final wall = floorPlanWallBodies(const [
    FloorPlanSegment(Offset.zero, Offset(500, 0), thickness: 20),
  ]);

  List<Offset> desk(Offset center, {double rotation = 0}) =>
      rotatedRectCorners(center, const Size(100, 60), rotation);

  bool near(Offset a, Offset b) => (a - b).distance < 0.01;

  test('έπιπλο που ακουμπά στην επιφάνεια του τοίχου μένει όπου είναι', () {
    final footprint = desk(const Offset(200, 40)); // y από 10 ως 70
    expect(floorPlanFootprintInWalls(footprint, wall), isFalse);
    expect(floorPlanWallClearance([footprint], wall), Offset.zero);
  });

  test('σπρώχνεται στην πλευρά όπου βρίσκεται το μεγαλύτερο μέρος του', () {
    // y από -15 ως 45: τα 45 εκ. είναι κάτω από τον τοίχο.
    final below = floorPlanWallClearance([desk(const Offset(200, 15))], wall);
    expect(near(below!, const Offset(0, 25)), isTrue, reason: '$below');

    // y από -45 ως 15: τα 45 εκ. είναι πάνω από τον τοίχο.
    final above = floorPlanWallClearance([desk(const Offset(200, -15))], wall);
    expect(near(above!, const Offset(0, -25)), isTrue, reason: '$above');
  });

  test('γυρισμένο έπιπλο πάνω στον τοίχο βγαίνει ολόκληρο έξω', () {
    final footprint = desk(const Offset(200, 20), rotation: 30);
    expect(floorPlanFootprintInWalls(footprint, wall), isTrue);
    final shift = floorPlanWallClearance([footprint], wall)!;
    final moved = [for (final p in footprint) p + shift];
    expect(floorPlanFootprintInWalls(moved, wall), isFalse);
  });

  test('έπιπλο σε γωνία βγαίνει και από τους δύο τοίχους', () {
    final corner = floorPlanWallBodies(const [
      FloorPlanSegment(Offset.zero, Offset(500, 0), thickness: 20),
      FloorPlanSegment(Offset.zero, Offset(0, 500), thickness: 20),
    ]);
    final footprint = desk(const Offset(40, 25)); // x από -10, y από -5
    final shift = floorPlanWallClearance([footprint], corner)!;
    final moved = [for (final p in footprint) p + shift];
    expect(floorPlanFootprintInWalls(moved, corner), isFalse);
  });

  test('ομάδα: ένα σπρώξιμο για όλους, ώστε να μη διαλυθεί', () {
    // Το γραφείο κάθεται στον τοίχο· ο υπολογιστής πάνω του όχι.
    final computer = rotatedRectCorners(
      const Offset(200, 40),
      const Size.square(kFloorPlanSymbolSizeCm),
      0,
    );
    final shift = floorPlanWallClearance([
      desk(const Offset(200, 15)),
      computer,
    ], wall)!;
    expect(near(shift, const Offset(0, 25)), isTrue, reason: '$shift');
  });

  test('έπιπλο φαρδύτερο από τον διάδρομο δεν χωρά πουθενά', () {
    // Δύο τοίχοι με 80 εκ. ελεύθερα ανάμεσα· το έπιπλο έχει βάθος 100.
    final corridor = floorPlanWallBodies(const [
      FloorPlanSegment(Offset.zero, Offset(500, 0), thickness: 20),
      FloorPlanSegment(Offset(0, 100), Offset(500, 100), thickness: 20),
    ]);
    final footprint = rotatedRectCorners(
      const Offset(200, 50),
      const Size(60, 100),
      0,
    );
    expect(floorPlanWallClearance([footprint], corridor), isNull);
  });
}
