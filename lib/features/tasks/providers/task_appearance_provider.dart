import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/settings_service.dart';
import '../models/task_color_palette.dart';
import '../models/task_due_state.dart';

/// Παλέτα και όριο «κοντά στη λήξη» του συνδεδεμένου χρήστη. Invalidate μετά
/// από τις Ρυθμίσεις Εκκρεμοτήτων και την αλλαγή χρήστη.
final taskAppearanceProvider = FutureProvider<TaskAppearance>((ref) async {
  final ui = SettingsService().windowUi;
  return TaskAppearance(
    palette: TaskColorPalette.fromStorage(await ui.getTaskColorPalette()),
    dueSoon: TaskDueSoonThreshold.fromStorage(
      await ui.getTaskDueSoonThreshold(),
    ),
  );
});
