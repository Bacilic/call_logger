import 'package:flutter/material.dart';

import '../utils/history_entity_display_utils.dart';

/// Γραμμή κάτω από τα πεδία μιας φόρμας επεξεργασίας: ποια συνδεδεμένα
/// στοιχεία έχουν διαγραφεί από τον Κατάλογο — πλάγια + «(διαγραμμένο)», η ίδια
/// σύμβαση με το Ιστορικό και την κάρτα εκκρεμότητας.
///
/// Δεν πιάνει χώρο όταν δεν υπάρχει τίποτα να πει.
class DeletedCatalogLinksLine extends StatelessWidget {
  const DeletedCatalogLinksLine({required this.texts, super.key});

  /// Τα κείμενα των διαγραμμένων στοιχείων, όπως φαίνονται στα πεδία.
  final List<String> texts;

  @override
  Widget build(BuildContext context) {
    if (texts.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text.rich(
        TextSpan(
          style: style,
          children: [
            const TextSpan(text: 'Έχουν διαγραφεί από τον Κατάλογο: '),
            for (final (i, text) in texts.indexed) ...[
              if (i > 0) const TextSpan(text: ' · '),
              TextSpan(
                text: historyDeletedDisplayLabel(
                  text,
                  isDeleted: true,
                  deletedSuffix: kCatalogEntityDeletedSuffix,
                ),
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
