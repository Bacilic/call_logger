import 'task.dart';
import '../../../core/models/owner_filter.dart';

/// Κριτήριο ταξινόμησης λίστας εκκρεμοτήτων (αντιστοιχεί σε στήλη SQLite).
enum TaskSortOption { createdAt, dueAt, priority, department, user, equipment }

/// Φίλτρο κατηγορίας: μία ή περισσότερες κατηγορίες, και προαιρετικά όσες
/// δεν έχουν κατηγορία. Τίποτα επιλεγμένο = όλες.
class TaskCategoryFilter {
  const TaskCategoryFilter({this.ids = const {}, this.uncategorized = false});

  static const TaskCategoryFilter all = TaskCategoryFilter();

  final Set<int> ids;

  /// Περιλαμβάνει και τις εκκρεμότητες χωρίς κατηγορία.
  final bool uncategorized;

  bool get isAll => ids.isEmpty && !uncategorized;

  /// Η ίδια επιλογή με την κατηγορία [id] αναποδογυρισμένη.
  TaskCategoryFilter toggled(int id) => TaskCategoryFilter(
    ids: ids.contains(id) ? ({...ids}..remove(id)) : {...ids, id},
    uncategorized: uncategorized,
  );

  TaskCategoryFilter toggledUncategorized() =>
      TaskCategoryFilter(ids: ids, uncategorized: !uncategorized);

  @override
  bool operator ==(Object other) =>
      other is TaskCategoryFilter &&
      other.uncategorized == uncategorized &&
      other.ids.length == ids.length &&
      other.ids.containsAll(ids);

  @override
  int get hashCode => Object.hash(uncategorized, Object.hashAllUnordered(ids));
}

/// Κριτήρια φιλτραρίσματος για λίστα εκκρεμοτήτων.
class TaskFilter {
  const TaskFilter({
    this.searchQuery = '',
    List<TaskStatus>? statuses,
    this.startDate,
    this.endDate,
    this.sortBy = TaskSortOption.createdAt,
    this.sortAscending = false,
    this.owner = OwnerFilter.everyone,
    this.category = TaskCategoryFilter.all,
  }) : statuses = statuses ?? const [TaskStatus.open, TaskStatus.snoozed];

  final String searchQuery;
  final List<TaskStatus> statuses;
  final DateTime? startDate;
  final DateTime? endDate;
  final TaskSortOption sortBy;
  final bool sortAscending;

  /// Ποιανού εκκρεμότητες δείχνει η λίστα — ξεχωριστό φίλτρο, ποτέ μέσα στην
  /// αναζήτηση κειμένου.
  final OwnerFilter owner;

  /// Ποιες κατηγορίες δείχνει η λίστα — φίλτρο, ποτέ λέξη της αναζήτησης.
  final TaskCategoryFilter category;

  /// True όταν δεν είναι επιλεγμένο κανένα status chip.
  bool get allFiltersOff => statuses.isEmpty;

  /// Προεπιλογή: κείμενο κενό, statuses open + snoozed, χωρίς ημερομηνίες.
  factory TaskFilter.initial() => TaskFilter(
    searchQuery: '',
    statuses: const [TaskStatus.open, TaskStatus.snoozed],
  );

  TaskFilter copyWith({
    String? searchQuery,
    List<TaskStatus>? statuses,
    DateTime? startDate,
    DateTime? endDate,
    TaskSortOption? sortBy,
    bool? sortAscending,
    OwnerFilter? owner,
    TaskCategoryFilter? category,
    bool clearDateRange = false,
  }) {
    return TaskFilter(
      searchQuery: searchQuery ?? this.searchQuery,
      statuses: statuses ?? this.statuses,
      startDate: clearDateRange ? null : (startDate ?? this.startDate),
      endDate: clearDateRange ? null : (endDate ?? this.endDate),
      sortBy: sortBy ?? this.sortBy,
      sortAscending: sortAscending ?? this.sortAscending,
      owner: owner ?? this.owner,
      category: category ?? this.category,
    );
  }
}
