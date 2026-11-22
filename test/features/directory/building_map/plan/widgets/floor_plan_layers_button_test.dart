// Το μενού «Στρώσεις» δείχνει μόνο ό,τι υπάρχει στον όροφο, και τα «Όλα» /
// «Κανένα» αγγίζουν μόνο αυτά.
//
//   flutter test test/features/directory/building_map/plan/widgets/floor_plan_layers_button_test.dart

import 'package:call_logger/core/models/floor_plan_object_kind.dart';
import 'package:call_logger/features/directory/building_map/plan/floor_plan_layers.dart';
import 'package:call_logger/features/directory/building_map/plan/widgets/floor_plan_layers_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _cabinet = FloorPlanObjectKind(
  id: 1,
  name: 'Καμπίνα',
  symbol: FloorPlanSymbol.cabinet,
);
const _outlet = FloorPlanObjectKind(
  id: 2,
  name: 'Πρίζα',
  symbol: FloorPlanSymbol.outlet,
);

void main() {
  final changes = <Set<String>>[];
  setUp(changes.clear);

  Future<void> openMenu(
    WidgetTester tester, {
    required Set<String> present,
    Set<String> hidden = const {},
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: FloorPlanLayersButton(
              kinds: const [_cabinet, _outlet],
              present: present,
              hidden: hidden,
              onChanged: changes.add,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.layers_outlined));
    await tester.pumpAndSettle();
  }

  testWidgets('όροφος με πρίζες και υπαλλήλους: μόνο αυτά στο μενού, και το '
      '«Κανένα» κρύβει μόνο αυτά', (tester) async {
    final outlets = floorPlanKindLayer(_outlet.id);
    await openMenu(tester, present: {outlets, 'user'});

    expect(find.text('Πρίζα'), findsOneWidget);
    expect(find.text('Υπάλληλοι'), findsOneWidget);
    expect(find.text('Καμπίνα'), findsNothing);
    expect(find.text('Τηλέφωνα'), findsNothing);

    await tester.tap(find.text('Κανένα'));
    await tester.pump();
    expect(changes.single, {outlets, 'user'});
  });

  testWidgets('«Όλα» φανερώνει μόνο ό,τι υπάρχει στον όροφο· όσα είναι '
      'κρυμμένα για άλλον όροφο μένουν κρυμμένα', (tester) async {
    final outlets = floorPlanKindLayer(_outlet.id);
    final cabinets = floorPlanKindLayer(_cabinet.id);
    await openMenu(tester, present: {outlets}, hidden: {outlets, cabinets});

    await tester.tap(find.text('Όλα'));
    await tester.pump();
    expect(changes.single, {cabinets});
  });

  testWidgets('όροφος χωρίς κανένα αντικείμενο: το μενού λέει τι να κάνετε', (
    tester,
  ) async {
    await openMenu(tester, present: const {});

    expect(
      find.text('Προσθέστε αντικείμενα για να μπορείτε να τα φιλτράρετε'),
      findsOneWidget,
    );
    expect(find.text('Κανένα'), findsNothing);
    expect(find.text('Πρίζα'), findsNothing);
  });
}
