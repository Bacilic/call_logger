import 'package:flutter/material.dart';

import '../../../../../core/widgets/compact_tooltip.dart';
import '../floor_plan_geometry.dart';
import '../services/floor_plan_drawing_preferences.dart';

/// Το γρανάζι «Ρυθμίσεις χάρτη»: οι προσωπικές ρυθμίσεις της σχεδίασης. Το
/// μενού μένει ανοιχτό όσο αλλάζετε κουτάκια.
class FloorPlanDrawingSettingsButton extends StatelessWidget {
  const FloorPlanDrawingSettingsButton({
    super.key,
    required this.aids,
    required this.onChanged,
    required this.maxLengthMeters,
    required this.onMaxLengthChanged,
    required this.minDoorWidthCm,
    required this.onMinDoorWidthChanged,
    required this.layersPerFloor,
    required this.onLayersPerFloorChanged,
  });

  /// Οι κρυμμένες στρώσεις χωριστά σε κάθε όροφο, αντί για όλους μαζί.
  final bool layersPerFloor;
  final ValueChanged<bool> onLayersPerFloorChanged;

  final FloorPlanDrawingAids aids;
  final ValueChanged<FloorPlanDrawingAids> onChanged;

  /// Το ανώτατο μήκος τοίχου/επίπλου, σε μέτρα.
  final double maxLengthMeters;
  final ValueChanged<double> onMaxLengthChanged;

  /// Το ελάχιστο πλάτος πόρτας, σε εκατοστά.
  final double minDoorWidthCm;
  final ValueChanged<double> onMinDoorWidthChanged;

  Future<void> _editMinDoorWidth(BuildContext context) async {
    final cm = await showDialog<double>(
      context: context,
      builder: (_) => _MinDoorWidthDialog(initial: minDoorWidthCm),
    );
    if (cm != null) onMinDoorWidthChanged(cm);
  }

  Future<void> _editMaxLength(BuildContext context) async {
    final meters = await showDialog<double>(
      context: context,
      builder: (_) => _MaxLengthDialog(initial: maxLengthMeters),
    );
    if (meters != null) onMaxLengthChanged(meters);
  }

  Widget _check({
    required String label,
    required String hint,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) => CompactTooltip(
    message: hint,
    child: CheckboxMenuButton(
      closeOnActivate: false,
      value: value,
      onChanged: (v) => onChanged(v ?? false),
      child: Text(label),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      menuChildren: [
        _check(
          label: 'Γραμμές-οδηγοί',
          hint:
              'Μοβ διακεκομμένες γραμμές στην προέκταση ή στην κάθετη από '
              'την άκρη ενός τοίχου· το σημείο κουμπώνει πάνω τους.',
          value: aids.guides,
          onChanged: (v) => onChanged(aids.copyWith(guides: v)),
        ),
        _check(
          label: 'Μοίρες τομής',
          hint:
              'Η γωνία ενός τοίχου με όσους συναντά, όσο τον σχεδιάζετε ή '
              'όταν είναι επιλεγμένος.',
          value: aids.angles,
          onChanged: (v) => onChanged(aids.copyWith(angles: v)),
        ),
        _check(
          label: 'Στρώσεις ανά όροφο',
          hint:
              'Ό,τι κρύβετε από τις «Στρώσεις» κρύβεται μόνο στον όροφο '
              'όπου το κρύψατε. Κλειστό: ισχύει σε όλους τους ορόφους. Κάθε '
              'όροφος ξεκινά από ό,τι είναι ήδη κρυμμένο.',
          value: layersPerFloor,
          onChanged: onLayersPerFloorChanged,
        ),
        const Divider(height: 1),
        CompactTooltip(
          message:
              'Τοίχος ή έπιπλο μακρύτερο από αυτό ζητά επιβεβαίωση — π.χ. '
              'όταν γράφτηκε «420» αντί για «4,20».',
          child: MenuItemButton(
            onPressed: () => _editMaxLength(context),
            child: Text(
              'Ανώτατο μήκος τοίχου/επίπλου: '
              '${formatCmAsMeters(maxLengthMeters * 100)}',
            ),
          ),
        ),
        CompactTooltip(
          message:
              'Πόρτα μικρότερη από αυτό μεγαλώνει ως εκεί όταν τη σχεδιάζετε '
              'ή της αλλάζετε μέγεθος — εκτός αν δεν χωρά ανάμεσα στους '
              'τοίχους. Οι πόρτες που υπάρχουν ήδη δεν αλλάζουν.',
          child: MenuItemButton(
            onPressed: () => _editMinDoorWidth(context),
            child: Text(
              'Ελάχιστο πλάτος πόρτας: ${_formatCm(minDoorWidthCm)} εκ.',
            ),
          ),
        ),
      ],
      builder: (context, controller, _) => IconButton(
        tooltip: 'Ρυθμίσεις χάρτη',
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.settings_outlined),
      ),
    );
  }
}

/// Ζητά το ανώτατο μήκος τοίχου/επίπλου σε μέτρα· `null` όταν ακυρωθεί.
class _MaxLengthDialog extends StatefulWidget {
  const _MaxLengthDialog({required this.initial});

  final double initial;

  @override
  State<_MaxLengthDialog> createState() => _MaxLengthDialogState();
}

class _MaxLengthDialogState extends State<_MaxLengthDialog> {
  late final _text = TextEditingController(
    text: formatCmAsMeters(widget.initial * 100).replaceAll(' μ.', ''),
  );
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final cm = parseMetersToCm(_text.text);
    if (cm == null) {
      setState(() => _error = 'Γράψτε μήκος σε μέτρα, π.χ. 150.');
      return;
    }
    Navigator.of(context).pop(cm / 100);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ανώτατο μήκος τοίχου/επίπλου'),
      content: TextField(
        controller: _text,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Μέτρα',
          helperText:
              'Πάνω από αυτό, ο τοίχος ή το έπιπλο ζητά επιβεβαίωση. '
              'Προεπιλογή: '
              '${formatCmAsMeters(kFloorPlanDefaultMaxLengthMeters * 100)}',
          helperMaxLines: 2,
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Ακύρωση'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Αποθήκευση')),
      ],
    );
  }
}

/// Εκατοστά για προβολή: «90», «92,5».
String _formatCm(double cm) => cm == cm.roundToDouble()
    ? '${cm.round()}'
    : cm.toStringAsFixed(1).replaceAll('.', ',');

/// Ζητά το ελάχιστο πλάτος πόρτας σε εκατοστά· `null` όταν ακυρωθεί.
class _MinDoorWidthDialog extends StatefulWidget {
  const _MinDoorWidthDialog({required this.initial});

  final double initial;

  @override
  State<_MinDoorWidthDialog> createState() => _MinDoorWidthDialogState();
}

class _MinDoorWidthDialogState extends State<_MinDoorWidthDialog> {
  late final _text = TextEditingController(text: _formatCm(widget.initial));
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = parseMinDoorWidthCm(_text.text);
    final cm = parsed.cm;
    if (cm == null) {
      setState(() => _error = parsed.error);
      return;
    }
    Navigator.of(context).pop(cm);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ελάχιστο πλάτος πόρτας'),
      content: TextField(
        controller: _text,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Εκατοστά',
          helperText:
              'Από ${kFloorPlanMinDoorWidthLowestCm.round()} έως '
              '${kFloorPlanMinDoorWidthHighestCm.round()} εκ. Προεπιλογή: '
              '${kFloorPlanDefaultMinDoorWidthCm.round()} εκ.',
          helperMaxLines: 2,
          errorText: _error,
          errorMaxLines: 2,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Ακύρωση'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Αποθήκευση')),
      ],
    );
  }
}
