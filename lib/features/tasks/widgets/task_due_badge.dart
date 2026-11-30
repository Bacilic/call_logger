import 'package:flutter/material.dart';

import '../models/task.dart';
import '../models/task_color_palette.dart';
import '../models/task_due_state.dart';

/// Το σήμα προθεσμίας πάνω στην κάρτα: εικονίδιο και λέξη στο χρώμα της
/// κατάστασης.
///
/// Ποτέ μόνο χρώμα: όποιος δεν ξεχωρίζει το κόκκινο από το πράσινο διαβάζει
/// τη λέξη ή το σχήμα του εικονιδίου.
class TaskDueBadge extends StatelessWidget {
  const TaskDueBadge({
    super.key,
    required this.state,
    required this.label,
    required this.colors,
    this.wasSnoozed = false,
  });

  /// Το σήμα της [task] τη στιγμή [now]· `null` όταν η λήξη δεν διαβάζεται ή η
  /// παλέτα δεν έχει σήμα προθεσμίας.
  static TaskDueBadge? forTask(
    Task task, {
    required TaskAppearance appearance,
    required DateTime now,
  }) {
    final threshold = appearance.effectiveDueSoon;
    final state = TaskDueState.of(task, now: now, threshold: threshold);
    if (state == null) return null;
    final colors = appearance.palette.colorsFor(state);
    if (colors == null) return null;
    return TaskDueBadge(
      state: state,
      label: state.labelFor(
        now: now,
        due: task.dueDateTime,
        threshold: threshold,
      ),
      colors: colors,
      wasSnoozed:
          TaskStatusX.fromString(task.status) == TaskStatus.snoozed &&
          state != TaskDueState.snoozed,
    );
  }

  final TaskDueState state;
  final String label;
  final TaskDueColors colors;

  /// Είχε αναβληθεί, αλλά η κατάστασή της τώρα λέει κάτι πιο επείγον.
  final bool wasSnoozed;

  IconData get _icon => switch (state) {
    TaskDueState.closed => Icons.check,
    TaskDueState.overdue => Icons.warning_amber_rounded,
    TaskDueState.dueSoon => Icons.schedule,
    TaskDueState.snoozed => Icons.pause_circle_outline,
    TaskDueState.onTime => Icons.check_circle_outline,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (wasSnoozed) ...[
            Icon(
              Icons.pause_circle_outline,
              size: 16,
              color: colors.label,
              semanticLabel: 'Είχε αναβληθεί',
            ),
            const SizedBox(width: 6),
          ],
          Icon(_icon, size: 17, color: colors.label),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.label,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
