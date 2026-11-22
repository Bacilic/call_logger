import 'package:call_logger/core/widgets/lexicon_spell_text_form_field.dart';
import 'package:call_logger/features/directory/building_map/plan/widgets/floor_plan_room_identity_dialog.dart';
import 'package:call_logger/features/directory/models/department_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../../helpers/spell_check_test_overrides.dart';

void main() {
  Future<void> openDialog(WidgetTester tester, {String? currentName}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: spellCheckTestOverrides(),
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showFloorPlanRoomIdentityDialog(
                context,
                title: 'Χώρος',
                currentName: currentName,
                departments: [
                  DepartmentModel(id: 1, name: 'Γραμματεία ΤΕΠ'),
                  DepartmentModel(id: 2, name: 'Γραμματεία Παθολογικής'),
                ],
              ),
              child: const Text('άνοιγμα'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('άνοιγμα'));
    await tester.pumpAndSettle();
  }

  testWidgets('το ελεύθερο όνομα χώρου έχει τον ορθογράφο του Λεξικού', (
    tester,
  ) async {
    await openDialog(tester, currentName: 'Διάδρομος');

    expect(
      find.widgetWithText(LexiconSpellTextFormField, 'Όνομα χώρου'),
      findsOneWidget,
    );
  });

  testWidgets('η αναζήτηση τμήματος ψάχνει κάθε λέξη χωριστά, σε όποια σειρά', (
    tester,
  ) async {
    await openDialog(tester);

    await tester.enterText(find.byType(TextField), 'τεπ γραμ');
    await tester.pump();

    expect(find.text('Γραμματεία ΤΕΠ'), findsOneWidget);
    expect(find.text('Γραμματεία Παθολογικής'), findsNothing);
  });
}
