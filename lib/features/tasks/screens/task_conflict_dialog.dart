import 'package:flutter/material.dart';

import '../../../core/errors/task_stale_exception.dart';
import '../../../core/widgets/stale_write_conflict_dialog.dart';
import '../services/task_conflict_summary.dart';

/// Η απόφαση του χρήστη μπροστά σε διένεξη.
enum TaskConflictChoice {
  /// Ακύρωση της αποθήκευσης — η οθόνη δείχνει τη φρέσκια εικόνα.
  takeFresh,

  /// Η δική μου εικόνα γράφεται από πάνω, εν γνώσει μου.
  overwrite,
}

/// Ρωτά τον χρήστη τι να γίνει όταν κάποιος άλλος πρόλαβε.
///
/// Δεν αποφασίζει τίποτα μόνος του: το «γράψε από πάνω» είναι θεμιτή επιλογή
/// (η βάρδια που λύνει το πρόβλημα πρέπει να μπορεί να κλείσει), αρκεί ο
/// άνθρωπος να βλέπει **τι** σβήνει πριν το επιλέξει.
///
/// Επιστρέφει `null` όταν ο διάλογος κλείσει χωρίς επιλογή — ισοδύναμο με
/// ακύρωση, ώστε το κατά λάθος Escape να μη σβήνει ξένη δουλειά.
Future<TaskConflictChoice?> showTaskConflictDialog(
  BuildContext context,
  TaskStaleException conflict, {
  DateTime? now,
}) async {
  final summary = TaskConflictSummary.of(
    attempted: conflict.attempted,
    fresh: conflict.fresh,
    changedBy: conflict.changedBy,
    changedAt: conflict.changedAt,
    now: now,
  );
  final overwrite = await showStaleWriteConflictDialog(
    context,
    headline: summary.headline,
    warning: summary.overwriteWarning,
    changedFields: <String>[summary.currentStateLine],
    changedFieldsCaption: 'Πώς είναι τώρα:',
    extra: _freshSolutionBlock(context, summary.freshSolution),
    takeTheirsLabel: 'Ακύρωσε την αλλαγή μου',
  );
  if (overwrite == null) return null;
  return overwrite
      ? TaskConflictChoice.overwrite
      : TaskConflictChoice.takeFresh;
}

/// Ρωτά πριν διαγραφεί εκκρεμότητα που άλλος άλλαξε στο μεταξύ (π.χ. την
/// έκλεισε με λύση). Επιστρέφει `true` μόνο για «Διάγραψέ την ούτως ή άλλως»·
/// το κλείσιμο του διαλόγου χωρίς επιλογή δεν διαγράφει τίποτα.
Future<bool> showTaskDeleteConflictDialog(
  BuildContext context,
  TaskStaleException conflict, {
  DateTime? now,
}) async {
  final summary = TaskConflictSummary.of(
    attempted: conflict.attempted,
    fresh: conflict.fresh,
    changedBy: conflict.changedBy,
    changedAt: conflict.changedAt,
    now: now,
  );
  final delete = await showStaleWriteConflictDialog(
    context,
    headline: summary.headline,
    warning: TaskConflictSummary.deleteWarning(conflict.fresh),
    changedFields: <String>[summary.currentStateLine],
    changedFieldsCaption: 'Πώς είναι τώρα:',
    extra: _freshSolutionBlock(context, summary.freshSolution),
    keepMineLabel: 'Διάγραψέ την ούτως ή άλλως',
    takeTheirsLabel: 'Μη τη διαγράψεις',
  );
  return delete == true;
}

/// Η λύση που γράφτηκε στο μεταξύ, ώστε ο χρήστης να βλέπει τι διακυβεύεται.
Widget? _freshSolutionBlock(BuildContext context, String? solution) {
  if (solution == null) return null;
  final theme = Theme.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Η λύση που είναι καταγεγραμμένη τώρα:',
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 4),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: SelectableText(solution, style: theme.textTheme.bodyMedium),
      ),
    ],
  );
}
