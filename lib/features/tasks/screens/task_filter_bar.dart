import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/widgets/calendar_range_picker.dart';
import '../../../core/widgets/app_asset_image.dart';
import '../models/task.dart';
import '../models/task_filter.dart';
import '../../../core/models/owner_filter.dart';
import '../../../core/widgets/owner_filter_chip.dart';
import '../providers/task_owner_filter_provider.dart';
import '../providers/task_category_filter_provider.dart';
import '../widgets/task_category_filter_chip.dart';
import '../widgets/tasks_refresh_button.dart';
import '../providers/tasks_provider.dart';
import '../widgets/task_analytics_bottom_sheet.dart';
import '../../../core/widgets/modal_route_tracker.dart';
import '../../../core/utils/mixed_script_search_warning.dart';

/// Μπάρα αναζήτησης και φίλτρων: κείμενο (debounce 300ms), status chips, εύρος ημερομηνιών.
class TaskFilterBar extends ConsumerStatefulWidget {
  const TaskFilterBar({super.key, this.filtersEnabled = true});

  /// Όταν false, απενεργοποιούνται αναζήτηση, chips, ημερολόγιο, στατιστικά, ταξινόμηση.
  final bool filtersEnabled;

  @override
  ConsumerState<TaskFilterBar> createState() => _TaskFilterBarState();
}

class _TaskFilterBarState extends ConsumerState<TaskFilterBar> {
  static const Duration _debounceDuration = Duration(milliseconds: 300);

  final TextEditingController _searchController = TextEditingController();
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    final filter = ref.read(taskFilterProvider);
    _searchController.text = filter.searchQuery;
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _debounceTimer?.cancel();
    _searchController.clear();
    ref
        .read(taskFilterProvider.notifier)
        .update((s) => s.copyWith(searchQuery: ''));
  }

  void _onSearchChanged(String value) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounceDuration, () {
      ref
          .read(taskFilterProvider.notifier)
          .update((s) => s.copyWith(searchQuery: value.trim()));
    });
  }

  void _toggleStatus(TaskStatus status) {
    ref.read(taskFilterProvider.notifier).update((s) {
      final list = List<TaskStatus>.from(s.statuses);
      if (list.contains(status)) {
        list.remove(status);
      } else {
        list.add(status);
      }
      return s.copyWith(statuses: list);
    });
  }

  Future<void> _pickDateRange() async {
    final filter = ref.read(taskFilterProvider);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initialStart = filter.startDate ?? today;
    final initialEnd = filter.endDate ?? today;
    final result = await showCalendarRangePickerDialog(
      context,
      initialValue: DateTimeRange(start: initialStart, end: initialEnd),
    );
    if (!mounted || result == null) return;
    if (result.wasCleared) {
      _clearDateRange();
      return;
    }
    final range = result.range;
    if (range == null) return;
    ref
        .read(taskFilterProvider.notifier)
        .update((s) => s.copyWith(startDate: range.start, endDate: range.end));
  }

  void _clearDateRange() {
    ref
        .read(taskFilterProvider.notifier)
        .update((s) => s.copyWith(clearDateRange: true));
  }

  /// Αποφυγή «Build scheduled during frame» όταν η ενημέρωση Riverpod γίνεται
  /// ενώ κλείνει overlay (π.χ. PopupMenuButton μετά την επιλογή ταξινόμησης).
  void _deferProviderUpdate(VoidCallback fn) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      fn();
    });
  }

  Widget _statusChipLabel(
    TaskStatus status,
    AsyncValue<Map<TaskStatus, int>> countsAsync,
    TaskFilter filter,
  ) {
    final count = countsAsync.value?[status];
    var showCount =
        count != null &&
        count > 0 &&
        !countsAsync.isLoading &&
        !countsAsync.hasError;
    // Μεγάλα πλήθη «ολοκληρωμένων» μόνο όταν το chip είναι ενεργό ή «Εμφάνιση όλων».
    if (status == TaskStatus.closed &&
        !filter.statuses.contains(TaskStatus.closed) &&
        !filter.allFiltersOff) {
      showCount = false;
    }
    final label = status.filterChipLabelEl;
    if (!showCount) {
      return Text(label);
    }
    return Text('$label ($count)');
  }

  /// Η επιλογή σε αιτιατική, για την υπόδειξη «Ταξινόμηση κατά …».
  String _sortOptionAccusative(TaskSortOption option) => switch (option) {
    TaskSortOption.createdAt => 'Δημιουργία',
    TaskSortOption.dueAt => 'Λήξη',
    TaskSortOption.priority => 'Προτεραιότητα',
    TaskSortOption.department => 'Τμήμα',
    TaskSortOption.user => 'Καλούντα',
    TaskSortOption.equipment => 'Εξοπλισμό',
  };

  String _getSortOptionLabel(TaskSortOption option) {
    switch (option) {
      case TaskSortOption.createdAt:
        return 'Δημιουργία';
      case TaskSortOption.dueAt:
        return 'Λήξη';
      case TaskSortOption.priority:
        return 'Προτεραιότητα';
      case TaskSortOption.department:
        return 'Τμήμα';
      case TaskSortOption.user:
        return 'Καλών';
      case TaskSortOption.equipment:
        return 'Εξοπλισμός';
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(taskFilterProvider);
    final countsAsync = ref.watch(taskStatusCountsProvider);
    final theme = Theme.of(context);
    final filtersEnabled = widget.filtersEnabled;
    final hasDateRange = filter.startDate != null || filter.endDate != null;
    final allFiltersOff = filter.allFiltersOff;
    String dateRangeLabel = '';
    if (filter.startDate != null && filter.endDate != null) {
      dateRangeLabel =
          '${DateFormat('dd/MM').format(filter.startDate!)} – ${DateFormat('dd/MM').format(filter.endDate!)}';
    } else if (filter.startDate != null) {
      dateRangeLabel = 'Από ${DateFormat('dd/MM').format(filter.startDate!)}';
    } else if (filter.endDate != null) {
      dateRangeLabel = 'Έως ${DateFormat('dd/MM').format(filter.endDate!)}';
    }

    return Material(
      elevation: 0,
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _searchController,
                    builder: (context, value, _) {
                      return TextField(
                        controller: _searchController,
                        enabled: filtersEnabled,
                        onChanged: filtersEnabled ? _onSearchChanged : null,
                        decoration: InputDecoration(
                          hintText: 'Αναζήτηση τίτλου ή περιγραφής',
                          errorText: mixedScriptSearchWarning(value.text),
                          errorMaxLines: 2,
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: value.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Καθαρισμός αναζήτησης',
                                  icon: const Icon(Icons.clear),
                                  onPressed: filtersEnabled
                                      ? _clearSearch
                                      : null,
                                ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: filtersEnabled ? _pickDateRange : null,
                  tooltip: 'Εύρος ημερομηνιών',
                  icon: const Icon(Icons.date_range),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  onPressed: filtersEnabled
                      ? () {
                          showModalBottomSheet<void>(
                            context: context,
                            // Μόνο δείχνει στοιχεία: το κλείσιμο της εφαρμογής δεν ρωτά.
                            routeSettings: readOnlyRouteSettings,
                            isScrollControlled: true,
                            useSafeArea: true,
                            backgroundColor: Colors.transparent,
                            constraints: const BoxConstraints(maxWidth: 1200),
                            builder: (_) => const FractionallySizedBox(
                              heightFactor: 0.96,
                              widthFactor: 1,
                              child: TaskAnalyticsBottomSheet(),
                            ),
                          );
                        }
                      : null,
                  tooltip: 'Στατιστικά εκκρεμοτήτων',
                  icon: const Icon(Icons.analytics_outlined),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      FilterChip(
                        label: _statusChipLabel(
                          TaskStatus.open,
                          countsAsync,
                          filter,
                        ),
                        selected: filter.statuses.contains(TaskStatus.open),
                        onSelected: filtersEnabled
                            ? (_) => _toggleStatus(TaskStatus.open)
                            : null,
                      ),
                      FilterChip(
                        label: _statusChipLabel(
                          TaskStatus.snoozed,
                          countsAsync,
                          filter,
                        ),
                        selected: filter.statuses.contains(TaskStatus.snoozed),
                        onSelected: filtersEnabled
                            ? (_) => _toggleStatus(TaskStatus.snoozed)
                            : null,
                      ),
                      FilterChip(
                        label: _statusChipLabel(
                          TaskStatus.closed,
                          countsAsync,
                          filter,
                        ),
                        selected: filter.statuses.contains(TaskStatus.closed),
                        onSelected: filtersEnabled
                            ? (_) => _toggleStatus(TaskStatus.closed)
                            : null,
                      ),
                      if (allFiltersOff)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Text(
                            'Εμφάνιση Όλων',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: Colors.grey[600]),
                          ),
                        ),
                      if (hasDateRange) ...[
                        const SizedBox(width: 8),
                        ActionChip(
                          avatar: const Icon(Icons.calendar_today, size: 18),
                          label: Text(dateRangeLabel),
                          onPressed: filtersEnabled ? _pickDateRange : null,
                        ),
                        IconButton(
                          tooltip: 'Καθαρισμός ημερομηνιών',
                          icon: AppAssetImage(
                            assetPath: 'assets/ic_calendar_broom_clear.png',
                            width: 22,
                            height: 22,
                            fallbackIcon: Icons.event_busy,
                          ),
                          onPressed: filtersEnabled ? _clearDateRange : null,
                        ),
                      ],
                      const SizedBox(width: 8),
                      if (filtersEnabled)
                        PopupMenuButton<TaskSortOption>(
                          tooltip:
                              'Ταξινόμηση κατά ${_sortOptionAccusative(filter.sortBy)}',
                          onSelected: (value) {
                            _deferProviderUpdate(() {
                              ref
                                  .read(taskFilterProvider.notifier)
                                  .update((s) => s.copyWith(sortBy: value));
                            });
                          },
                          itemBuilder: (context) => TaskSortOption.values
                              .map(
                                (o) => PopupMenuItem<TaskSortOption>(
                                  value: o,
                                  child: Text(_getSortOptionLabel(o)),
                                ),
                              )
                              .toList(),
                          child: Chip(
                            avatar: const Icon(Icons.sort, size: 18),
                            label: Text(_getSortOptionLabel(filter.sortBy)),
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                          ),
                        )
                      else
                        FilterChip(
                          avatar: const Icon(Icons.sort, size: 18),
                          label: Text(_getSortOptionLabel(filter.sortBy)),
                          selected: false,
                          onSelected: null,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                        ),
                      IconButton.filledTonal(
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        padding: EdgeInsets.zero,
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        tooltip: filter.sortAscending
                            ? 'Αύξουσα ταξινόμηση'
                            : 'Φθίνουσα ταξινόμηση',
                        onPressed: filtersEnabled
                            ? () {
                                _deferProviderUpdate(() {
                                  ref
                                      .read(taskFilterProvider.notifier)
                                      .update(
                                        (s) => s.copyWith(
                                          sortAscending: !s.sortAscending,
                                        ),
                                      );
                                });
                              }
                            : null,
                        icon: Icon(
                          filter.sortAscending
                              ? Icons.arrow_upward
                              : Icons.arrow_downward,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _buildCategoryFilter(),
                const SizedBox(width: 8),
                _buildOwnerFilter(context),
                const TasksRefreshButton(),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Το φίλτρο κατηγορίας, δίπλα στο «ποιανού».
  Widget _buildCategoryFilter() {
    final options = ref.watch(taskCategoryOptionsProvider).value;
    return TaskCategoryFilterChip(
      categories: options?.categories ?? const [],
      hasUncategorized: options?.hasUncategorized ?? false,
      current: ref.watch(taskFilterProvider.select((f) => f.category)),
      onChanged: (value) => ref
          .read(taskFilterProvider.notifier)
          .update((s) => s.copyWith(category: value)),
    );
  }

  /// Το φίλτρο «ποιανού εκκρεμότητες», δεξιά στη γραμμή των chips — το κοινό
  /// chip του [OwnerFilterChip], με τις επιλογές των εκκρεμοτήτων.
  Widget _buildOwnerFilter(BuildContext context) {
    return OwnerFilterChip(
      tooltip: 'Σε ποιον χρήστη ανήκουν οι εκκρεμότητες',
      options: ref.watch(taskOwnerOptionsProvider).value ?? const [],
      current: ref.watch(taskOwnerFilterProvider).value ?? OwnerFilter.everyone,
      onSelected: (value) {
        _deferProviderUpdate(() {
          ref.read(taskOwnerFilterProvider.notifier).select(value);
        });
      },
    );
  }
}
