import 'package:flutter/material.dart';

import '../models/task_filter.dart';

/// Το φίλτρο κατηγορίας των Εκκρεμοτήτων — μενού πάνω σε chip, με **πολλές
/// επιλογές μαζί** (απόφαση Διευθυντή 09/12/2026): το μενού μένει ανοιχτό
/// όσο τσεκάρετε, ώστε «Medico και Nexus» να θέλει δύο κλικ, όχι δύο ανοίγματα.
///
/// Χωρίς καμία κατηγορία στις εκκρεμότητες το chip δεν εμφανίζεται: φίλτρο
/// που δεν μπορεί να στενέψει τίποτα είναι θόρυβος.
class TaskCategoryFilterChip extends StatelessWidget {
  const TaskCategoryFilterChip({
    super.key,
    required this.categories,
    required this.hasUncategorized,
    required this.current,
    required this.onChanged,
  });

  final List<({int id, String name})> categories;
  final bool hasUncategorized;
  final TaskCategoryFilter current;
  final ValueChanged<TaskCategoryFilter> onChanged;

  static const String uncategorizedLabel = 'Χωρίς Κατηγορία';

  /// Τι γράφει το chip: «Όλες οι κατηγορίες», ένα όνομα, ή «Medico +2».
  String get label {
    if (current.isAll) return 'Όλες οι Κατηγορίες';
    final names = [
      for (final c in categories)
        if (current.ids.contains(c.id)) c.name,
      if (current.uncategorized) uncategorizedLabel,
    ];
    if (names.isEmpty) return 'Όλες οι Κατηγορίες';
    if (names.length == 1) return names.single;
    return '${names.first} +${names.length - 1}';
  }

  /// Όλες οι ετικέτες που μπορεί να γράψει το chip — το πλάτος του είναι της
  /// φαρδύτερης, ώστε να μη στενεύει όσο τσεκάρετε. Αλλιώς το μενού, που
  /// κρέμεται από την αριστερή του άκρη, πηδά πλάγια και ένα γρήγορο δεύτερο
  /// κλικ στην παλιά θέση πέφτει έξω και το κλείνει.
  List<String> get _possibleLabels {
    final extra = categories.length + (hasUncategorized ? 1 : 0) - 1;
    return [
      'Όλες οι Κατηγορίες',
      if (hasUncategorized) uncategorizedLabel,
      for (final c in categories) ...[
        c.name,
        if (extra > 0) '${c.name} +$extra',
      ],
    ];
  }

  /// Η ετικέτα, πάνω σε αόρατες όλες τις πιθανές: πιάνει πάντα το ίδιο
  /// πλάτος. Οι αόρατες είναι σκέτο κείμενο χωρίς σημασιολογία — ούτε ο
  /// αναγνώστης οθόνης ούτε τα τεστ τις βλέπουν.
  Widget _steadyLabel() => Builder(
    builder: (context) {
      final style = DefaultTextStyle.of(context).style;
      final scaler = MediaQuery.textScalerOf(context);
      return Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          for (final text in _possibleLabels)
            Visibility(
              visible: false,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: RichText(
                text: TextSpan(text: text, style: style),
                textScaler: scaler,
                maxLines: 1,
              ),
            ),
          Text(label),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();
    return MenuAnchor(
      menuChildren: [
        for (final c in categories)
          CheckboxMenuButton(
            closeOnActivate: false,
            value: current.ids.contains(c.id),
            onChanged: (_) => onChanged(current.toggled(c.id)),
            child: Text(c.name),
          ),
        if (hasUncategorized) ...[
          const Divider(height: 8),
          CheckboxMenuButton(
            closeOnActivate: false,
            value: current.uncategorized,
            onChanged: (_) => onChanged(current.toggledUncategorized()),
            child: const Text(uncategorizedLabel),
          ),
        ],
        const Divider(height: 8),
        MenuItemButton(
          onPressed: current.isAll
              ? null
              : () => onChanged(TaskCategoryFilter.all),
          child: const Text('Όλες οι Κατηγορίες'),
        ),
      ],
      builder: (context, controller, _) => Tooltip(
        message: 'Κατηγορία προβλήματος',
        child: InputChip(
          avatar: const Icon(Icons.label_outline, size: 18),
          label: _steadyLabel(),
          selected: !current.isAll,
          showCheckmark: false,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
        ),
      ),
    );
  }
}
