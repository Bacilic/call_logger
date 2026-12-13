import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'task_service_provider.dart';
import 'tasks_provider.dart';

/// Οι επιλογές του φίλτρου κατηγορίας: όσες κατηγορίες έχουν εκκρεμότητες,
/// και αν υπάρχουν εκκρεμότητες χωρίς κατηγορία.
///
/// Ξαναχτίζεται όταν αλλάζουν οι εκκρεμότητες: η πρώτη εκκρεμότητα μιας νέας
/// κατηγορίας πρέπει να φανεί στο φίλτρο χωρίς επανεκκίνηση.
final taskCategoryOptionsProvider =
    FutureProvider.autoDispose<
      ({List<({int id, String name})> categories, bool hasUncategorized})
    >((ref) async {
      ref.watch(tasksProvider);
      final service = ref.read(taskServiceProvider);
      return (
        categories: await service.getTaskCategoryOptions(),
        hasUncategorized: await service.hasUncategorizedTasks(),
      );
    });
