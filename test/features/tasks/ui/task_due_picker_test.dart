// Η προθεσμία που διαλέγεται με το χέρι δεν μπαίνει σε ώρα που πέρασε:
// η επιλογή ώρας ξανανοίγει με μήνυμα (αποφάσεις χρήστη 04/11 και 26/11/2026).
//
//   flutter test test/features/tasks/ui/task_due_picker_test.dart

import 'package:call_logger/features/tasks/ui/task_due_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isTaskDueInThePast', () {
    final now = DateTime(2026, 11, 26, 10, 19, 40);

    test('νωρίτερη ώρα σήμερα: παρελθόν', () {
      expect(isTaskDueInThePast(DateTime(2026, 11, 26, 8), now), isTrue);
      expect(isTaskDueInThePast(DateTime(2026, 11, 26, 10, 18), now), isTrue);
    });

    test('το τρέχον λεπτό και μετά: δεκτό', () {
      expect(isTaskDueInThePast(DateTime(2026, 11, 26, 10, 19), now), isFalse);
      expect(isTaskDueInThePast(DateTime(2026, 11, 26, 11), now), isFalse);
      expect(isTaskDueInThePast(DateTime(2026, 11, 27, 7), now), isFalse);
    });
  });

  testWidgets('ώρα που πέρασε: η επιλογή ώρας ξανανοίγει με μήνυμα', (
    tester,
  ) async {
    final today = DateTime(2026, 11, 26);
    DateTime? result;
    var finished = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await pickTaskDueDateTime(
                context,
                initialDate: today,
                firstDate: today,
                lastDate: DateTime(2026, 12, 31),
                initialTime: const TimeOfDay(hour: 8, minute: 0),
                clock: () => DateTime(2026, 11, 26, 10, 19),
              );
              finished = true;
            },
            child: const Text('Προθεσμία'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Προθεσμία'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK')); // ημερομηνία: σήμερα
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK')); // ώρα: 08:00, ήδη περασμένη
    await tester.pumpAndSettle();

    expect(finished, isFalse, reason: 'η 08:00 δεν πρέπει να γίνει δεκτή');
    expect(
      find.textContaining(
        taskDuePastTimeMessage(const TimeOfDay(hour: 8, minute: 0)),
      ),
      findsOneWidget,
    );

    // Η επιλογή ώρας ξανάνοιξε στην τρέχουσα ώρα· αυτή γίνεται δεκτή.
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(finished, isTrue);
    expect(result, DateTime(2026, 11, 26, 10, 19));
  });
}
