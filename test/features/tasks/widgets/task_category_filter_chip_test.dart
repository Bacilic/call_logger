// Το φίλτρο κατηγορίας των Εκκρεμοτήτων: πολλές κατηγορίες μαζί, και
// «Χωρίς Κατηγορία» (απόφαση Διευθυντή 09/12/2026).
//
//   flutter test test/features/tasks/widgets/task_category_filter_chip_test.dart

import 'package:call_logger/features/tasks/models/task_filter.dart';
import 'package:call_logger/features/tasks/widgets/task_category_filter_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _categories = [
  (id: 1, name: 'Medico'),
  (id: 2, name: 'Nexus'),
  (id: 3, name: 'Word'),
];

TaskCategoryFilterChip _chip(TaskCategoryFilter current) =>
    TaskCategoryFilterChip(
      categories: _categories,
      hasUncategorized: true,
      current: current,
      onChanged: (_) {},
    );

void main() {
  test('η ετικέτα λέει τι είναι επιλεγμένο', () {
    expect(_chip(TaskCategoryFilter.all).label, 'Όλες οι Κατηγορίες');
    expect(_chip(const TaskCategoryFilter(ids: {2})).label, 'Nexus');
    expect(_chip(const TaskCategoryFilter(ids: {1, 3})).label, 'Medico +1');
    expect(
      _chip(const TaskCategoryFilter(uncategorized: true)).label,
      'Χωρίς Κατηγορία',
    );
  });

  test('το ξανα-τσεκάρισμα αφαιρεί, και άδεια επιλογή = όλες', () {
    final picked = TaskCategoryFilter.all.toggled(1).toggled(2);
    expect(picked.ids, {1, 2});
    expect(picked.toggled(1).toggled(2).isAll, isTrue);
  });

  testWidgets('δύο κατηγορίες επιλέγονται χωρίς να ξανανοίξει το μενού', (
    tester,
  ) async {
    var current = TaskCategoryFilter.all;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => TaskCategoryFilterChip(
              categories: _categories,
              hasUncategorized: true,
              current: current,
              onChanged: (value) => setState(() => current = value),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Όλες οι Κατηγορίες'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Medico'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nexus'));
    await tester.pumpAndSettle();

    expect(current.ids, {1, 2});
  });

  testWidgets('το μενού δεν μετακινείται μετά το πρώτο τσεκάρισμα: δεύτερο '
      'κλικ στην ίδια θέση πιάνει την επόμενη κατηγορία', (tester) async {
    var current = TaskCategoryFilter.all;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          // Όπως στις Εκκρεμότητες: το chip κάθεται δεξιά στη γραμμή.
          body: StatefulBuilder(
            builder: (context, setState) => Row(
              children: [
                const Spacer(),
                TaskCategoryFilterChip(
                  categories: _categories,
                  hasUncategorized: true,
                  current: current,
                  onChanged: (value) => setState(() => current = value),
                ),
                const SizedBox(width: 80),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Όλες οι Κατηγορίες'));
    await tester.pumpAndSettle();
    // Η αριστερή άκρη της γραμμής «Nexus»: εκεί πέφτει ένα γρήγορο κλικ.
    final nexusBefore =
        tester
            .getRect(
              find.ancestor(
                of: find.text('Nexus'),
                matching: find.byType(CheckboxMenuButton),
              ),
            )
            .centerLeft +
        const Offset(6, 0);
    await tester.tap(find.text('Medico'));
    await tester.pumpAndSettle();
    await tester.tapAt(nexusBefore);
    await tester.pumpAndSettle();

    expect(current.ids, {1, 2});
  });
}
