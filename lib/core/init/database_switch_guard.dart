import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/active_critical_operations_provider.dart';
import '../providers/main_nav_request_provider.dart';
import '../providers/pending_deferred_actions_provider.dart';
import '../widgets/main_nav_destination.dart';
import '../widgets/transient_database_notice.dart';
import '../../features/calls/layout/call_form_clear.dart';
import '../../features/calls/layout/call_form_content.dart';
import '../../features/calls/provider/call_entry_provider.dart';
import '../../features/calls/provider/quick_call_session_provider.dart';
import '../../features/calls/provider/smart_entity_selector_provider.dart';
import '../../features/calls/screens/widgets/quick_call_dialog.dart';
import '../../features/database/providers/backup_scheduler_provider.dart';
import '../../features/database/widgets/other_sessions_gate.dart';

/// Είδος εμποδίου πριν την εναλλαγή αρχείου βάσης.
enum DatabaseSwitchBlockerKind {
  openCallForm,
  lansweeperSubmitRunning,
  backupJobRunning,
}

/// Περιγραφή εμποδίου εναλλαγής βάσης για τον διάλογο-φρουρό.
class DatabaseSwitchBlocker {
  const DatabaseSwitchBlocker({
    required this.kind,
    required this.title,
    required this.description,
    required this.interruptible,
  });

  final DatabaseSwitchBlockerKind kind;
  final String title;
  final String description;
  final bool interruptible;
}

/// Συλλέγει τα τρέχοντα εμπόδια εναλλαγής βάσης (χωρίς UI).
List<DatabaseSwitchBlocker> collectDatabaseSwitchBlockers(WidgetRef ref) {
  final blockers = <DatabaseSwitchBlocker>[];

  // Η ελαχιστοποιημένη γρήγορη καταγραφή είναι κι αυτή ανοιχτή κλήση: κρατά
  // καλούντες και τμήματα της τρέχουσας βάσης.
  final hasOpenCallForm =
      callFormHasContent(
        ref.read(callSmartEntityProvider),
        ref.read(callEntryProvider),
      ) ||
      ref.read(quickCallSessionProvider) == QuickCallPhase.minimized;
  if (hasOpenCallForm) {
    blockers.add(
      const DatabaseSwitchBlocker(
        kind: DatabaseSwitchBlockerKind.openCallForm,
        title: 'Ανοιχτή κλήση',
        description: 'Υπάρχει ανοιχτή κλήση σε εξέλιξη (πεδία φόρμας, χρονόμετρο ή σημειώσεις).',
        interruptible: true,
      ),
    );
  }

  final activeOps = ref.read(activeCriticalOperationsProvider);
  if (activeOps.contains(CriticalOperation.lansweeperTicketSubmit)) {
    blockers.add(
      const DatabaseSwitchBlocker(
        kind: DatabaseSwitchBlockerKind.lansweeperSubmitRunning,
        title: 'Αποστολή Lansweeper',
        description: 'Η αποστολή εισιτηρίου στο Lansweeper βρίσκεται σε εξέλιξη και δεν μπορεί να διακοπεί με ασφάλεια.',
        interruptible: false,
      ),
    );
  }

  if (ref.read(backupSchedulerProvider.notifier).isBackupJobRunning) {
    blockers.add(
      const DatabaseSwitchBlocker(
        kind: DatabaseSwitchBlockerKind.backupJobRunning,
        title: 'Αντίγραφο ασφαλείας',
        description: 'Το αντίγραφο ασφαλείας βρίσκεται σε εξέλιξη και δεν μπορεί να διακοπεί με ασφάλεια.',
        interruptible: false,
      ),
    );
  }

  return blockers;
}

/// Οριστικοποιεί κατηγορία Γ και καθαρίζει snackbars αναίρεσης πριν την εναλλαγή.
///
/// Καλείται ΜΟΝΟ όταν η εναλλαγή πρόκειται να επιτραπεί (`true`).
Future<bool> _finalizeAllowedDatabaseSwitch(
  BuildContext context,
  WidgetRef ref, {
  required String actionLabel,
  bool askAboutOtherSessions = true,
  bool Function()? canObserveOtherStations,
}) async {
  // Πριν από οτιδήποτε άλλο: ποιος άλλος κρατά τη βάση ανοιχτή; Ρωτιέται
  // **πριν** οριστικοποιηθούν οι εκκρεμείς αναιρέσεις, αλλιώς μια ακύρωση
  // εδώ θα άφηνε πίσω της ενέργειες που δεν μπορούν πια να αναιρεθούν.
  if (askAboutOtherSessions &&
      !await confirmDespiteOtherSessions(
        context,
        actionLabel: actionLabel,
        canObserve: canObserveOtherStations,
      )) {
    return false;
  }
  if (!context.mounted) return false;
  final outcome = await ref
      .read(pendingDeferredActionsProvider.notifier)
      .settleAll();
  _announceSettledDeferredActions(
    context.mounted
        ? ScaffoldMessenger.of(context)
        : appScaffoldMessengerKey.currentState,
    outcome,
  );
  return true;
}

/// Λέει στον χρήστη τι έγινε με όσα οριστικοποιήθηκαν πριν από την αλλαγή.
///
/// Τα μηνύματα της οθόνης καθαρίζονται πριν από την αλλαγή βάσης — μαζί και
/// το «η διαγραφή απέτυχε» που μόλις εμφανίστηκε. Γι' αυτό η αποτυχία ξαναλέγεται
/// εδώ, στη σύνοψη, και μένει περισσότερο στην οθόνη.
void _announceSettledDeferredActions(
  ScaffoldMessengerState? messenger,
  DeferredSettleOutcome outcome,
) {
  if (messenger == null) return;
  messenger.clearSnackBars();
  final summary = outcome.summary;
  if (summary == null) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(summary),
      duration: Duration(seconds: outcome.hasFailures ? 8 : 4),
    ),
  );
}

/// Τρέχει μια ροή εναλλαγής βάσης πίσω από τον φρουρό, δηλώνοντάς την όσο διαρκεί.
///
/// Η δήλωση [CriticalOperation.databaseSwitch] κλείνει την ΑΝΤΙΣΤΡΟΦΗ φορά του
/// ελέγχου αντιγράφων: ο φρουρός μπλοκάρει την εναλλαγή όταν τρέχει αντίγραφο,
/// ενώ αυτό εδώ εμποδίζει τον περιοδικό `_tick` του χρονοδιακόπτη να ΞΕΚΙΝΗΣΕΙ
/// αντίγραφο πάνω σε βάση που αλλάζει εκείνη τη στιγμή.
///
/// Επιστρέφει `false` όταν ο φρουρός απέρριψε την εναλλαγή (η [action] δεν τρέχει).
Future<bool> runGuardedDatabaseSwitch(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() action, {
  String actionLabel = 'Αλλαγή βάσης',
  bool Function()? canObserveOtherStations,
}) async {
  // Η δήλωση και το τέλος της κρίσιμης λειτουργίας δεν εξαρτώνται από την
  // οθόνη: ο φρουρός ρωτά με διάλογο, και η οθόνη μπορεί να κλείσει στο
  // μεταξύ (`FlowAnchor`).
  final container = ProviderScope.containerOf(context, listen: false);
  if (!await ensureDatabaseSwitchAllowed(
    context,
    ref,
    actionLabel: actionLabel,
    canObserveOtherStations: canObserveOtherStations,
  )) {
    return false;
  }
  final ops = container.read(activeCriticalOperationsProvider.notifier);
  ops.begin(CriticalOperation.databaseSwitch);
  try {
    await action();
    return true;
  } finally {
    ops.end(CriticalOperation.databaseSwitch);
  }
}

/// Επιστρέφει `true` αν επιτρέπεται να προχωρήσει η εναλλαγή βάσης.
///
/// Το [askAboutOtherSessions] μπαίνει `false` όταν ο έλεγχος γίνεται **πριν**
/// από ένα ενδιάμεσο βήμα που δεν αλλάζει τίποτα — τον επιλογέα αρχείου, για
/// παράδειγμα. Η ίδια η εναλλαγή ξαναρωτά αμέσως μετά, και δύο ίδιοι διάλογοι
/// στη σειρά μαθαίνουν τον άνθρωπο να τους προσπερνά χωρίς να τους διαβάζει.
Future<bool> ensureDatabaseSwitchAllowed(
  BuildContext context,
  WidgetRef ref, {
  String actionLabel = 'Αλλαγή βάσης',
  bool askAboutOtherSessions = true,
  bool Function()? canObserveOtherStations,
}) async {
  final blockers = collectDatabaseSwitchBlockers(ref);
  if (blockers.isEmpty) {
    return _finalizeAllowedDatabaseSwitch(
      context,
      ref,
      actionLabel: actionLabel,
      askAboutOtherSessions: askAboutOtherSessions,
      canObserveOtherStations: canObserveOtherStations,
    );
  }

  final nonInterruptible = blockers
      .where((b) => !b.interruptible)
      .toList(growable: false);
  if (nonInterruptible.isNotEmpty) {
    if (!context.mounted) return false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final names = nonInterruptible.map((b) => b.title).join(', ');
        return AlertDialog(
          title: const Text('Δεν είναι εφικτή η αλλαγή βάσης'),
          content: Text(
            '$names.\n\n'
            'Η ενέργεια βρίσκεται σε εξέλιξη και δεν μπορεί να διακοπεί με ασφάλεια. '
            'Περιμένετε να ολοκληρωθεί και δοκιμάστε ξανά.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Εντάξει, θα περιμένω'),
            ),
          ],
        );
      },
    );
    return false;
  }

  if (!context.mounted) return false;
  // Η οθόνη που ζήτησε την αλλαγή μπορεί να κλείσει όσο ο διάλογος περιμένει
  // απάντηση: ό,τι διαβάζεται μετά τον διάλογο διαβάζεται από τον container,
  // που ζει όσο η εφαρμογή, όχι από το `ref` της οθόνης.
  final container = ProviderScope.containerOf(context, listen: false);
  final choice = await showDialog<_OpenCallFormGuardChoice>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('Δεν είναι εφικτή η αλλαγή βάσης'),
      content: const Text(
        'Δεν είναι εφικτή η αλλαγή βάσης διότι υπάρχει ανοιχτή κλήση σε εξέλιξη',
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.of(ctx).pop(_OpenCallFormGuardChoice.cancel),
          child: const Text('Άκυρο'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.of(ctx).pop(_OpenCallFormGuardChoice.discardCall),
          child: const Text('Διακοπή κλήσης'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(ctx).pop(_OpenCallFormGuardChoice.goToCall),
          child: const Text('Μετάβαση στην κλήση'),
        ),
      ],
    ),
  );

  switch (choice) {
    case _OpenCallFormGuardChoice.discardCall:
      // Πλήρης εκκαθάριση (4 βήματα + ξέπλυμα αλυσίδας): η φόρμα καθαρίζεται ενώ
      // η οθόνη κλήσεων ΔΕΝ είναι προσαρτημένη, οπότε τα σκέτα clearAll/reset θα
      // άφηναν κολλημένες επιβεβαιώσεις/μάνταλο και «dirty» providers.
      clearCallFormCompletelyIn(container);
      container.read(quickCallSessionProvider.notifier).end();
      if (!context.mounted) {
        final outcome = await container
            .read(pendingDeferredActionsProvider.notifier)
            .settleAll();
        _announceSettledDeferredActions(
          appScaffoldMessengerKey.currentState,
          outcome,
        );
        return true;
      }
      return _finalizeAllowedDatabaseSwitch(
        context,
        ref,
        actionLabel: actionLabel,
        askAboutOtherSessions: askAboutOtherSessions,
        canObserveOtherStations: canObserveOtherStations,
      );
    case _OpenCallFormGuardChoice.goToCall:
      // Η ελαχιστοποιημένη γρήγορη καταγραφή επανέρχεται εκεί που βρίσκεται ο
      // χρήστης· αλλιώς η κλήση είναι η κύρια φόρμα.
      if (container.read(quickCallSessionProvider) ==
          QuickCallPhase.minimized) {
        if (context.mounted) unawaited(showQuickCallDialog(context));
        return false;
      }
      if (context.mounted) {
        Navigator.of(
          context,
          rootNavigator: true,
        ).popUntil((route) => route.isFirst);
      }
      container
          .read(mainNavRequestProvider.notifier)
          .request(const MainNavRequest(destination: MainNavDestination.calls));
      return false;
    case _OpenCallFormGuardChoice.cancel:
    case null:
      return false;
  }
}

enum _OpenCallFormGuardChoice { cancel, discardCall, goToCall }
