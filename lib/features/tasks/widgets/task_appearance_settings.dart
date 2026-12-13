import 'package:flutter/material.dart';

import '../models/task_color_palette.dart';
import '../models/task_due_state.dart';

/// Οι προσωπικές επιλογές εμφάνισης στις Ρυθμίσεις εκκρεμοτήτων: παλέτα, και
/// πότε μια εκκρεμότητα φαίνεται «κοντά στη λήξη».
class TaskAppearanceSettings extends StatelessWidget {
  const TaskAppearanceSettings({
    super.key,
    required this.palette,
    required this.dueSoon,
    required this.onPaletteChanged,
    required this.onDueSoonChanged,
  });

  final TaskColorPalette palette;
  final TaskDueSoonThreshold dueSoon;
  final ValueChanged<TaskColorPalette> onPaletteChanged;
  final ValueChanged<TaskDueSoonThreshold> onDueSoonChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Χρώματα Εκκρεμοτήτων', style: theme.textTheme.titleMedium),
        RadioGroup<TaskColorPalette>(
          groupValue: palette,
          onChanged: (value) {
            if (value != null) onPaletteChanged(value);
          },
          child: Column(
            children: [
              for (final option in TaskColorPalette.values)
                RadioListTile<TaskColorPalette>(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: option,
                  title: Text(option.label, style: theme.textTheme.bodyLarge),
                  secondary: _PaletteSwatch(palette: option),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text('Κοντά στη Λήξη', style: theme.textTheme.titleMedium),
            const SizedBox(width: 6),
            _StateSwatch(palette: palette, state: TaskDueState.dueSoon),
          ],
        ),
        const SizedBox(height: 8),
        if (palette == TaskColorPalette.classic)
          Text(
            'Με την παλέτα «${TaskColorPalette.classic.label}» η κάρτα αλλάζει '
            'χρώμα την τελευταία ώρα πριν από τη λήξη',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in TaskDueSoonThreshold.values)
                ChoiceChip(
                  label: Text(option.label),
                  tooltip: option.hint,
                  selected: option == dueSoon,
                  onSelected: (_) => onDueSoonChanged(option),
                ),
            ],
          ),
      ],
    );
  }
}

/// Δείγμα: καθυστερεί, κοντά στη λήξη, εμπρόθεσμη, αναβλήθηκε.
class _PaletteSwatch extends StatelessWidget {
  const _PaletteSwatch({required this.palette});

  final TaskColorPalette palette;

  static const _states = [
    TaskDueState.overdue,
    TaskDueState.dueSoon,
    TaskDueState.onTime,
    TaskDueState.snoozed,
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final state in _states)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: _StateSwatch(palette: palette, state: state),
          ),
      ],
    );
  }
}

/// Το χρώμα μιας κατάστασης σε μία παλέτα.
class _StateSwatch extends StatelessWidget {
  const _StateSwatch({required this.palette, required this.state});

  final TaskColorPalette palette;
  final TaskDueState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final classic = switch (state) {
      TaskDueState.overdue => scheme.errorContainer,
      TaskDueState.dueSoon => scheme.primaryContainer,
      TaskDueState.snoozed => scheme.tertiaryContainer,
      TaskDueState.onTime || TaskDueState.closed => scheme.surfaceContainerLow,
    };
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: palette.colorsFor(state)?.bar ?? classic,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: scheme.outlineVariant),
      ),
    );
  }
}
