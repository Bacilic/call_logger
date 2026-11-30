import 'package:flutter/material.dart';

import 'task_due_state.dart';

/// Τα τρία χρώματα μιας κατάστασης προθεσμίας πάνω στην κάρτα.
class TaskDueColors {
  const TaskDueColors({
    required this.bar,
    required this.background,
    required this.label,
  });

  /// Η λωρίδα αριστερά.
  final Color bar;

  /// Το φόντο της κάρτας.
  final Color background;

  /// Το κείμενο και το εικονίδιο του σήματος.
  final Color label;
}

/// Η χρωματική παλέτα των εκκρεμοτήτων — προσωπική επιλογή κάθε χρήστη.
///
/// Στις τρεις νέες το χρώμα λέει **μόνο** προθεσμία, και ποτέ μόνο του: το
/// συνοδεύουν λέξη και εικονίδιο. Μετρημένες: λωρίδα προς φόντο τουλάχιστον
/// 3:1, κείμενο σήματος προς φόντο τουλάχιστον 6,5:1. Αν αλλάξει τιμή,
/// ξαναμέτρησέ την — και για δυσκολία κόκκινου-πράσινου στη δεύτερη.
enum TaskColorPalette {
  trafficLight('traffic_light', 'Φανάρι'),
  colorBlindSafe('color_blind_safe', 'Αχρωματοψία'),
  subtle('subtle', 'Διακριτική'),

  /// Τα χρώματα πριν από τις παλέτες, για όσους τα έχουν συνηθίσει.
  classic('classic', 'Ουδέτερη');

  const TaskColorPalette(this.storageKey, this.label);

  final String storageKey;
  final String label;

  static TaskColorPalette fromStorage(String? key) => values.firstWhere(
    (v) => v.storageKey == key,
    orElse: () => TaskColorPalette.trafficLight,
  );

  /// Τα χρώματα της κατάστασης· `null` στη «Ουδέτερη», που δεν έχει λωρίδα
  /// ούτε σήμα προθεσμίας.
  TaskDueColors? colorsFor(TaskDueState state) => switch (this) {
    trafficLight => _trafficLight[state],
    colorBlindSafe => _colorBlindSafe[state],
    subtle => _subtle[state],
    classic => null,
  };

  static const _closed = TaskDueColors(
    bar: Color(0xFF8A8A8A),
    background: Color(0xFFF3F3F3),
    label: Color(0xFF555555),
  );

  static const _trafficLight = {
    TaskDueState.overdue: TaskDueColors(
      bar: Color(0xFFB71C1C),
      background: Color(0xFFFDE7E7),
      label: Color(0xFFA31515),
    ),
    TaskDueState.dueSoon: TaskDueColors(
      bar: Color(0xFFC87800),
      background: Color(0xFFFFF3D6),
      label: Color(0xFF7A4A00),
    ),
    TaskDueState.onTime: TaskDueColors(
      bar: Color(0xFF2E7D32),
      background: Color(0xFFE7F4E8),
      label: Color(0xFF1B5E20),
    ),
    TaskDueState.snoozed: TaskDueColors(
      bar: Color(0xFF5560C4),
      background: Color(0xFFECEEFA),
      label: Color(0xFF36439B),
    ),
    TaskDueState.closed: _closed,
  };

  static const _colorBlindSafe = {
    TaskDueState.overdue: TaskDueColors(
      bar: Color(0xFF8F2A00),
      background: Color(0xFFFBE6DA),
      label: Color(0xFF8A2B00),
    ),
    TaskDueState.dueSoon: TaskDueColors(
      bar: Color(0xFFB58600),
      background: Color(0xFFFFF6CC),
      label: Color(0xFF6B5000),
    ),
    TaskDueState.onTime: TaskDueColors(
      bar: Color(0xFF0072B2),
      background: Color(0xFFE0F0FA),
      label: Color(0xFF00507D),
    ),
    TaskDueState.snoozed: TaskDueColors(
      bar: Color(0xFFA8327F),
      background: Color(0xFFFAE6F3),
      label: Color(0xFF82205F),
    ),
    TaskDueState.closed: _closed,
  };

  static const _subtle = {
    TaskDueState.overdue: TaskDueColors(
      bar: Color(0xFFB3261E),
      background: Color(0xFFFCEBEA),
      label: Color(0xFF8C1D18),
    ),
    TaskDueState.dueSoon: TaskDueColors(
      bar: Color(0xFFC77700),
      background: Color(0xFFFFF5E0),
      label: Color(0xFF7A4A00),
    ),
    TaskDueState.onTime: TaskDueColors(
      bar: Color(0xFF8A8F98),
      background: Color(0xFFFFFFFF),
      label: Color(0xFF4A4F57),
    ),
    TaskDueState.snoozed: TaskDueColors(
      bar: Color(0xFF7E8FA6),
      background: Color(0xFFF3F5F8),
      label: Color(0xFF455468),
    ),
    TaskDueState.closed: _closed,
  };
}

/// Ό,τι ορίζει ο χρήστης για την εμφάνιση των εκκρεμοτήτων του.
class TaskAppearance {
  const TaskAppearance({
    this.palette = TaskColorPalette.trafficLight,
    this.dueSoon = TaskDueSoonThreshold.today,
  });

  final TaskColorPalette palette;
  final TaskDueSoonThreshold dueSoon;

  /// Το όριο που ισχύει όντως: η «Ουδέτερη» κρατά τη μία ώρα που είχε πάντα.
  TaskDueSoonThreshold get effectiveDueSoon =>
      palette == TaskColorPalette.classic
      ? TaskDueSoonThreshold.oneHour
      : dueSoon;
}
