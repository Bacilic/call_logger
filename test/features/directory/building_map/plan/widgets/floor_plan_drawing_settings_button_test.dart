// Το γρανάζι «Ρυθμίσεις χάρτη»: οι βοήθειες ξεκινούν ανοιχτές, αποθηκεύονται
// όσες έκλεισε ο χρήστης, κάθε κουτάκι αλλάζει μόνο τη δική του βοήθεια, και
// το ανώτατο μήκος τοίχου/επίπλου αλλάζει από το ίδιο μενού.
//
//   flutter test test/features/directory/building_map/plan/widgets/floor_plan_drawing_settings_button_test.dart

import 'package:call_logger/features/directory/building_map/plan/floor_plan_geometry.dart';
import 'package:call_logger/features/directory/building_map/plan/services/floor_plan_drawing_preferences.dart';
import 'package:call_logger/features/directory/building_map/plan/widgets/floor_plan_drawing_settings_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('χωρίς αποθηκευμένη επιλογή όλες οι βοήθειες είναι ανοιχτές· '
      'αποθηκεύονται μόνο όσες έκλεισαν', () {
    final fresh = FloorPlanDrawingAids.fromOff(const {});
    expect((fresh.guides, fresh.angles), (true, true));
    expect(fresh.off, isEmpty);

    final noAngles = fresh.copyWith(angles: false);
    expect(noAngles.off, {'angles'});
    final restored = FloorPlanDrawingAids.fromOff(noAngles.off);
    expect((restored.guides, restored.angles), (true, false));
  });

  test('άγνωστη βοήθεια από νεότερη έκδοση αγνοείται', () {
    final aids = FloorPlanDrawingAids.fromOff(const {'κάτι-νέο'});
    expect((aids.guides, aids.angles), (true, true));
  });

  final changes = <FloorPlanDrawingAids>[];
  final maxLengths = <double>[];
  final doorWidths = <double>[];
  setUp(() {
    changes.clear();
    maxLengths.clear();
    doorWidths.clear();
  });

  Future<void> pumpGear(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: FloorPlanDrawingSettingsButton(
            aids: const FloorPlanDrawingAids(),
            onChanged: changes.add,
            maxLengthMeters: kFloorPlanDefaultMaxLengthMeters,
            onMaxLengthChanged: maxLengths.add,
            minDoorWidthCm: kFloorPlanDefaultMinDoorWidthCm,
            onMinDoorWidthChanged: doorWidths.add,
            layersPerFloor: false,
            onLayersPerFloorChanged: (_) {},
          ),
        ),
      ),
    ),
  );

  testWidgets('το κουτάκι «Γραμμές-οδηγοί» κλείνει μόνο τους οδηγούς', (
    tester,
  ) async {
    await pumpGear(tester);

    await tester.tap(find.byTooltip('Ρυθμίσεις χάρτη'));
    await tester.pumpAndSettle();
    expect(find.text('Μοίρες τομής'), findsOneWidget);

    await tester.tap(find.text('Γραμμές-οδηγοί'));
    await tester.pump();

    expect(changes, hasLength(1));
    expect((changes.single.guides, changes.single.angles), (false, true));
  });

  testWidgets('ανώτατο μήκος: λάθος τιμή δεν αποθηκεύεται, τα «200» ναι', (
    tester,
  ) async {
    await pumpGear(tester);
    await tester.tap(find.byTooltip('Ρυθμίσεις χάρτη'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Ανώτατο μήκος τοίχου/επίπλου:'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'πολύ');
    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();
    expect(maxLengths, isEmpty);
    expect(find.textContaining('Γράψτε μήκος σε μέτρα'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '200');
    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();
    expect(maxLengths, [200]);
  });

  testWidgets('ελάχιστο πλάτος πόρτας: αρνητικό, μικρό, τεράστιο ή λέξη δεν '
      'αποθηκεύονται, τα «80» ναι', (tester) async {
    await pumpGear(tester);
    await tester.tap(find.byTooltip('Ρυθμίσεις χάρτη'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ελάχιστο πλάτος πόρτας: 90 εκ.'));
    await tester.pumpAndSettle();

    for (final wrong in ['-90', '30', '500', 'φαρδιά']) {
      await tester.enterText(find.byType(TextField), wrong);
      await tester.tap(find.text('Αποθήκευση'));
      await tester.pumpAndSettle();
      expect(find.text('Ελάχιστο πλάτος πόρτας'), findsOneWidget);
    }
    expect(doorWidths, isEmpty);

    await tester.enterText(find.byType(TextField), '80');
    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();
    expect(doorWidths, [80]);
  });
}
