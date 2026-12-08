import 'package:flutter/material.dart';

import '../services/lansweeper_inventory_hints.dart';

/// Η υπόδειξη του Lansweeper κάτω από ένα πεδίο: μία γραμμή κειμένου και,
/// όταν υπάρχει τιμή να γραφτεί, το κουμπί «Συμπλήρωση». Δεν εμποδίζει τίποτα.
class LansweeperFieldHintLine extends StatelessWidget {
  const LansweeperFieldHintLine({
    super.key,
    required this.hint,
    required this.onFill,
  });

  final LansweeperFieldHint? hint;

  /// Γράφει την τιμή στο πεδίο. Καλείται μόνο αν η υπόδειξη έχει τιμή.
  final ValueChanged<String> onFill;

  @override
  Widget build(BuildContext context) {
    final hint = this.hint;
    if (hint == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final color = theme.colorScheme.tertiary;
    final fillValue = hint.fillValue;
    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.info_outline, size: 16, color: color),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              hint.message,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
          if (fillValue != null)
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => onFill(fillValue),
              child: const Text('Συμπλήρωση'),
            ),
        ],
      ),
    );
  }
}
