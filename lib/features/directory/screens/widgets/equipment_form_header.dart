import 'package:flutter/material.dart';

/// Η κεφαλίδα του διαλόγου εξοπλισμού: χρωματιστό πλακίδιο με το εικονίδιο,
/// ο τίτλος, και το «×» δεξιά.
///
/// Το «×» δεν αποφασίζει μόνο του τι γίνεται με τις αλλαγές: καλεί το
/// [onClose], που ο διάλογος δένει στον ίδιο έλεγχο «μη αποθηκευμένες
/// αλλαγές» με το Esc (απόφαση Διευθυντή 19/11/2026).
class EquipmentFormHeader extends StatelessWidget {
  const EquipmentFormHeader({
    super.key,
    required this.title,
    required this.onClose,
  });

  final String title;

  /// `null` = το «×» είναι ανενεργό (π.χ. όσο γράφεται η αποθήκευση).
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      color: cs.primary.withValues(alpha: 0.08),
      padding: const EdgeInsets.fromLTRB(22, 14, 14, 14),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: cs.primary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.desktop_windows_outlined,
              color: cs.onPrimary,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: 'Κλείσιμο',
            onPressed: onClose,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}
