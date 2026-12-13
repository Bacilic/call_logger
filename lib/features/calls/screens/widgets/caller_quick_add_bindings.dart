import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/user_similarity_finder.dart';
import '../../../directory/models/department_model.dart';
import '../../../directory/screens/widgets/similar_department_suggestion_dialog.dart';
import '../../../directory/screens/widgets/similar_users_dialog.dart';
import '../../controllers/caller_quick_add_controller.dart';
import '../../models/user_model.dart';
import '../../provider/call_header_provider.dart';
import 'quick_add_undo_snackbar.dart';
import '../../provider/smart_entity_selector_state.dart'
    show OrphanQuickAddResult;

/// Η «υλική» πλευρά της γρήγορης καταχώρησης: διάλογοι και snackbars.
///
/// Κάθε ερώτηση επιστρέφει ασφαλή προεπιλογή όταν το UI έχει φύγει από τη σκηνή,
/// ώστε ο controller να μη χρειάζεται να γνωρίζει τίποτα για `mounted`.
class CallerQuickAddDialogPrompts implements CallerQuickAddPrompts {
  const CallerQuickAddDialogPrompts({
    required this.context,
    required this.messenger,
    required this.headerNotifier,
  });

  final BuildContext context;

  /// Μόνο για την προσφορά αναίρεσης: το «τι γεννήθηκε» ζει στον notifier, και
  /// η απόφαση «θα φανεί κουμπί;» είναι του UI — ο controller δεν τη γνωρίζει.
  ///
  /// Κρατιέται **ο ίδιος ο notifier**, όχι το `ref` που τον δίνει: η ανακοίνωση
  /// φτάνει μετά από διαλόγους και εγγραφές στη βάση, οπότε η κεφαλίδα μπορεί να
  /// έχει ξηλωθεί — και τότε κάθε `ref.read` πετάει. Ο notifier ζει όσο η εφαρμογή
  /// και διαβάζεται μια φορά στην κατασκευή, όπως και ο [messenger].
  final CallHeaderNotifier headerNotifier;

  /// Κρατιέται ΠΡΙΝ από τους διαλόγους: μετά το κλείσιμό τους το context μπορεί
  /// να μην φτάνει πια σε ScaffoldMessenger.
  final ScaffoldMessengerState messenger;

  @override
  Future<bool> confirmSharedAssetOnConflict(String message) async {
    if (!context.mounted) return false;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Σύγκρουση Δεδομένων'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Ακύρωση'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ναι, Προσθήκη'),
          ),
        ],
      ),
    );
    return approved ?? false;
  }

  @override
  Future<bool?> confirmPrimaryDepartmentChange({
    required String callerName,
    required String currentDepartmentName,
    required String newDepartmentName,
  }) async {
    if (!context.mounted) return null;
    final name = callerName.trim();
    // Το όνομα μένει στην ονομαστική· το άρθρο κρατά και τα δύο γένη, γιατί
    // ο κατάλογος δεν ξέρει το φύλο του υπαλλήλου.
    final who = name.isEmpty ? 'Ο υπάλληλος' : 'Ο/Η $name';
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Αλλαγή Κύριου Τμήματος'),
        content: Text(
          '$who ανήκει στο τμήμα «$currentDepartmentName». '
          'Θέλεις να μεταφερθεί στο τμήμα «$newDepartmentName»;',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Όχι'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ναι'),
          ),
        ],
      ),
    );
    // Κλικ έξω ή Esc: `null` — ακύρωση, ΟΧΙ «Όχι».
    return approved;
  }

  @override
  Future<SimilarUsersDialogResult?> resolveSimilarCallers(
    List<UserSimilarityMatch> matches, {
    required String typedDisplayName,
    required String typedDepartmentName,
  }) async {
    if (!context.mounted) return const SimilarUsersDialogResult.cancelled();
    final result = await showDialog<SimilarUsersDialogResult>(
      context: context,
      barrierDismissible: true,
      builder: (_) => SimilarUsersDialog(
        matches: matches,
        allowPickExisting: true,
        typedDisplayName: typedDisplayName,
        typedDepartmentName: typedDepartmentName,
      ),
    );
    return result ?? const SimilarUsersDialogResult.cancelled();
  }

  @override
  Future<SimilarDepartmentDialogResult?> resolveSimilarDepartments({
    required Iterable<DepartmentModel> departments,
    required String typedName,
  }) async {
    if (!context.mounted) {
      return const SimilarDepartmentDialogResult.cancelled();
    }
    return showSimilarDepartmentSuggestionIfNeeded(
      context: context,
      departments: departments,
      typedName: typedName,
    );
  }

  @override
  void announce(String message) {
    final notifier = headerNotifier;
    if (!notifier.hasQuickAddUndoOffer) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    // Το snackbar με ενέργειες δεν κλείνει μόνο του σε κάθε πλατφόρμα: η
    // διάρκεια δηλώνεται ρητά ώστε η προσφορά να μη μείνει για πάντα στην
    // οθόνη ούτε να φύγει πριν προλάβει ο χρήστης να τη δει.
    messenger.showSnackBar(
      SnackBar(
        content: QuickAddUndoSnackBarContent(
          message: message,
          onUndo: () async {
            final summary = await notifier.undoLastQuickAdd();
            if (summary == null) return;
            messenger.hideCurrentSnackBar();
            // Αποτυχημένη αναίρεση δεν σβήνει τίποτα και κρατά την προσφορά:
            // το μήνυμα ξαναβγαίνει με το κουμπί «Αναίρεση».
            announce(summary);
          },
          onDismiss: messenger.hideCurrentSnackBar,
        ),
        duration: kQuickAddUndoSnackBarDuration,
      ),
    );
  }
}

/// Σύνδεση των ενεργειών του controller με τον notifier της κεφαλίδας κλήσης.
class CallHeaderQuickAddActions implements CallerQuickAddActions {
  const CallHeaderQuickAddActions({
    required this.headerNotifier,
    required this.context,
  });

  /// Ο notifier της κεφαλίδας, διαβασμένος μια φορά στην κατασκευή.
  ///
  /// Η ροή της γρήγορης καταχώρησης περνά από πολλούς διαλόγους· μετά από
  /// καθέναν η κεφαλίδα μπορεί να έχει ξηλωθεί, οπότε κάθε νέα ανάγνωση
  /// από το `ref` θα πετούσε. Ο notifier ζει όσο η εφαρμογή — δεν χρειάζεται
  /// να ξαναζητηθεί.
  final CallHeaderNotifier headerNotifier;

  /// Το ίδιο context που δίνει και τους διαλόγους — ο notifier εμφανίζει δικούς
  /// του διαλόγους (συγκρούσεις τηλεφώνου) κατά τη συσχέτιση.
  final BuildContext context;

  @override
  CallHeaderState get header => headerNotifier.selectorState;

  @override
  Future<OrphanQuickAddResult?> quickAddOrphan({bool forceShared = false}) {
    return headerNotifier.quickAddOrphanToDepartment(
      forceSharedOnConflict: forceShared,
    );
  }

  @override
  void selectExistingCaller(UserModel user) => headerNotifier.setCaller(user);

  @override
  void useExistingDepartment(String departmentName) =>
      headerNotifier.updateDepartmentText(departmentName);

  @override
  Future<String?> associate({required bool updatePrimaryDepartment}) {
    return headerNotifier.associateCurrentIfNeeded(
      updatePrimaryDepartment: updatePrimaryDepartment,
      context: context.mounted ? context : null,
    );
  }
}

/// Έτοιμος controller για την κεφαλίδα κλήσης, με UI δεσμεύσεις.
CallerQuickAddController buildCallerQuickAddController({
  required WidgetRef ref,
  required BuildContext context,
  required ScaffoldMessengerState messenger,
}) {
  // Μία ανάγνωση του `ref`, εδώ και τώρα: από εκεί και πέρα η ροή κρατά τον
  // ίδιο τον notifier, όπως κρατά και τον messenger.
  final headerNotifier = ref.read(callHeaderProvider.notifier);
  return CallerQuickAddController(
    actions: CallHeaderQuickAddActions(
      headerNotifier: headerNotifier,
      context: context,
    ),
    prompts: CallerQuickAddDialogPrompts(
      context: context,
      messenger: messenger,
      headerNotifier: headerNotifier,
    ),
  );
}
