// Πότε εμφανίζεται η ειδοποίηση και πότε περιμένει.
//
// Τρεις λόγοι σιωπής, και κανένας δεν χάνει ειδοποίηση: ενεργή κλήση, κλειστή
// ρύθμιση, διάλογος ήδη ανοιχτός. Η κρατημένη ειδοποίηση εμφανίζεται μόλις ο
// λόγος πάψει να ισχύει — χωρίς να χρειάζεται νέα εγγραφή στη βάση για αφορμή.
//
//   flutter test test/features/tasks/task_notifications_listener_test.dart

import 'dart:async';

import 'package:call_logger/core/database/task_notifications_repository.dart';
import 'package:call_logger/core/models/operator.dart';
import 'package:call_logger/core/providers/settings_provider.dart';
import 'package:call_logger/core/services/current_operator.dart';
import 'package:call_logger/core/services/main_screen_announcements.dart';
import 'package:call_logger/core/widgets/modal_route_tracker.dart';
import 'package:call_logger/features/calls/provider/call_entry_provider.dart';
import 'package:call_logger/features/operators/providers/operator_directory_providers.dart';
import 'package:call_logger/features/tasks/models/task_notification.dart';
import 'package:call_logger/features/tasks/providers/task_notifications_provider.dart';
import 'package:call_logger/features/tasks/widgets/task_notifications_listener.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _kDialogTitle = 'Νέα εκκρεμότητα για εσένα';

/// Αποθήκη που δεν καταφέρνει να γράψει — η βάση δεν απαντά τη στιγμή που ο
/// χρήστης πατά «Εντάξει».
class _FailingRepository extends TaskNotificationsRepository {
  @override
  Future<void> clearFor(int recipientOperatorId) async =>
      throw StateError('database is locked');
}

/// Ο διακόπτης «τρέχει κλήση τώρα;» μέσα στο τεστ — ώστε η μετάβαση από
/// «μιλάω» σε «τελείωσα» να γίνεται όπως στην πράξη, χωρίς πραγματικό
/// χρονόμετρο κλήσης.
class _OnCallNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

final _onCall = NotifierProvider<_OnCallNotifier, bool>(_OnCallNotifier.new);

TaskNotification _notification() => TaskNotification(
  id: 1,
  taskId: 1,
  kind: TaskNotificationKind.assigned,
  taskTitle: 'Δεν τυπώνει ο εκτυπωτής του ΤΕΠ',
  createdAt: DateTime(2026, 9, 14, 9, 12),
  actorOperatorId: 22,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    required List<TaskNotification> pending,
    bool enabled = true,
    bool onCall = false,
    TaskNotificationsRepository? repository,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // Ο ακροατής ζει στην κύρια οθόνη, και περνά από την πύλη της.
    // Δικός του μετρητής διαλόγων ανά τεστ: ένας διάλογος που έμεινε ανοιχτός
    // στο προηγούμενο δεν πρέπει να κρατά την πύλη κλειστή στο επόμενο.
    final dialogs = ModalRouteTracker();
    MainScreenAnnouncements.resetForTest(dialogs: dialogs);
    MainScreenAnnouncements.open();
    addTearDown(MainScreenAnnouncements.resetForTest);

    final container = ProviderContainer(
      overrides: [
        operatorNamesProvider.overrideWith(
          (ref) async => {11: 'Βασίλης', 22: 'Βλάσης'},
        ),
        taskNotificationsProvider.overrideWith((ref) async => pending),
        if (repository != null)
          taskNotificationsRepositoryProvider.overrideWithValue(repository),
        notifyTaskHandoversProvider.overrideWith((ref) async => enabled),
        callEntryHasActiveCallProvider.overrideWith(
          (ref) => ref.watch(_onCall),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(_onCall.notifier).set(onCall);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorObservers: [dialogs],
          home: const Scaffold(body: TaskNotificationsListener()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('ειδοποίηση σε ήρεμη οθόνη: εμφανίζεται', (tester) async {
    await pump(tester, pending: [_notification()]);

    expect(find.text(_kDialogTitle), findsOneWidget);
  });

  testWidgets('τίποτα να δείξει: κανένας διάλογος', (tester) async {
    await pump(tester, pending: const []);

    expect(find.text(_kDialogTitle), findsNothing);
  });

  testWidgets('ενεργή κλήση: σιωπά', (tester) async {
    await pump(tester, pending: [_notification()], onCall: true);

    expect(
      find.text(_kDialogTitle),
      findsNothing,
      reason: 'Ο χειριστής μιλά με άνθρωπο — δεν του κόβεται η φόρμα.',
    );
  });

  testWidgets('η κλήση τελειώνει: η κρατημένη εμφανίζεται', (tester) async {
    final container = await pump(
      tester,
      pending: [_notification()],
      onCall: true,
    );
    expect(find.text(_kDialogTitle), findsNothing);

    container.read(_onCall.notifier).set(false);
    await tester.pumpAndSettle();

    expect(
      find.text(_kDialogTitle),
      findsOneWidget,
      reason: 'Η ειδοποίηση κρατήθηκε, δεν χάθηκε.',
    );
  });

  testWidgets('άλλος διάλογος ανοιχτός: περιμένει να κλείσει, και μετά '
      'εμφανίζεται', (tester) async {
    // Ο χρήστης έχει μπροστά του μια επιβεβαίωση όταν φτάνει η ειδοποίηση· το
    // πάτημα που ετοιμάζει δεν πρέπει να πέσει σε άλλο παράθυρο.
    final container = await pump(
      tester,
      pending: [_notification()],
      onCall: true,
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      showDialog<void>(
        context: navigator.context,
        builder: (_) => const AlertDialog(title: Text('Επιβεβαίωση')),
      ),
    );
    await tester.pumpAndSettle();

    container.read(_onCall.notifier).set(false);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(
      find.text(_kDialogTitle),
      findsNothing,
      reason: 'Δεν ανοίγει πάνω από τον διάλογο του χρήστη.',
    );

    navigator.pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(
      find.text(_kDialogTitle),
      findsOneWidget,
      reason: 'Η ειδοποίηση κρατήθηκε, δεν χάθηκε.',
    );
  });

  testWidgets('η ρύθμιση είναι κλειστή: σιωπά', (tester) async {
    await pump(tester, pending: [_notification()], enabled: false);

    expect(find.text(_kDialogTitle), findsNothing);
  });

  testWidgets('ποτέ δεύτερος διάλογος πάνω στον πρώτο', (tester) async {
    await pump(tester, pending: [_notification()]);
    expect(find.text(_kDialogTitle), findsOneWidget);

    // Δεύτερος κύκλος του φρουρού όσο ο πρώτος διάλογος στέκει ανοιχτός.
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text(_kDialogTitle), findsOneWidget);
  });

  testWidgets('κλείσιμο με Escape: ο διάλογος ΔΕΝ ξαναπετάγεται', (
    tester,
  ) async {
    // Το πιο ενοχλητικό σκέλος του σφάλματος: ο διάλογος έκλεινε κανονικά,
    // αλλά το επόμενο build έβλεπε την ίδια μη άδεια ουρά και τον ξανάνοιγε —
    // και ο άνθρωπος δεν μπορούσε να τον ξεφορτωθεί με τίποτα.
    final container = await pump(tester, pending: [_notification()]);
    expect(find.text(_kDialogTitle), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.text(_kDialogTitle), findsNothing);

    // Ο κύκλος φρεσκάδας ξαναδιαβάζει την ουρά κάθε λεπτό — και η ουρά είναι
    // ακόμη γεμάτη, αφού το Escape σκόπιμα δεν σβήνει τίποτα. Ακριβώς εδώ ο
    // διάλογος ξαναπεταγόταν, ξανά και ξανά.
    container.invalidate(taskNotificationsProvider);
    await tester.pumpAndSettle();

    expect(find.text(_kDialogTitle), findsNothing);
  });

  testWidgets('«Εντάξει» χωρίς να γραφτεί η απάντηση: λέει ότι απέτυχε και δεν '
      'ξαναπετάγεται', (tester) async {
    CurrentOperator.activate(
      Operator(id: 11, displayName: 'Βασίλης', createdAt: DateTime(2026)),
    );
    addTearDown(CurrentOperator.reset);
    final container = await pump(
      tester,
      pending: [_notification()],
      repository: _FailingRepository(),
    );

    await tester.tap(find.text('Εντάξει'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Αποτυχία αποθήκευσης της απάντησης'),
      findsOneWidget,
    );
    expect(find.text(_kDialogTitle), findsNothing);

    container.invalidate(taskNotificationsProvider);
    await tester.pumpAndSettle();
    expect(find.text(_kDialogTitle), findsNothing);
  });
}
