// Οι προσωπικές ρυθμίσεις του διαλόγου εκκρεμοτήτων: τι μετράει ως αλλαγή.
//
//   flutter test test/features/tasks/task_personal_settings_test.dart

import 'package:call_logger/features/tasks/models/task_color_palette.dart';
import 'package:call_logger/features/tasks/models/task_due_state.dart';
import 'package:call_logger/features/tasks/models/task_personal_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const initial = TaskPersonalSettings(
    notifyHandovers: true,
    showBadge: true,
    printPreview: true,
    palette: TaskColorPalette.trafficLight,
    dueSoon: TaskDueSoonThreshold.today,
  );

  test('χωρίς αλλαγή, τίποτα προς αποθήκευση', () {
    expect(initial.copyWith().changesFrom(initial), isEmpty);
  });

  test('κάθε διακόπτης που τροποποίησε αναφέρεται με το όνομά του', () {
    final changes = initial
        .copyWith(showBadge: false, printPreview: false)
        .changesFrom(initial);

    expect(changes, [
      'Εμφάνιση μετρητή στο μενού Εκκρεμοτήτων: Ναι -> Όχι',
      'Προεπισκόπηση πριν την εκτύπωση εκκρεμότητας: Ναι -> Όχι',
    ]);
  });

  test('η παλέτα και το όριο αναφέρονται με τα ονόματά τους', () {
    final changes = initial
        .copyWith(
          palette: TaskColorPalette.classic,
          dueSoon: TaskDueSoonThreshold.twoHours,
        )
        .changesFrom(initial);

    expect(changes, [
      'Χρώματα Εκκρεμοτήτων: Φανάρι → Ουδέτερη',
      'Κοντά στη Λήξη: Λήγει Σήμερα → Τελευταίες 2 Ώρες',
    ]);
  });

  test('διακόπτης που γύρισε πίσω στην αρχική τιμή δεν είναι αλλαγή', () {
    final back = initial
        .copyWith(notifyHandovers: false)
        .copyWith(notifyHandovers: true);
    expect(back.changesFrom(initial), isEmpty);
  });
}
