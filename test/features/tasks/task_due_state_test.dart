// Τι λέει η προθεσμία μιας εκκρεμότητας: η κρίση πίσω από το χρώμα και το σήμα.
//
//   flutter test test/features/tasks/task_due_state_test.dart

import 'package:call_logger/features/tasks/models/task.dart';
import 'package:call_logger/features/tasks/models/task_color_palette.dart';
import 'package:call_logger/features/tasks/models/task_due_state.dart';
import 'package:call_logger/features/tasks/providers/task_appearance_provider.dart';
import 'package:call_logger/features/tasks/screens/task_card.dart';
import 'package:call_logger/features/tasks/widgets/task_due_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Τετάρτη 25/11/2026, 10:00.
final _now = DateTime(2026, 11, 25, 10);

Task _task(DateTime due, {String status = 'open'}) =>
    Task(title: 'Τόνερ', dueDate: due.toIso8601String(), status: status);

TaskDueState? _state(
  DateTime due, {
  String status = 'open',
  TaskDueSoonThreshold threshold = TaskDueSoonThreshold.today,
  DateTime? now,
}) => TaskDueState.of(
  _task(due, status: status),
  now: now ?? _now,
  threshold: threshold,
);

String _label(DateTime due, {DateTime? now}) => TaskDueState.overdue.labelFor(
  now: now ?? _now,
  due: due,
  threshold: TaskDueSoonThreshold.today,
);

Future<void> _pumpCard(
  WidgetTester tester,
  Task task, {
  TaskAppearance appearance = const TaskAppearance(),
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [taskAppearanceProvider.overrideWith((ref) => appearance)],
      child: MaterialApp(
        home: Scaffold(body: TaskCard(task: task)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('το σήμα πάνω στην κάρτα', () {
    final past = DateTime.now().subtract(const Duration(days: 3));

    testWidgets('κλειστή με περασμένη προθεσμία γράφει «Ολοκληρώθηκε»', (
      tester,
    ) async {
      await _pumpCard(tester, _task(past, status: 'closed'));

      expect(find.text('Ολοκληρώθηκε'), findsOneWidget);
      expect(find.textContaining('Καθυστέρηση'), findsNothing);
    });

    testWidgets('αναβολή που πέρασε: καθυστερεί, με το σημάδι της αναβολής', (
      tester,
    ) async {
      await _pumpCard(tester, _task(past, status: 'snoozed'));

      expect(find.text('Καθυστέρηση 3 ημερών'), findsOneWidget);
      expect(find.byIcon(Icons.pause_circle_outline), findsOneWidget);
    });

    testWidgets('στη «Ουδέτερη» μένει το παλιό σήμα κατάστασης', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        _task(past),
        appearance: const TaskAppearance(palette: TaskColorPalette.classic),
      );

      expect(find.byType(TaskDueBadge), findsNothing);
      expect(find.text('ανοιχτή'), findsOneWidget);
    });

    testWidgets('η κάρτα αλλάζει μόνη της όταν περάσει η ώρα', (tester) async {
      final task = _task(DateTime.now().add(const Duration(days: 2)));
      await _pumpCard(tester, task);
      expect(find.text('Εμπρόθεσμη'), findsOneWidget);

      // Το ρολόι της κάρτας χτυπά χωρίς νέα δεδομένα από τη λίστα.
      final before = tester.widget<TaskDueBadge>(find.byType(TaskDueBadge));
      await tester.pump(const Duration(minutes: 1, seconds: 1));
      final after = tester.widget<TaskDueBadge>(find.byType(TaskDueBadge));
      expect(identical(before, after), isFalse);
    });
  });

  test('κλειστή με περασμένη προθεσμία δεν είναι καθυστερημένη', () {
    expect(
      _state(DateTime(2026, 11, 1, 8), status: 'closed'),
      TaskDueState.closed,
    );
    expect(
      _state(DateTime(2026, 11, 25, 10, 30), status: 'closed'),
      TaskDueState.closed,
      reason: 'ούτε «κοντά στη λήξη»',
    );
  });

  test('ανοιχτή: καθυστερεί, κοντά στη λήξη, εμπρόθεσμη', () {
    expect(_state(DateTime(2026, 11, 25, 9, 59)), TaskDueState.overdue);
    expect(_state(DateTime(2026, 11, 25, 10)), TaskDueState.dueSoon);
    expect(_state(DateTime(2026, 11, 25, 23, 59)), TaskDueState.dueSoon);
    expect(_state(DateTime(2026, 11, 26)), TaskDueState.onTime);
  });

  test('η αναβολή δεν κρύβει ποτέ καθυστέρηση ή λήξη που πλησιάζει', () {
    TaskDueState? snoozed(DateTime due) => _state(due, status: 'snoozed');
    expect(snoozed(DateTime(2026, 11, 30, 8)), TaskDueState.snoozed);
    expect(snoozed(DateTime(2026, 11, 25, 13)), TaskDueState.dueSoon);
    expect(snoozed(DateTime(2026, 10, 2, 8)), TaskDueState.overdue);
  });

  test('το όριο σε ώρες μετρά ώρες, και περνά τα μεσάνυχτα', () {
    const two = TaskDueSoonThreshold.twoHours;
    const one = TaskDueSoonThreshold.oneHour;
    expect(
      _state(DateTime(2026, 11, 25, 11, 59), threshold: two),
      TaskDueState.dueSoon,
    );
    expect(
      _state(DateTime(2026, 11, 25, 12), threshold: two),
      TaskDueState.onTime,
    );
    expect(
      _state(DateTime(2026, 11, 25, 11), threshold: one),
      TaskDueState.onTime,
    );
    expect(
      _state(
        DateTime(2026, 11, 26, 0, 30),
        threshold: one,
        now: DateTime(2026, 11, 25, 23, 45),
      ),
      TaskDueState.dueSoon,
    );
  });

  test('χωρίς λήξη που διαβάζεται δεν υπάρχει κρίση', () {
    final task = Task(title: 'Χωρίς ώρα', dueDate: '', status: 'open');
    expect(
      TaskDueState.of(task, now: _now, threshold: TaskDueSoonThreshold.today),
      isNull,
    );
  });

  test('το σήμα λέει πόσο καθυστερεί, με σωστό ενικό', () {
    expect(_label(DateTime(2026, 11, 25, 9, 59, 40)), 'Καθυστέρηση 1 λεπτού');
    expect(_label(DateTime(2026, 11, 25, 9, 15)), 'Καθυστέρηση 45 λεπτών');
    expect(_label(DateTime(2026, 11, 25, 9)), 'Καθυστέρηση 1 ώρας');
    expect(_label(DateTime(2026, 11, 24, 12)), 'Καθυστέρηση 22 ωρών');
    expect(_label(DateTime(2026, 11, 24, 8)), 'Καθυστέρηση 1 ημέρας');
    expect(_label(DateTime(2026, 11, 23, 13, 27)), 'Καθυστέρηση 2 ημερών');
  });

  test('η ημέρα των 25 ωρών μετρά ως μία', () {
    expect(
      _label(DateTime(2026, 10, 24, 10), now: DateTime(2026, 10, 25, 10)),
      'Καθυστέρηση 1 ημέρας',
    );
    expect(
      _label(
        DateTime(2026, 10, 25, 0, 10),
        now: DateTime(2026, 10, 25, 23, 55),
      ),
      'Καθυστέρηση 1 ημέρας',
      reason: 'ποτέ «0 ημερών» μέσα στην ίδια ημέρα',
    );
  });

  test('«σήμερα» γράφεται μόνο όταν το όριο είναι η ημέρα', () {
    String soon(TaskDueSoonThreshold t) =>
        TaskDueState.dueSoon.labelFor(now: _now, due: _now, threshold: t);
    expect(soon(TaskDueSoonThreshold.today), 'Λήγει σήμερα');
    expect(soon(TaskDueSoonThreshold.oneHour), 'Λήγει σύντομα');
  });

  test('χωρίς επιλογή ισχύει το Φανάρι και το «Λήγει σήμερα»', () {
    expect(TaskColorPalette.fromStorage(null), TaskColorPalette.trafficLight);
    expect(TaskColorPalette.fromStorage('x'), TaskColorPalette.trafficLight);
    expect(TaskDueSoonThreshold.fromStorage(null), TaskDueSoonThreshold.today);
  });

  test('η «Ουδέτερη» κρατά τη μία ώρα, όποιο όριο κι αν επιλέχθηκε', () {
    const classic = TaskAppearance(palette: TaskColorPalette.classic);
    expect(classic.effectiveDueSoon, TaskDueSoonThreshold.oneHour);
    expect(const TaskAppearance().effectiveDueSoon, TaskDueSoonThreshold.today);
  });

  test('κάθε νέα παλέτα έχει χρώματα για κάθε κατάσταση', () {
    for (final palette in TaskColorPalette.values) {
      for (final state in TaskDueState.values) {
        expect(
          palette.colorsFor(state) == null,
          palette == TaskColorPalette.classic,
          reason: '${palette.name} · ${state.name}',
        );
      }
    }
  });
}
