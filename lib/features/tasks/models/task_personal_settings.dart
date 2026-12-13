import 'task_color_palette.dart';
import 'task_due_state.dart';

/// Οι **προσωπικές** ρυθμίσεις του διαλόγου εκκρεμοτήτων — ισχύουν μόνο για
/// τον χρήστη που είναι συνδεδεμένος, σε αντίθεση με το ωράριο, τις αναβολές
/// και το αυτόματο κλείσιμο, που είναι κοινά για όλους τους συναδέλφους.
///
/// Ζουν σε πρόχειρο όπως και τα κοινά: τίποτα δεν γράφεται πριν από το
/// «Αποθήκευση», και η «Ακύρωση» τα αφήνει όπως ήταν.
class TaskPersonalSettings {
  const TaskPersonalSettings({
    required this.notifyHandovers,
    required this.showBadge,
    required this.printPreview,
    required this.palette,
    required this.dueSoon,
  });

  final bool notifyHandovers;
  final bool showBadge;
  final bool printPreview;
  final TaskColorPalette palette;
  final TaskDueSoonThreshold dueSoon;

  TaskPersonalSettings copyWith({
    bool? notifyHandovers,
    bool? showBadge,
    bool? printPreview,
    TaskColorPalette? palette,
    TaskDueSoonThreshold? dueSoon,
  }) {
    return TaskPersonalSettings(
      notifyHandovers: notifyHandovers ?? this.notifyHandovers,
      showBadge: showBadge ?? this.showBadge,
      printPreview: printPreview ?? this.printPreview,
      palette: palette ?? this.palette,
      dueSoon: dueSoon ?? this.dueSoon,
    );
  }

  /// Τι άλλαξε από το [initial], σε γλώσσα χρήστη — για την ερώτηση «θα
  /// χαθούν οι ακόλουθες αλλαγές» και για την ενεργοποίηση του «Αποθήκευση».
  List<String> changesFrom(TaskPersonalSettings initial) {
    String yesNo(bool v) => v ? 'Ναι' : 'Όχι';
    return [
      if (notifyHandovers != initial.notifyHandovers)
        'Ειδοποίηση όταν κάποιος επεξεργαστεί την εκκρεμότητά μου: '
            '${yesNo(initial.notifyHandovers)} -> ${yesNo(notifyHandovers)}',
      if (showBadge != initial.showBadge)
        'Εμφάνιση μετρητή στο μενού Εκκρεμοτήτων: '
            '${yesNo(initial.showBadge)} -> ${yesNo(showBadge)}',
      if (printPreview != initial.printPreview)
        'Προεπισκόπηση πριν την εκτύπωση εκκρεμότητας: '
            '${yesNo(initial.printPreview)} -> ${yesNo(printPreview)}',
      if (palette != initial.palette)
        'Χρώματα Εκκρεμοτήτων: ${initial.palette.label} → ${palette.label}',
      if (dueSoon != initial.dueSoon)
        'Κοντά στη Λήξη: ${initial.dueSoon.label} → ${dueSoon.label}',
    ];
  }
}
