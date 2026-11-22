// Οι κρυμμένες στρώσεις: μία επιλογή για όλους τους ορόφους (προεπιλογή), ή
// χωριστή ανά όροφο, όπου κάθε όροφος ξεκινά από ό,τι ήταν ήδη κρυμμένο.
//
//   flutter test test/features/directory/building_map/plan/services/floor_plan_layers_preference_test.dart

import 'package:call_logger/features/directory/building_map/plan/services/floor_plan_layers_preference.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('για όλους τους ορόφους: ό,τι κρύβεται σε έναν κρύβεται παντού', () {
    final layers = const FloorPlanHiddenLayers().withHidden(1, {'kind:5'});

    expect(layers.hiddenFor(1), {'kind:5'});
    expect(layers.hiddenFor(2), {'kind:5'});
  });

  test('ανά όροφο: κάθε όροφος ξεκινά από ό,τι ήταν κρυμμένο, και ό,τι '
      'κρύβεται σε έναν δεν αγγίζει τους άλλους', () {
    final before = const FloorPlanHiddenLayers().withHidden(1, {'kind:5'});
    final perFloor = before.withPerFloor(true);
    expect(perFloor.hiddenFor(1), {'kind:5'});
    expect(perFloor.hiddenFor(2), {'kind:5'});

    final basement = perFloor.withHidden(1, {'kind:5', 'user'});
    expect(basement.hiddenFor(1), {'kind:5', 'user'});
    expect(basement.hiddenFor(2), {'kind:5'});

    // Πίσω σε όλους: ισχύει πάλι η κοινή επιλογή.
    expect(basement.withPerFloor(false).hiddenFor(1), {'kind:5'});
  });
}
