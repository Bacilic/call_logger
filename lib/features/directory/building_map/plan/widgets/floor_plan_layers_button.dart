import 'package:flutter/material.dart';

import '../../../../../core/models/floor_plan_object_kind.dart';
import '../../../../../core/models/floor_plan_placement.dart';
import '../floor_plan_layers.dart';
import 'floor_plan_symbol_painter.dart';

/// Το κουμπί «Στρώσεις»: ένα κουτάκι για υπαλλήλους, τηλέφωνα, εξοπλισμό
/// του Καταλόγου και κάθε είδος αντικειμένου, συν «όλα» / «κανένα» — μόνο
/// για όσα υπάρχουν στον όροφο ([present]). Το μενού μένει ανοιχτό όσο
/// αλλάζετε κουτάκια.
class FloorPlanLayersButton extends StatelessWidget {
  const FloorPlanLayersButton({
    super.key,
    required this.kinds,
    required this.present,
    required this.hidden,
    required this.onChanged,
  });

  final List<FloorPlanObjectKind> kinds;

  /// Οι στρώσεις με σύμβολο στον όροφο ([floorPlanPresentLayers]).
  final Set<String> present;
  final Set<String> hidden;
  final ValueChanged<Set<String>> onChanged;

  void _toggle(String layer, bool visible) {
    final next = {...hidden};
    if (visible) {
      next.remove(layer);
    } else {
      next.add(layer);
    }
    onChanged(next);
  }

  Widget _check(String layer, String label, Widget icon) => CheckboxMenuButton(
    closeOnActivate: false,
    value: !hidden.contains(layer),
    onChanged: (v) => _toggle(layer, v ?? false),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [icon, const SizedBox(width: 8), Text(label)],
    ),
  );

  @override
  Widget build(BuildContext context) {
    const catalog = [
      (FloorPlanPlacementType.user, 'Υπάλληλοι', FloorPlanSymbol.person),
      (FloorPlanPlacementType.phone, 'Τηλέφωνα', FloorPlanSymbol.phone),
      (
        FloorPlanPlacementType.equipment,
        'Εξοπλισμός Καταλόγου',
        FloorPlanSymbol.computer,
      ),
    ];
    final shownCatalog = [
      for (final c in catalog)
        if (present.contains(floorPlanPlacementLayer(c.$1))) c,
    ];
    final sortedKinds = [
      for (final k in kinds)
        if (present.contains(floorPlanKindLayer(k.id))) k,
    ]..sort((a, b) => a.name.compareTo(b.name));
    // Ό,τι είναι κρυμμένο σε άλλον όροφο δεν αφορά αυτό το μενού.
    final hiddenHere = hidden.intersection(present);
    return MenuAnchor(
      menuChildren: [
        if (present.isEmpty)
          const MenuItemButton(
            child: Text(
              'Προσθέστε αντικείμενα για να μπορείτε να τα φιλτράρετε',
            ),
          ),
        for (final (type, label, symbol) in shownCatalog)
          _check(
            floorPlanPlacementLayer(type),
            label,
            FloorPlanSymbolIcon(symbol, size: 20),
          ),
        if (shownCatalog.isNotEmpty && sortedKinds.isNotEmpty)
          const Divider(height: 8),
        for (final kind in sortedKinds)
          _check(
            floorPlanKindLayer(kind.id),
            kind.name,
            FloorPlanSymbolIcon(kind.symbol, size: 20),
          ),
        if (present.isNotEmpty) ...[
          const Divider(height: 8),
          MenuItemButton(
            closeOnActivate: false,
            onPressed: hiddenHere.isEmpty
                ? null
                : () => onChanged(hidden.difference(present)),
            child: const Text('Όλα'),
          ),
          MenuItemButton(
            closeOnActivate: false,
            onPressed: () => onChanged({...hidden, ...present}),
            child: const Text('Κανένα'),
          ),
        ],
      ],
      builder: (context, controller, _) => IconButton(
        tooltip: hiddenHere.isEmpty
            ? 'Στρώσεις'
            : 'Στρώσεις (κάποιες κρυμμένες)',
        isSelected: hiddenHere.isNotEmpty,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.layers_outlined),
      ),
    );
  }
}
