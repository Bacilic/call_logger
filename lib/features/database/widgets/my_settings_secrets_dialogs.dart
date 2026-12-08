import 'package:flutter/material.dart';

import '../../operators/services/profile_settings_export.dart';

/// Ρωτά, πριν από το «Αντίγραφο των ρυθμίσεών μου», αν θα μπουν και τα
/// προσωπικά μυστικά του χρήστη.
///
/// Επιστρέφει `true`/`false` για την επιλογή, ή `null` όταν ο χρήστης ακύρωσε.
/// Ο διακόπτης ξεκινά **κλειστός**: μια βιαστική αποθήκευση δεν βγάζει ποτέ
/// κλειδί έξω από τη βάση.
Future<bool?> askIncludeSecretsInExport(
  BuildContext context, {
  required List<String> labels,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _IncludeSecretsDialog(labels: labels),
  );
}

class _IncludeSecretsDialog extends StatefulWidget {
  const _IncludeSecretsDialog({required this.labels});

  final List<String> labels;

  @override
  State<_IncludeSecretsDialog> createState() => _IncludeSecretsDialogState();
}

class _IncludeSecretsDialogState extends State<_IncludeSecretsDialog> {
  bool _include = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Αντίγραφο των ρυθμίσεών μου'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _include,
              onChanged: (value) => setState(() => _include = value),
              title: Text('Να συμπεριληφθεί: ${widget.labels.join(', ')}'),
            ),
            const SizedBox(height: 4),
            Text(
              'Όποιος έχει αυτό το αρχείο και την εφαρμογή μπορεί να '
              'χρησιμοποιήσει τα κλειδιά σας. Φυλάξτε το όπως έναν κωδικό. '
              'Αν το αρχείο προορίζεται για συνάδελφο, αφήστε τον διακόπτη '
              'κλειστό.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Ακύρωση'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_include),
          child: const Text('Συνέχεια'),
        ),
      ],
    );
  }
}

/// Ρωτά, κατά την «Επαναφορά ρυθμίσεων», αν θα μπουν στο προφίλ τα μυστικά
/// που περιέχει το αρχείο. Κλείσιμο του παραθύρου χωρίς απάντηση = «όχι».
Future<bool> askRestoreSecrets(
  BuildContext context,
  ProfileSecretsOffer offer,
) async {
  final owner = offer.ownerName.trim();
  final whose = owner.isEmpty ? '' : ' του χρήστη «$owner»';
  final answer = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Το αρχείο περιέχει κλειδιά'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Text(
          'Το αντίγραφο περιέχει: ${offer.labels.join(', ')}$whose.\n\n'
          'Να μπει και στο δικό σας προφίλ; Αν δεν είναι δικά σας, θα '
          'χρησιμοποιείτε τα κλειδιά εκείνου, και ό,τι χρεώνεται σε αυτά. '
          'Οι υπόλοιπες ρυθμίσεις επανέρχονται ούτως ή άλλως.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Όχι, μόνο οι ρυθμίσεις'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Ναι, να μπει'),
        ),
      ],
    ),
  );
  return answer ?? false;
}
