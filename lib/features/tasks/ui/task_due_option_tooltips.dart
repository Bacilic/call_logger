import 'package:flutter/material.dart';

String _formatHm(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Κείμενα υπόδειξης (Tooltip) για τις επιλογές προεπιλεγμένης ή γρήγορης λήξης.
abstract final class TaskDueOptionTooltips {
  static String formatHm(TimeOfDay t) => _formatHm(t);

  /// Η ετικέτα της επιλογής `kDayEnd`, ίδια όπου εμφανίζεται.
  static const String withinHoursLabel = '+1 ώρα εντός ωρών';

  /// +1 ώρα — νέα εκκρεμότητα ή αναβολή (ίδιος υπολογισμός).
  static String plusOneHour() =>
      'Η λήξη ορίζεται μία ώρα μετά τη στιγμή δημιουργίας ή αναβολής της '
      'εκκρεμότητας.';

  /// [withinHoursLabel] — [start] = νωρίτερη, [end] = αργότερη ώρα προθεσμίας.
  static String withinSchedule(TimeOfDay start, TimeOfDay end) {
    final a = _formatHm(start);
    final b = _formatHm(end);
    return 'Μία ώρα μετά, μετρημένη μόνο από $a έως $b, Δευτέρα έως '
        'Παρασκευή. Ό,τι περισσεύει συνεχίζει την επόμενη εργάσιμη από τις $a.';
  }

  /// Επόμενη εργάσιμη στη νωρίτερη ώρα προθεσμίας.
  static String nextBusiness(TimeOfDay start) {
    final a = _formatHm(start);
    return 'Η λήξη ορίζεται για την επόμενη εργάσιμη ημέρα στις $a.';
  }
}
