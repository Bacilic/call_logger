import 'task.dart';

/// Πότε μια εκκρεμότητα θεωρείται «κοντά στη λήξη» — προσωπική επιλογή.
enum TaskDueSoonThreshold {
  today('today', 'Λήγει Σήμερα'),
  twoHours('two_hours', 'Τελευταίες 2 Ώρες'),
  oneHour('one_hour', 'Τελευταία 1 Ώρα');

  const TaskDueSoonThreshold(this.storageKey, this.label);

  final String storageKey;
  final String label;

  /// Η υπόδειξη της επιλογής στις ρυθμίσεις: από πότε αλλάζει η κάρτα.
  String get hint => switch (this) {
    today =>
      'Η κάρτα αλλάζει χρώμα από την αρχή της ημέρας λήξης και γράφει '
          '«Λήγει σήμερα»',
    twoHours =>
      'Η κάρτα αλλάζει χρώμα 2 ώρες πριν από τη λήξη και γράφει '
          '«Λήγει σύντομα»',
    oneHour =>
      'Η κάρτα αλλάζει χρώμα 1 ώρα πριν από τη λήξη και γράφει '
          '«Λήγει σύντομα»',
  };

  static TaskDueSoonThreshold fromStorage(String? key) => values.firstWhere(
    (v) => v.storageKey == key,
    orElse: () => TaskDueSoonThreshold.today,
  );

  /// Λήγει η [due] αρκετά κοντά στο [now]; Ρωτιέται μόνο για λήξη που δεν έχει
  /// περάσει.
  bool includes(DateTime now, DateTime due) => switch (this) {
    today =>
      due.year == now.year && due.month == now.month && due.day == now.day,
    twoHours => due.difference(now) < const Duration(hours: 2),
    oneHour => due.difference(now) < const Duration(hours: 1),
  };
}

/// Τι λέει η προθεσμία μιας εκκρεμότητας **τώρα**.
///
/// **Μοναδικό σημείο κρίσης** για το χρώμα και το σήμα της κάρτας. Η σειρά
/// είναι ο κανόνας: η κλειστή δεν έχει πια προθεσμία να χάσει, και μια αναβολή
/// δεν κρύβει ποτέ καθυστέρηση ή λήξη που πλησιάζει.
enum TaskDueState {
  closed,
  overdue,
  dueSoon,
  snoozed,
  onTime;

  /// `null` όταν η λήξη δεν διαβάζεται: χωρίς προθεσμία δεν υπάρχει κρίση.
  static TaskDueState? of(
    Task task, {
    required DateTime now,
    required TaskDueSoonThreshold threshold,
  }) {
    final status = TaskStatusX.fromString(task.status);
    if (status == TaskStatus.closed) return closed;
    final due = task.dueDateTime;
    if (due == null) return null;
    if (due.isBefore(now)) return overdue;
    if (threshold.includes(now, due)) return dueSoon;
    if (status == TaskStatus.snoozed) return snoozed;
    return onTime;
  }

  /// Η λέξη του σήματος. Το [due] χρειάζεται μόνο στην καθυστέρηση.
  String labelFor({
    required DateTime now,
    required DateTime? due,
    required TaskDueSoonThreshold threshold,
  }) => switch (this) {
    closed => 'Ολοκληρώθηκε',
    overdue =>
      due == null ? 'Καθυστέρηση' : 'Καθυστέρηση ${_elapsed(due, now)}',
    dueSoon =>
      threshold == TaskDueSoonThreshold.today
          ? 'Λήγει σήμερα'
          : 'Λήγει σύντομα',
    snoozed => 'Αναβλήθηκε',
    onTime => 'Εμπρόθεσμη',
  };

  /// Πόσο έχει περάσει, σε **μία** μονάδα και σε γενική («2 ημερών»). Πάνω από 24 ώρες μετρούν οι
  /// ημερολογιακές μέρες, όχι τα 24ωρα: η μέρα της αλλαγής ώρας δεν έχει 24.
  static String _elapsed(DateTime due, DateTime now) {
    final diff = now.difference(due);
    if (diff.inMinutes < 60) {
      final minutes = diff.inMinutes < 1 ? 1 : diff.inMinutes;
      return minutes == 1 ? '1 λεπτού' : '$minutes λεπτών';
    }
    if (diff.inHours < 24) {
      return diff.inHours == 1 ? '1 ώρας' : '${diff.inHours} ωρών';
    }
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(due.year, due.month, due.day)).inDays;
    return days <= 1 ? '1 ημέρας' : '$days ημερών';
  }
}
