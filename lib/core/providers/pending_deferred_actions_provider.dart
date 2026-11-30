import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Αναβαλλόμενη ενέργεια που πρέπει να οριστικοποιηθεί πριν από εναλλαγή βάσης.
class PendingDeferredAction {
  const PendingDeferredAction({
    required this.token,
    required this.label,
    required this.settle,
    this.failureMessage,
  });

  final int token;

  /// Ονομαστική περιγραφή για τον χρήστη (π.χ. snackbar «Ολοκληρώθηκαν πρώτα»).
  final String label;

  /// Τι λέγεται στον χρήστη αν η οριστικοποίηση αποτύχει — το ίδιο μήνυμα
  /// που θα έβλεπε χωρίς αλλαγή βάσης. Χωρίς αυτό λέγεται το [label].
  final String? failureMessage;

  /// Οριστικοποιεί ΤΩΡΑ αυτό που θα γινόταν αργότερα, πάνω στην ανοιχτή βάση.
  final Future<void> Function() settle;
}

/// Μητρώο αναβαλλόμενων ενεργειών (μη-autoDispose).
class PendingDeferredActionsNotifier
    extends Notifier<List<PendingDeferredAction>> {
  int _nextToken = 1;

  @override
  List<PendingDeferredAction> build() => const <PendingDeferredAction>[];

  /// Καταχωρεί ενέργεια και επιστρέφει μοναδικό token για [unregister].
  int register({
    required String label,
    required Future<void> Function() settle,
    String? failureMessage,
  }) {
    final token = _nextToken++;
    state = [
      ...state,
      PendingDeferredAction(
        token: token,
        label: label,
        settle: settle,
        failureMessage: failureMessage,
      ),
    ];
    return token;
  }

  void unregister(int token) {
    state = [
      for (final action in state)
        if (action.token != token) action,
    ];
  }

  /// Εκτελεί όλα τα [PendingDeferredAction.settle] με τη σειρά, αδειάζει τη
  /// λίστα και επιστρέφει τι ολοκληρώθηκε και τι απέτυχε.
  ///
  /// Η αποτυχία επιστρέφεται, δεν μένει μόνο στο αρχείο καταγραφής: η αλλαγή
  /// βάσης καθαρίζει τα μηνύματα της οθόνης, οπότε αλλιώς ο χρήστης δεν θα
  /// μάθαινε ποτέ ότι η διαγραφή που περίμενε δεν έγινε.
  Future<DeferredSettleOutcome> settleAll() async {
    final pending = List<PendingDeferredAction>.of(state);
    state = const <PendingDeferredAction>[];
    final labels = <String>[];
    final failures = <String>[];
    for (final action in pending) {
      try {
        await action.settle();
        labels.add(action.label);
      } catch (e, st) {
        failures.add(action.failureMessage ?? action.label);
        developer.log(
          'Αποτυχία οριστικοποίησης αναβαλλόμενης ενέργειας: ${action.label}',
          name: 'pending_deferred_actions',
          error: e,
          stackTrace: st,
        );
      }
    }
    return DeferredSettleOutcome(completed: labels, failures: failures);
  }
}

/// Τι έγινε με τις αναβαλλόμενες ενέργειες που οριστικοποιήθηκαν πρόωρα.
class DeferredSettleOutcome {
  const DeferredSettleOutcome({
    required this.completed,
    required this.failures,
  });

  /// Τα labels όσων ολοκληρώθηκαν.
  final List<String> completed;

  /// Τα μηνύματα αποτυχίας όσων δεν ολοκληρώθηκαν.
  final List<String> failures;

  bool get hasFailures => failures.isNotEmpty;

  /// Το κείμενο της σύνοψης για τον χρήστη, ή `null` όταν δεν υπάρχει τίποτα
  /// να πει.
  String? get summary {
    final lines = [
      if (completed.isNotEmpty) 'Ολοκληρώθηκαν πρώτα: ${completed.join(', ')}',
      ...failures,
    ];
    return lines.isEmpty ? null : lines.join('\n');
  }
}

final pendingDeferredActionsProvider =
    NotifierProvider<
      PendingDeferredActionsNotifier,
      List<PendingDeferredAction>
    >(PendingDeferredActionsNotifier.new);
