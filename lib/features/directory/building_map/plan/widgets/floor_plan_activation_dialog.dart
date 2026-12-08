import 'package:flutter/material.dart';

import '../../../../../core/models/floor_plan_element.dart';
import '../../../models/department_model.dart';

/// Τα τμήματα που ο Κατάλογος βάζει σε έναν όροφο αλλά δεν έχουν ακόμη χώρο
/// στον νέο χάρτη του, χωρισμένα κατά το αν φαίνονταν στον παλιό.
class FloorPlanActivationGaps {
  const FloorPlanActivationGaps({required this.missing, required this.hidden});

  /// Ορατά τμήματα χωρίς χώρο — θα έλειπαν μετά την ενεργοποίηση.
  final List<DepartmentModel> missing;

  /// Τμήματα με «Απόκρυψη από τον χάρτη» χωρίς χώρο. Δεν φαίνονταν ούτε πριν,
  /// άρα δεν είναι απώλεια — αναφέρονται χωριστά, γιατί στον νέο χάρτη η
  /// απόκρυψη δεν ισχύει.
  final List<DepartmentModel> hidden;
}

/// Ό,τι δεν έχει χώρο στον νέο χάρτη του ορόφου [floorId].
FloorPlanActivationGaps floorPlanActivationGaps({
  required int floorId,
  required Iterable<DepartmentModel> departments,
  required Iterable<FloorPlanElement> elements,
}) {
  final drawn = {
    for (final e in elements)
      if (e.kind == FloorPlanElementKind.room) e.departmentId,
  };
  final missing = <DepartmentModel>[];
  final hidden = <DepartmentModel>[];
  for (final d in departments) {
    if (d.floorId != floorId || drawn.contains(d.id)) continue;
    (d.isHiddenOnMap ? hidden : missing).add(d);
  }
  return FloorPlanActivationGaps(missing: missing, hidden: hidden);
}

/// Επιβεβαίωση της «Ενεργοποίησης νέου χάρτη». `true` μόνο με ρητό «ναι».
Future<bool> confirmFloorPlanActivation(
  BuildContext context, {
  required String floorLabel,
  required FloorPlanActivationGaps gaps,
}) async {
  final missing = gaps.missing;
  final hidden = gaps.hidden;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return AlertDialog(
        title: Text('Ενεργοποίηση νέου χάρτη — $floorLabel'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Από τη στιγμή της ενεργοποίησης όλοι οι σταθμοί βλέπουν τον '
                'νέο χάρτη, και στον μικρό χάρτη των κλήσεων.',
              ),
              const SizedBox(height: 12),
              Text(
                'Τα κουτάκια των τμημάτων και η εικόνα κάτοψης του ορόφου '
                'σβήνονται οριστικά. Το πατρόν μένει στη σχεδίαση.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
              const SizedBox(height: 16),
              if (missing.isEmpty)
                Text(
                  hidden.isEmpty
                      ? 'Όλα τα τμήματα του ορόφου έχουν χώρο.'
                      : 'Όλα τα ορατά τμήματα του ορόφου έχουν χώρο.',
                )
              else ...[
                Text(
                  'Χωρίς χώρο ακόμη — θα έλειπαν από τον νέο χάρτη '
                  '(${missing.length}):',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                _DepartmentNameList(departments: missing),
              ],
              if (hidden.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Κρυμμένα από τον χάρτη, χωρίς χώρο (${hidden.length}):',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Δεν φαίνονταν ούτε πριν. Στον νέο χάρτη η απόκρυψη δεν '
                  'ισχύει: αν τους σχεδιάσετε χώρο, θα φαίνονται.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                _DepartmentNameList(departments: hidden, muted: true),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Άκυρο'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ενεργοποίηση'),
          ),
        ],
      );
    },
  );
  return ok == true;
}

/// Λίστα ονομάτων τμημάτων με ταβάνι ύψους, ώστε ένας όροφος με πολλά να μη
/// σπρώχνει τα κουμπιά έξω από την οθόνη.
class _DepartmentNameList extends StatefulWidget {
  const _DepartmentNameList({required this.departments, this.muted = false});

  final List<DepartmentModel> departments;
  final bool muted;

  @override
  State<_DepartmentNameList> createState() => _DepartmentNameListState();
}

class _DepartmentNameListState extends State<_DepartmentNameList> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final departments = widget.departments;
    final color = widget.muted
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : null;
    // Η μπάρα φαίνεται πάντα: χωρίς αυτήν, λίστα που δεν χωρά μοιάζει
    // ολόκληρη και ο αριθμός της επικεφαλίδας φαίνεται λάθος.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 220),
      child: Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        child: ListView(
          controller: _scroll,
          shrinkWrap: true,
          children: [
            for (final d in departments)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text('• ${d.name}', style: TextStyle(color: color)),
              ),
          ],
        ),
      ),
    );
  }
}
