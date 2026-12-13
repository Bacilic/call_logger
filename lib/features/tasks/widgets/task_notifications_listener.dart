import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/settings_provider.dart';
import '../../../core/services/crash_log_service.dart';
import '../../../core/services/current_operator.dart';
import '../../../core/services/main_screen_announcements.dart';
import '../../../core/services/settings_service.dart';
import '../../calls/provider/call_entry_provider.dart';
import '../models/task_notification.dart';
import '../providers/task_notifications_provider.dart';
import '../services/task_notification_navigation.dart';
import 'task_notifications_dialog.dart';
import '../../../core/utils/background_task.dart';
import '../../../core/utils/run_after_next_frame.dart';
import '../../../core/utils/user_facing_error_messages.dart';

/// Δείχνει τι περιμένει τον χειριστή, σε **όποια οθόνη κι αν βρίσκεται**.
///
/// Κάθεται στο κέλυφος και όχι στην οθόνη Εκκρεμότητες: η ανάθεση γίνεται στο
/// μηχάνημα του άλλου, και ο παραλήπτης μπορεί να δουλεύει οπουδήποτε.
///
/// **Δεν έχει δικό του χρονομετρητή.** Ο περιοδικός φρουρός της κοινόχρηστης
/// βάσης ξαναδιαβάζει τις ειδοποιήσεις μαζί με όλα τα υπόλοιπα· εδώ γίνεται
/// μόνο η απόφαση «τώρα ή αργότερα».
///
/// Τρεις λόγοι σιωπής, και κανένας δεν χάνει ειδοποίηση:
///
/// 1. **Ενεργή κλήση.** Ο χειριστής μιλά με άνθρωπο· ένας διάλογος μπροστά στη
///    φόρμα είναι το χειρότερο δυνατό timing. Η ειδοποίηση μένει γραμμένη και
///    εμφανίζεται μόλις η κλήση τελειώσει.
/// 2. **Η ρύθμιση είναι κλειστή.** Οι ειδοποιήσεις εξακολουθούν να γράφονται —
///    αν την ξανανοίξει, δεν βρίσκει άδειο παρελθόν.
/// 3. **Διάλογος ήδη ανοιχτός** — ο δικός του ή **οποιοσδήποτε** άλλος. Ποτέ
///    από πάνω σε παράθυρο όπου δουλεύει ο χρήστης: η εμφάνιση περνά από την
///    [MainScreenAnnouncements], που περιμένει να κλείσουν όλοι οι διάλογοι.
class TaskNotificationsListener extends ConsumerStatefulWidget {
  const TaskNotificationsListener({super.key});

  @override
  ConsumerState<TaskNotificationsListener> createState() =>
      _TaskNotificationsListenerState();
}

class _TaskNotificationsListenerState
    extends ConsumerState<TaskNotificationsListener> {
  bool _dialogOpen = false;

  /// Ειδοποιήσεις που δείχτηκαν ήδη και **δεν** σβήστηκαν.
  ///
  /// Χωρίς αυτό ο διάλογος δεν έφευγε ποτέ από την οθόνη: μόλις έκλεινε, το
  /// `build` ξανάβλεπε την ίδια μη άδεια λίστα και τον ξανάνοιγε. Συνέβαινε σε
  /// δύο δρόμους — με Escape ή κλικ έξω (όπου σκόπιμα δεν σβήνεται τίποτα),
  /// και όταν η διαγραφή δεν γινόταν γιατί δεν υπήρχε αναγνωρισμένος χρήστης.
  ///
  /// **Μνήμη συνεδρίας, όχι απόφαση.** Δεν γράφεται πουθενά: στην επόμενη
  /// εκκίνηση οι ειδοποιήσεις ξαναεμφανίζονται κανονικά, γιατί το «δεν
  /// απάντησα τώρα» δεν σημαίνει «μην με ξαναρωτήσεις ποτέ» — αυτό το λέει
  /// μόνο το κουτάκι στον διάλογο.
  final Set<int> _shownWithoutAnswer = <int>{};

  /// Έχει ήδη ζητηθεί εμφάνιση από την πύλη και περιμένει τη σειρά της —
  /// ώστε τα επόμενα `build` να μη γεμίζουν την ουρά με αντίγραφα.
  bool _waitingForTurn = false;

  /// Οι ειδοποιήσεις που πρέπει να δειχτούν **τώρα**, ή κενή αν κάποιος λόγος
  /// σιωπής ισχύει. Διαβάζεται τη στιγμή της εμφάνισης, όχι της αίτησης: όσο
  /// περίμενε, μπορεί να τελείωσε ή να άρχισε κλήση, ή να ήρθαν κι άλλες.
  List<TaskNotification> _dueNow({
    required bool onCall,
    required bool enabled,
    required List<TaskNotification> pending,
  }) {
    if (onCall || !enabled || _dialogOpen) return const [];
    return pending.where((n) => !_shownWithoutAnswer.contains(n.id)).toList();
  }

  List<TaskNotification> _readDueNow() => _dueNow(
    onCall: ref.read(callEntryHasActiveCallProvider),
    enabled: ref.read(notifyTaskHandoversProvider).value ?? true,
    pending:
        ref.read(taskNotificationsProvider).value ?? const <TaskNotification>[],
  );

  /// Ζητά σειρά από την πύλη της κύριας οθόνης, μία φορά.
  void _requestTurn() {
    if (_waitingForTurn) return;
    _waitingForTurn = true;
    MainScreenAnnouncements.announce(
      () => unawaited(runAfterNextFrame(_takeTurn)),
    );
  }

  void _takeTurn() {
    _waitingForTurn = false;
    if (!mounted) return;
    // Άνοιξε διάλογος στο καρέ που μεσολάβησε: ξανά στην ουρά.
    if (MainScreenAnnouncements.isHeld) {
      _requestTurn();
      return;
    }
    final due = _readDueNow();
    if (due.isEmpty) return;
    runBackgroundTask(_maybeShow(due));
  }

  Future<void> _maybeShow(List<TaskNotification> notifications) async {
    if (_dialogOpen || notifications.isEmpty) return;
    if (!mounted) return;
    // Η απάντηση του χρήστη γράφεται και ανακοινώνεται ακόμη κι αν ο
    // ακροατής ξαναχτιστεί στο μεταξύ, π.χ. σε αλλαγή βάσης (`FlowAnchor`).
    final container = ProviderScope.containerOf(context, listen: false);

    _dialogOpen = true;
    try {
      final result = await showTaskNotificationsDialog(
        context,
        notifications: notifications,
      );
      if (result == null) {
        // Έκλεισε χωρίς απάντηση: τίποτα δεν σβήνεται, αλλά ούτε ξαναρωτά
        // αμέσως. Η επόμενη εκκίνηση θα τις ξαναδείξει.
        _shownWithoutAnswer.addAll(notifications.map((n) => n.id));
        return;
      }

      // Σβήνει ΟΛΕΣ, και τις κρυμμένες πίσω από το «και Ν ακόμη»: το «Εντάξει»
      // σημαίνει «τα είδα». Πρώτα η διαγραφή και μετά η πλοήγηση — αλλιώς μια
      // αλλαγή οθόνης θα μπορούσε να αφήσει τη διαγραφή στη μέση.
      try {
        final operatorId = CurrentOperator.active?.id;
        if (operatorId != null) {
          await container
              .read(taskNotificationsRepositoryProvider)
              .clearFor(operatorId);
          container.invalidate(taskNotificationsProvider);
        } else {
          // Χωρίς αναγνωρισμένο χρήστη δεν υπάρχει ουρά να αδειάσει — αλλά ο
          // άνθρωπος απάντησε, και ο διάλογος δεν επιτρέπεται να ξαναπεταχτεί.
          _shownWithoutAnswer.addAll(notifications.map((n) => n.id));
        }

        if (result.silenceFuture) {
          await SettingsService().windowUi.setNotifyTaskHandovers(false);
          container.invalidate(notifyTaskHandoversProvider);
        }
      } catch (e, st) {
        // Ο άνθρωπος απάντησε: ο διάλογος δεν ξαναπετάγεται αμέσως, και του
        // λέμε ότι η απάντηση δεν κρατήθηκε — θα τις ξαναδεί στην επόμενη
        // εκκίνηση.
        _shownWithoutAnswer.addAll(notifications.map((n) => n.id));
        CrashLogService.instanceOrNull?.logError(e, st, fatal: false);
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(
                'Αποτυχία αποθήκευσης της απάντησης στις ειδοποιήσεις: '
                '${humanizeUserFacingError(e)}',
              ),
            ),
          );
        }
        return;
      }

      if (!result.openTasks || !mounted) return;
      await openTaskFromNotifications(context, ref, notifications);
    } finally {
      _dialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Και τα τρία με `watch` και όχι `listen`: όταν η κλήση τελειώσει ή η
    // ρύθμιση ξανανοίξει, το build ξανατρέχει και η κρατημένη ειδοποίηση
    // εμφανίζεται — χωρίς να χρειάζεται νέα εγγραφή στη βάση για αφορμή.
    final onCall = ref.watch(callEntryHasActiveCallProvider);
    final enabled = ref.watch(notifyTaskHandoversProvider).value ?? true;
    final pending =
        ref.watch(taskNotificationsProvider).value ??
        const <TaskNotification>[];

    // Ό,τι δείχτηκε και δεν απαντήθηκε δεν ξαναρωτά σε αυτή τη συνεδρία.
    final due = _dueNow(onCall: onCall, enabled: enabled, pending: pending);
    if (due.isNotEmpty) _requestTurn();

    return const SizedBox.shrink();
  }
}
