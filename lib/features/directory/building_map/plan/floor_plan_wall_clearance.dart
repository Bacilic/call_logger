import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'floor_plan_geometry.dart';

/// Ο κανόνας «κανένα αντικείμενο μέσα σε τοίχο»: καθαρή γεωμετρία, σε
/// εκατοστά σχεδίου.
///
/// Ο τοίχος μετρά **ολόκληρος**, με το πάχος του και μαζί με τις πόρτες του:
/// ούτε μέσα στο άνοιγμα μιας πόρτας δεν μένει συσκευή (απόφαση 19/11/2026).
/// Το αντικείμενο που απλώς ακουμπά στην επιφάνεια του τοίχου είναι εντάξει.

/// Πόσο μπορεί να «μπει» ένα αντικείμενο σε τοίχο και να θεωρείται ότι
/// απλώς ακουμπά — για τα στρογγυλέματα των υπολογισμών.
const double kFloorPlanWallTouchCm = 0.5;

/// Πόσες φορές δοκιμάζει το σπρώξιμο πριν παραδεχτεί ότι δεν χωρά. Ένα
/// αντικείμενο σε γωνία θέλει δύο· όσο ζητά περισσότερα, είναι σφηνωμένο
/// ανάμεσα σε τοίχους που δεν το χωρούν.
const int _kMaxPushes = 12;

/// Το σώμα κάθε τοίχου: το ορθογώνιο που ζωγραφίζεται, με το πάχος του.
List<List<Offset>> floorPlanWallBodies(Iterable<FloorPlanSegment> walls) => [
  for (final w in walls)
    if (w.length > 0) wallOutlineCorners(w.a, w.b, w.thickness),
];

/// Κάθεται το [footprint] (οι γωνίες ενός αντικειμένου) μέσα σε κάποιο από
/// τα [bodies];
bool floorPlanFootprintInWalls(
  List<Offset> footprint,
  List<List<Offset>> bodies,
) {
  for (final body in bodies) {
    if (_escape(footprint, body) != null) return true;
  }
  return false;
}

/// Η μετατόπιση που βγάζει **όλα μαζί** τα [footprints] από τους τοίχους
/// [bodies]: μηδέν όταν κανένα δεν κάθεται σε τοίχο, `null` όταν δεν
/// χωρούν πουθενά εκεί γύρω (π.χ. έπιπλο φαρδύτερο από τον διάδρομο).
///
/// Κάθε σπρώξιμο είναι το μικρότερο που βγάζει το αντικείμενο από έναν
/// τοίχο — άρα προς την πλευρά όπου βρίσκεται το μεγαλύτερο μέρος του. Η
/// ομάδα μετακινείται κατά το ίδιο διάστημα, ώστε να μη διαλυθεί.
Offset? floorPlanWallClearance(
  List<List<Offset>> footprints,
  List<List<Offset>> bodies,
) {
  var shift = Offset.zero;
  for (var i = 0; i <= _kMaxPushes; i++) {
    Offset? deepest;
    for (final footprint in footprints) {
      final moved = [for (final p in footprint) p + shift];
      for (final body in bodies) {
        final escape = _escape(moved, body);
        if (escape != null &&
            (deepest == null || escape.distance > deepest.distance)) {
          deepest = escape;
        }
      }
    }
    if (deepest == null) return shift;
    shift += deepest;
  }
  return null;
}

/// Το μικρότερο σπρώξιμο που βγάζει το κυρτό πολύγωνο [shape] από το
/// κυρτό [body]· `null` όταν δεν μπαίνει μέσα του (ή μόνο ακουμπά).
///
/// Θεώρημα του διαχωριστικού άξονα: δύο κυρτά σχήματα δεν τέμνονται αν
/// υπάρχει άξονας (κάθετος σε μια πλευρά τους) όπου οι σκιές τους δεν
/// επικαλύπτονται. Αν τέμνονται, η μικρότερη επικάλυψη δίνει το σπρώξιμο.
Offset? _escape(List<Offset> shape, List<Offset> body) {
  var best = double.infinity;
  var bestAxis = Offset.zero;
  for (final polygon in [shape, body]) {
    for (var i = 0; i < polygon.length; i++) {
      final edge = polygon[(i + 1) % polygon.length] - polygon[i];
      if (edge.distance == 0) continue;
      final axis = Offset(-edge.dy, edge.dx) / edge.distance;
      final s = _project(shape, axis);
      final b = _project(body, axis);
      // Σπρώξιμο προς τα πάνω του άξονα (το σχήμα πάει πέρα από το σώμα)
      // ή προς τα κάτω (πάει πριν από αυτό) — το μικρότερο από τα δύο.
      final up = b.max - s.min;
      final down = s.max - b.min;
      final depth = math.min(up, down);
      if (depth <= kFloorPlanWallTouchCm) return null;
      if (depth < best) {
        best = depth;
        bestAxis = up < down ? axis : -axis;
      }
    }
  }
  return bestAxis * best;
}

({double min, double max}) _project(List<Offset> polygon, Offset axis) {
  var lo = double.infinity;
  var hi = double.negativeInfinity;
  for (final p in polygon) {
    final d = p.dx * axis.dx + p.dy * axis.dy;
    if (d < lo) lo = d;
    if (d > hi) hi = d;
  }
  return (min: lo, max: hi);
}
