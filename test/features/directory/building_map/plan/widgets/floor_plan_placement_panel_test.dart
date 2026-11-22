import 'package:call_logger/core/models/floor_plan_placement.dart';
import 'package:call_logger/features/directory/building_map/plan/widgets/floor_plan_placement_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('η αναζήτηση ψάχνει κάθε λέξη χωριστά, σε όποια σειρά', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 340,
            child: FloorPlanPlacementPanel(
              entries: const [
                FloorPlanCatalogEntry(
                  type: FloorPlanPlacementType.user,
                  entityId: 1,
                  label: 'Δρόσος Βασίλης',
                  departmentIds: {7},
                ),
                FloorPlanCatalogEntry(
                  type: FloorPlanPlacementType.user,
                  entityId: 2,
                  label: 'Παπαδάκη Μαρία',
                  departmentIds: {7},
                ),
              ],
              placements: const [],
              floorDepartmentIds: const {7},
              departmentName: (_) => null,
              floorLabel: (_) => '',
              armed: null,
              onArm: (_) {},
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'βασιλης δρο');
    await tester.pump();

    expect(find.textContaining('Δρόσος Βασίλης'), findsOneWidget);
    expect(find.textContaining('Παπαδάκη Μαρία'), findsNothing);
  });
}
