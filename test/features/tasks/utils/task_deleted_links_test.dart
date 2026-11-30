// Η φόρμα επεξεργασίας εκκρεμότητας λέει ποια συνδεδεμένα στοιχεία έχουν
// διαγραφεί από τον Κατάλογο — όσο φαίνονται ακόμη αμετάβλητα.
//
//   flutter test test/features/tasks/utils/task_deleted_links_test.dart

import 'package:call_logger/features/tasks/models/task.dart';
import 'package:call_logger/features/tasks/utils/task_deleted_links.dart';
import 'package:flutter_test/flutter_test.dart';

Task _task({
  bool callerDeleted = false,
  bool departmentDeleted = false,
  bool equipmentDeleted = false,
}) => Task(
  id: 1,
  title: 'Δεν τυπώνει',
  dueDate: '2026-09-01T10:00:00.000',
  status: 'open',
  userText: 'Βαρβάρα Ψαρρά',
  departmentText: 'Γραμματεία ΤΕΠ',
  equipmentText: '5010',
  callerLinkedDeleted: callerDeleted,
  departmentLinkedDeleted: departmentDeleted,
  equipmentLinkedDeleted: equipmentDeleted,
);

void main() {
  test('διαγραμμένος καλών, τμήμα και εξοπλισμός αναφέρονται με τη σειρά', () {
    final shown = taskDeletedLinksStillShown(
      _task(
        callerDeleted: true,
        departmentDeleted: true,
        equipmentDeleted: true,
      ),
      callerText: 'Βαρβάρα Ψαρρά',
      departmentText: 'Γραμματεία ΤΕΠ',
      equipmentText: '5010',
    );

    expect(shown, ['Βαρβάρα Ψαρρά', 'Γραμματεία ΤΕΠ', '5010']);
  });

  test('ό,τι υπάρχει ακόμη στον Κατάλογο δεν αναφέρεται', () {
    final shown = taskDeletedLinksStillShown(
      _task(equipmentDeleted: true),
      callerText: 'Βαρβάρα Ψαρρά',
      departmentText: 'Γραμματεία ΤΕΠ',
      equipmentText: '5010',
    );

    expect(shown, ['5010']);
  });

  test('πεδίο που άλλαξε ο χρήστης παύει να αναφέρεται', () {
    final shown = taskDeletedLinksStillShown(
      _task(callerDeleted: true),
      callerText: 'Γεωργία Παπαγεωργίου',
      departmentText: 'Γραμματεία ΤΕΠ',
      equipmentText: '5010',
    );

    expect(shown, isEmpty);
  });
}
