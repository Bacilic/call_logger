import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart';

import '../../../../../core/models/floor_plan_object.dart';
import '../../../../../core/models/floor_plan_object_kind.dart';
import '../floor_plan_cabinet.dart';
import '../floor_plan_stack.dart';
import '../../../../../core/models/floor_plan_port.dart';
import '../../../../../core/utils/run_after_next_frame.dart';
import '../../../../../core/widgets/compact_tooltip.dart';
import '../services/floor_plan_cabinet_preferences.dart';
import 'floor_plan_port_facade.dart';
import 'floor_plan_symbol_painter.dart';

/// Το ύψος μιας θέσης U στην όψη της καμπίνας, σε pixel.
const double _kSlot = 24;

/// Οι ενέργειες της σχεδίασης πάνω στο περιεχόμενο της καμπίνας. Χωρίς
/// αυτές (προβολή) το πάνελ μόνο δείχνει.
class FloorPlanCabinetActions {
  const FloorPlanCabinetActions({
    required this.addableKinds,
    required this.onAdd,
    required this.onMove,
    required this.onEdit,
    required this.onTakeOut,
    required this.onDelete,
    required this.onSetUnits,
    this.onEditWrittenName,
    this.onPortTap,
    this.pendingPortId,
    this.onJoinStack,
    this.onLeaveStack,
    this.onSetStackUnit,
    this.onSetRackFromBottom,
  });

  /// Τα είδη που μπαίνουν σε καμπίνα, αλφαβητικά.
  final List<FloorPlanObjectKind> addableKinds;

  /// Νέο αντικείμενο του είδους [kindId] στο ελεύθερο U [u].
  final void Function(int kindId, int u) onAdd;
  final void Function(int objectId, int u) onMove;
  final void Function(int objectId) onEdit;
  final void Function(int objectId) onTakeOut;
  final void Function(int objectId) onDelete;
  final void Function(int units) onSetUnits;

  /// Αρίθμηση των U από κάτω (`true`) ή από πάνω.
  final void Function(bool fromBottom)? onSetRackFromBottom;

  /// Δεξί κλικ σε θύρα της πρόσοψης: «Γραμμένο όνομα…».
  final void Function(FloorPlanObject object, FloorPlanPort port)?
  onEditWrittenName;

  /// Κλικ σε θύρα της πρόσοψης: νέο καλώδιο ή αφαίρεση.
  final void Function(
    FloorPlanObject object,
    FloorPlanPort port,
    Offset globalPosition,
  )?
  onPortTap;

  /// Η θύρα απ' όπου ξεκίνησε το καλώδιο που φτιάχνεται τώρα.
  final int? pendingPortId;

  /// Stack: ένωση με άλλο switch, αποχώρηση, αλλαγή αριθμού μέλους.
  final void Function(int objectId, int otherId)? onJoinStack;
  final void Function(int objectId)? onLeaveStack;
  final void Function(int objectId, int unit)? onSetStackUnit;
}

/// Το πάνελ της καμπίνας: η **πιστή όψη** της, από το U1 (πάνω) ως το
/// τελευταίο U, με κάθε αντικείμενο στη θέση του και τα κενά U ανάμεσα.
///
/// Δύο ζώνες (απόφαση 30/10/2026): πάνω η όψη, που κυλά όταν δεν χωρά·
/// κάτω οι **προσόψεις των επιλεγμένων συσκευών**, που μένουν πάντα ορατές.
/// Κλικ σε συσκευή με θύρες τη σημειώνει ή την ξε-σημειώνει· η επιλογή
/// κάθε καμπίνας θυμάται ανά χρήστη, και από προεπιλογή είναι κενή. Η λωρίδα
/// ανάμεσα στις ζώνες σύρεται.
///
/// Στη σχεδίαση ([actions]): σύρσιμο σε άλλο U μετακινεί το αντικείμενο,
/// διπλό κλικ ανοίγει τα στοιχεία του, το μενού του αλλάζει ύψος, το βγάζει
/// από την καμπίνα ή το σβήνει. Νέο αντικείμενο μπαίνει με κλικ σε κενό U, ή
/// με «Προσθήκη», που προτείνει τα ελεύθερα U με πρώτο το πρώτο ελεύθερο.
/// Κατειλημμένο U δεν προτείνεται ποτέ.
class FloorPlanCabinetPanel extends StatefulWidget {
  const FloorPlanCabinetPanel({
    super.key,
    required this.title,
    required this.units,
    required this.contents,
    required this.kinds,
    required this.onClose,
    this.ports = const [],
    this.occupiedPortIds = const {},
    this.portAutoName,
    this.portDetail,
    this.backOccupied = const {},
    this.frontOccupied = const {},
    this.fiberPortIds = const {},
    this.revealDeviceId,
    this.revealPortId,
    this.where,
    this.actions,
    this.cabinetId,
    this.initialSelection = const {},
    this.facadeHeight = FloorPlanCabinetLayout.defaultFacadeHeight,
    this.onFacadeResize,
    this.onLayoutDone,
    this.onTitleDrag,
    this.rackFromBottom = false,
  });

  /// Το όνομα της καμπίνας· `null` όταν δεν έχει δοθεί ακόμη.
  final String? title;

  /// Πού βρίσκεται: χώρος ή τμήμα.
  final String? where;
  final int units;
  final List<FloorPlanObject> contents;
  final Map<int, FloorPlanObjectKind> kinds;
  final VoidCallback onClose;

  /// Οι θύρες του περιεχομένου (μπορεί και άλλων αντικειμένων — φιλτράρονται
  /// εδώ) και ποιες έχουν καλώδιο.
  final List<FloorPlanPort> ports;
  final Set<int> occupiedPortIds;

  /// Το αυτόματο όνομα μιας θύρας («RC6.F17»).
  final String Function(FloorPlanObject object, FloorPlanPort port)?
  portAutoName;

  /// Με τι συνδέεται μια θύρα, για την υπόδειξη της πρόσοψης.
  final String? Function(FloorPlanPort port)? portDetail;

  /// Οι δύο πλευρές των θυρών patch panel.
  final Set<int> backOccupied;
  final Set<int> frontOccupied;

  /// Θύρες με οπτική ίνα.
  final Set<int> fiberPortIds;

  /// Ό,τι ζήτησε η αναζήτηση: η συσκευή της οποίας η πρόσοψη πρέπει να φανεί,
  /// και η θύρα που σημειώνεται. Δεν αλλάζει τις αποθηκευμένες επιλογές.
  final int? revealDeviceId;
  final int? revealPortId;
  final FloorPlanCabinetActions? actions;

  /// Η καμπίνα, για να διαβαστούν και να γραφτούν οι επιλεγμένες συσκευές
  /// της. Χωρίς αυτήν ισχύει το [initialSelection] και τίποτα δεν γράφεται.
  final int? cabinetId;
  final Set<int> initialSelection;

  /// Το ύψος της ζώνης των προσόψεων, και η λαβή που το αλλάζει.
  final double facadeHeight;
  final ValueChanged<double>? onFacadeResize;

  /// Τέλος συρσίματος (θέση, μέγεθος, λωρίδα) — τότε γράφεται η ρύθμιση.
  final VoidCallback? onLayoutDone;

  /// Σύρσιμο από τη μπάρα τίτλου: μετακίνηση του πάνελ.
  final ValueChanged<Offset>? onTitleDrag;

  /// Η καμπίνα αριθμεί τα U της από κάτω. Αλλάζει μόνο τους αριθμούς που
  /// γράφονται· οι θέσεις μετρούν πάντα από πάνω.
  final bool rackFromBottom;

  @override
  State<FloorPlanCabinetPanel> createState() => _FloorPlanCabinetPanelState();
}

class _FloorPlanCabinetPanelState extends State<FloorPlanCabinetPanel> {
  final GlobalKey _rackKey = GlobalKey();

  /// Πού θα έπεφτε αυτό που σύρεται: πρώτο U και ύψος.
  ({int u, int height})? _dropAt;

  /// Το κενό U κάτω από το ποντίκι, όπου ένα κλικ προσθέτει συσκευή.
  int? _hoverU;

  void _setHoverU(int? u) {
    if (u != _hoverU) setState(() => _hoverU = u);
  }

  /// Οι συσκευές που δείχνουν την πρόσοψή τους.
  late Set<int> _selected = {...widget.initialSelection};

  /// Το προηγούμενο κλικ, για το διπλό κλικ χωρίς καθυστέρηση στο μονό.
  ({int id, DateTime at})? _lastTap;

  /// Στην πρόσοψη της συσκευής που ζήτησε η αναζήτηση κυλά η ζώνη.
  final GlobalKey _revealKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _addRevealed();
    _loadSelection();
  }

  @override
  void didUpdateWidget(FloorPlanCabinetPanel old) {
    super.didUpdateWidget(old);
    if (old.cabinetId != widget.cabinetId) {
      _selected = {...widget.initialSelection};
      _addRevealed();
      _loadSelection();
    } else if (old.revealDeviceId != widget.revealDeviceId) {
      _addRevealed();
    }
  }

  /// Η συσκευή της αναζήτησης φαίνεται, χωρίς να γραφτεί στις επιλογές.
  void _addRevealed() {
    final deviceId = widget.revealDeviceId;
    final device = deviceId == null ? null : _byId(deviceId);
    if (device == null) return;
    _selected.addAll(_withStackMates(device).map((o) => o.id));
    runAfterNextFrame(_scrollToRevealed);
  }

  void _scrollToRevealed() {
    final target = _revealKey.currentContext;
    if (mounted && target != null) Scrollable.ensureVisible(target);
  }

  Future<void> _loadSelection() async {
    final id = widget.cabinetId;
    if (id == null) return;
    final stored = await FloorPlanCabinetPreferences.readSelection(id);
    if (!mounted || widget.cabinetId != id) return;
    setState(() => _selected = stored);
    _addRevealed();
  }

  /// Το stack φαίνεται ως ένα: το κλικ σε ένα μέλος δείχνει ή κρύβει όλα.
  List<FloorPlanObject> _withStackMates(FloorPlanObject o) {
    final stackId = o.stackId;
    return stackId == null
        ? [o]
        : floorPlanStackMembers(stackId, widget.contents);
  }

  void _toggle(FloorPlanObject o) {
    if (!_hasPorts(o)) return;
    final members = _withStackMates(o);
    setState(() {
      if (members.any((m) => _selected.contains(m.id))) {
        _selected.removeAll(members.map((m) => m.id));
      } else {
        _selected.addAll(members.map((m) => m.id));
      }
    });
    final id = widget.cabinetId;
    if (id != null) {
      FloorPlanCabinetPreferences.writeSelection(id, {..._selected});
    }
  }

  /// Κλικ σε συσκευή: εναλλάσσει την επιλογή **αμέσως**. Δεύτερο κλικ μέσα
  /// στον χρόνο του διπλού την επαναφέρει και ανοίγει τα στοιχεία — ώστε το
  /// μονό κλικ να μην περιμένει μήπως έρθει δεύτερο.
  void _onBlockTap(FloorPlanObject o) {
    final now = DateTime.now();
    final last = _lastTap;
    final isDouble =
        last != null &&
        last.id == o.id &&
        now.difference(last.at) <= kDoubleTapTimeout * 2;
    _lastTap = isDouble ? null : (id: o.id, at: now);
    _toggle(o);
    if (isDouble) widget.actions?.onEdit(o.id);
  }

  List<FloorPlanPort> _portsOf(int objectId) => [
    for (final p in widget.ports)
      if (p.objectId == objectId) p,
  ]..sort(floorPlanComparePorts);

  bool _hasPorts(FloorPlanObject o) =>
      widget.kinds[o.kindId]?.symbol?.hasPortCount ?? false;

  /// «24 θύρες · 3 ελεύθερες» — μόνο για όσα δηλώνουν θύρες και έχουν.
  String? _portSummary(FloorPlanObject o) {
    if (!_hasPorts(o)) return null;
    final ports = _portsOf(o.id);
    if (ports.isEmpty) return null;
    final free = ports.where((p) => !widget.occupiedPortIds.contains(p.id));
    return '${ports.length} θύρες · ${free.length} ελεύθερες';
  }

  String _label(FloorPlanObject o) {
    final name = o.name?.trim() ?? '';
    final kind = widget.kinds[o.kindId]?.name ?? 'Αντικείμενο';
    return name.isEmpty ? kind : '$kind $name';
  }

  /// Ο αριθμός U που γράφεται για τη θέση [position] (και [height] θέσεις).
  String _u(int position, [int height = 1]) => floorPlanRackLabel(
    units: widget.units,
    fromBottom: widget.rackFromBottom,
    position: position,
    height: height,
  );

  int? _uUnder(Offset global) {
    final box = _rackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return null;
    final local = box.globalToLocal(global);
    return floorPlanRackUAt(local.dy, _kSlot, widget.units);
  }

  FloorPlanObject? _byId(int id) {
    for (final o in widget.contents) {
      if (o.id == id) return o;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actions = widget.actions;
    final rows = floorPlanRackRows(widget.units, widget.contents);
    final subtitle = [?widget.where, '${widget.units}U'].join(' · ');
    final shown = [
      for (final group in floorPlanStackGroups(widget.contents))
        if (group.any((o) => _hasPorts(o) && _selected.contains(o.id))) group,
    ];
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(12),
      color: theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MouseRegion(
            cursor: widget.onTitleDrag == null
                ? MouseCursor.defer
                : SystemMouseCursors.move,
            child: GestureDetector(
              onPanUpdate: widget.onTitleDrag == null
                  ? null
                  : (d) => widget.onTitleDrag!(d.delta),
              onPanEnd: (_) => widget.onLayoutDone?.call(),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title == null
                                ? 'Καμπίνα'
                                : 'Καμπίνα ${widget.title}',
                            style: theme.textTheme.titleSmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            subtitle,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (actions != null)
                      TextButton(
                        onPressed: () => _askUnits(context, actions),
                        child: const Text('Θέσεις U…'),
                      ),
                    IconButton(
                      tooltip: 'Κλείσιμο',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          // Η όψη: κυλά μόνη της όταν δεν χωρά.
          Expanded(
            child: Scrollbar(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: _rack(theme, rows, actions),
              ),
            ),
          ),
          _splitter(theme),
          // Οι προσόψεις των επιλεγμένων: πάντα ορατές.
          SizedBox(
            height: widget.facadeHeight,
            child: shown.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        'Κλικ σε συσκευή της καμπίνας για να δείτε την '
                        'πρόσοψή της.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : Scrollbar(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      children: [
                        for (final group in shown)
                          _facadeGroup(theme, group, actions),
                      ],
                    ),
                  ),
          ),
          if (actions != null) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: Row(
                children: [
                  _addButton(actions),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Σύρετε σε άλλο U · διπλό κλικ: στοιχεία',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Η πρόσοψη μιας συσκευής· ενός stack, όλα τα μέλη του ως ένα switch, το ένα
  /// κάτω από το άλλο.
  Widget _facadeGroup(
    ThemeData theme,
    List<FloorPlanObject> group,
    FloorPlanCabinetActions? actions,
  ) {
    Widget facade(FloorPlanObject o, String title) => FloorPlanPortFacade(
      key: o.id == widget.revealDeviceId ? _revealKey : null,
      title: title,
      symbol: widget.kinds[o.kindId]?.symbol,
      ports: _portsOf(o.id),
      groups: o.portGroups,
      occupied: widget.occupiedPortIds,
      autoName: (port) =>
          widget.portAutoName?.call(o, port) ?? 'Θύρα ${port.number}',
      detailOf: widget.portDetail,
      backOccupied: widget.backOccupied,
      frontOccupied: widget.frontOccupied,
      fiberPortIds: widget.fiberPortIds,
      pendingPortId: actions?.pendingPortId ?? widget.revealPortId,
      onPortTap: actions?.onPortTap == null
          ? null
          : (port, at) => actions!.onPortTap!(o, port, at),
      onEditWrittenName: actions?.onEditWrittenName == null
          ? null
          : (port) => actions!.onEditWrittenName!(o, port),
    );
    if (group.length < 2) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: facade(group.single, _label(group.single)),
      );
    }
    final portCount = group.fold(0, (sum, o) => sum + _portsOf(o.id).length);
    final name = group.first.name?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${name.isEmpty ? 'Stack' : 'Stack $name'} '
            '(${group.length} μονάδες · $portCount θύρες)',
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 4),
          for (final o in group)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: facade(
                o,
                'Μέλος ${o.stackUnit ?? 1} · ${_u(o.rackU ?? 1)}',
              ),
            ),
        ],
      ),
    );
  }

  /// Η λωρίδα ανάμεσα στην όψη και στις προσόψεις: σύρεται πάνω-κάτω.
  Widget _splitter(ThemeData theme) {
    final resize = widget.onFacadeResize;
    return MouseRegion(
      cursor: resize == null ? MouseCursor.defer : SystemMouseCursors.resizeRow,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: resize == null
            ? null
            : (d) => resize(widget.facadeHeight - d.delta.dy),
        onVerticalDragEnd: (_) => widget.onLayoutDone?.call(),
        child: Container(
          height: 10,
          decoration: BoxDecoration(
            border: Border.symmetric(
              horizontal: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          alignment: Alignment.center,
          child: Container(
            width: 36,
            height: 3,
            decoration: BoxDecoration(
              color: theme.colorScheme.outline,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }

  Widget _rack(
    ThemeData theme,
    List<FloorPlanRackRow> rows,
    FloorPlanCabinetActions? actions,
  ) {
    final column = Column(
      key: _rackKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final row in rows) _row(theme, row, actions)],
    );
    final drop = _dropAt;
    final stacked = Stack(
      children: [
        column,
        if (drop != null)
          Positioned(
            left: 44,
            right: 0,
            top: (drop.u - 1) * _kSlot,
            height: drop.height * _kSlot,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: theme.colorScheme.primary,
                    width: 2,
                  ),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
      ],
    );
    if (actions == null) return stacked;
    return DragTarget<int>(
      onMove: (details) {
        final u = _uUnder(details.offset + const Offset(0, _kSlot / 2));
        final object = _byId(details.data);
        if (u == null || object == null) return;
        final next = (u: u, height: object.heightU);
        if (next != _dropAt) setState(() => _dropAt = next);
      },
      onLeave: (_) => setState(() => _dropAt = null),
      onAcceptWithDetails: (details) {
        setState(() => _dropAt = null);
        final u = _uUnder(details.offset + const Offset(0, _kSlot / 2));
        if (u != null) actions.onMove(details.data, u);
      },
      builder: (context, candidates, rejected) => stacked,
    );
  }

  Widget _row(
    ThemeData theme,
    FloorPlanRackRow row,
    FloorPlanCabinetActions? actions,
  ) {
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final object = row.object;
    final canAdd =
        object == null && actions != null && actions.addableKinds.isNotEmpty;
    final hover = _hoverU;
    final hoverInRow =
        canAdd && hover != null && hover >= row.fromU && hover <= row.toU;
    final hoverTop = hoverInRow ? (hover - row.fromU) * _kSlot : 0.0;
    final uLabels = SizedBox(
      width: 44,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            child: Text(_u(row.fromU), style: labelStyle),
          ),
          if (row.heightU > 1)
            Positioned(
              bottom: 0,
              left: 0,
              child: Text(_u(row.toU), style: labelStyle),
            ),
          if (hoverInRow)
            Positioned(
              top: hoverTop,
              left: 0,
              right: 0,
              height: _kSlot,
              child: ColoredBox(
                color: theme.colorScheme.surface,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    _u(hover),
                    style: labelStyle?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    final Widget body;
    if (object == null) {
      final empty = Container(
        margin: const EdgeInsets.symmetric(vertical: 1.5),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(3),
        ),
        alignment: Alignment.center,
        child: Text(
          row.heightU == 1 ? 'κενό' : 'κενό ${_u(row.fromU, row.heightU)}',
          style: labelStyle,
        ),
      );
      body = !hoverInRow
          ? empty
          : Stack(
              fit: StackFit.expand,
              children: [
                empty,
                Positioned(
                  top: hoverTop + 1.5,
                  left: 0,
                  right: 0,
                  height: _kSlot - 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      border: Border.all(color: theme.colorScheme.primary),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Center(
                      child: Text(
                        '+ Προσθήκη στο ${_u(hover)}',
                        style: labelStyle?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
    } else {
      final block = _block(theme, object, row.heightU, actions);
      final tappable = GestureDetector(
        onTap: () => _onBlockTap(object),
        child: MouseRegion(
          cursor: _hasPorts(object)
              ? SystemMouseCursors.click
              : MouseCursor.defer,
          child: block,
        ),
      );
      body = actions == null
          ? tappable
          : Draggable<int>(
              data: object.id,
              feedback: Material(
                color: Colors.transparent,
                child: SizedBox(
                  width: 300,
                  height: row.heightU * _kSlot,
                  child: Opacity(opacity: 0.85, child: block),
                ),
              ),
              childWhenDragging: Opacity(opacity: 0.35, child: block),
              onDragEnd: (_) {
                if (_dropAt != null) setState(() => _dropAt = null);
              },
              child: tappable,
            );
    }
    final line = SizedBox(
      height: row.heightU * _kSlot,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          uLabels,
          Expanded(child: body),
        ],
      ),
    );
    if (!canAdd) return line;
    // Κενό U: το ποντίκι δείχνει ποιο U είναι από κάτω, το κλικ το γεμίζει.
    int uAt(Offset local) =>
        row.fromU + (local.dy ~/ _kSlot).clamp(0, row.heightU - 1);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onHover: (event) => _setHoverU(uAt(event.localPosition)),
      onExit: (_) => _setHoverU(null),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) => _pickKindAt(
          actions,
          uAt(details.localPosition),
          details.globalPosition,
        ),
        child: line,
      ),
    );
  }

  /// Κλικ σε κενό U: το μενού των ειδών, και το είδος που διαλέγεται μπαίνει
  /// σε εκείνο το U.
  Future<void> _pickKindAt(
    FloorPlanCabinetActions actions,
    int u,
    Offset globalPosition,
  ) async {
    final kindId = await showMenu<int>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPosition.dx,
        globalPosition.dy,
        globalPosition.dx,
        globalPosition.dy,
      ),
      items: [
        PopupMenuItem<int>(
          enabled: false,
          child: Text('Προσθήκη στο ${_u(u)}'),
        ),
        for (final kind in actions.addableKinds)
          PopupMenuItem<int>(
            value: kind.id,
            child: Row(
              children: [
                FloorPlanSymbolIcon(kind.symbol, size: 20),
                const SizedBox(width: 12),
                Flexible(child: Text(kind.name)),
              ],
            ),
          ),
      ],
    );
    if (kindId != null && mounted) actions.onAdd(kindId, u);
  }

  Widget _block(
    ThemeData theme,
    FloorPlanObject object,
    int heightU,
    FloorPlanCabinetActions? actions,
  ) {
    final symbol = widget.kinds[object.kindId]?.symbol;
    final colors = floorPlanSymbolColors(symbol);
    final selected = _selected.contains(object.id) && _hasPorts(object);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 1.5),
      padding: const EdgeInsets.only(left: 6),
      decoration: BoxDecoration(
        color: colors.fill,
        border: Border.all(
          color: selected ? theme.colorScheme.primary : colors.line,
          width: selected ? 2 : 0.8,
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        children: [
          if (selected) ...[
            Icon(Icons.check, size: 16, color: theme.colorScheme.primary),
            const SizedBox(width: 2),
          ],
          FloorPlanSymbolIcon(symbol, size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              [
                heightU > 1 ? '${_label(object)} ($heightU U)' : _label(object),
                if (object.stackId != null) 'μέλος ${object.stackUnit ?? 1}',
                ?_portSummary(object),
              ].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.black87),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (actions != null) _menu(object, actions),
        ],
      ),
    );
  }

  /// Τα άλλα switches της καμπίνας, με τα οποία μπορεί να ενωθεί το [object].
  List<FloorPlanObject> _stackCandidates(FloorPlanObject object) => [
    for (final o in widget.contents)
      if (o.id != object.id &&
          widget.kinds[o.kindId]?.symbol == FloorPlanSymbol.networkSwitch &&
          (o.stackId == null || o.stackId != object.stackId))
        o,
  ];

  Future<void> _askJoinStack(
    FloorPlanObject object,
    FloorPlanCabinetActions actions,
  ) async {
    final other = await showDialog<FloorPlanObject>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Ενοποίηση σε stack με…'),
        children: [
          for (final o in _stackCandidates(object))
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(o),
              child: Text('${_label(o)} · ${_u(o.rackU ?? 1)}'),
            ),
        ],
      ),
    );
    if (other != null) actions.onJoinStack?.call(object.id, other.id);
  }

  Widget _menu(FloorPlanObject object, FloorPlanCabinetActions actions) {
    final isSwitch =
        widget.kinds[object.kindId]?.symbol == FloorPlanSymbol.networkSwitch;
    final canJoin =
        isSwitch &&
        actions.onJoinStack != null &&
        _stackCandidates(object).isNotEmpty;
    final inStack = object.stackId != null;
    return PopupMenuButton<String>(
      tooltip: 'Ενέργειες',
      padding: EdgeInsets.zero,
      iconSize: 18,
      icon: const Icon(Icons.more_vert, color: Colors.black87),
      onSelected: (value) async {
        switch (value) {
          case 'edit':
            actions.onEdit(object.id);
          case 'join':
            await _askJoinStack(object, actions);
          case 'unit':
            final unit = await _askNumber(
              context,
              title: 'Μέλος του stack',
              label: 'Αριθμός μέλους',
              initial: object.stackUnit ?? 1,
              max: kFloorPlanMaxStackUnit,
            );
            if (unit != null) actions.onSetStackUnit?.call(object.id, unit);
          case 'leave':
            actions.onLeaveStack?.call(object.id);
          case 'out':
            actions.onTakeOut(object.id);
          case 'delete':
            actions.onDelete(object.id);
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(value: 'edit', child: Text('Στοιχεία…')),
        if (canJoin)
          const PopupMenuItem(value: 'join', child: Text('Ενοποίηση με…')),
        if (inStack) ...const [
          PopupMenuItem(value: 'unit', child: Text('Μέλος του stack…')),
          PopupMenuItem(value: 'leave', child: Text('Έξοδος από το stack')),
        ],
        const PopupMenuItem(value: 'out', child: Text('Βγάλε από την καμπίνα')),
        const PopupMenuItem(value: 'delete', child: Text('Διαγραφή')),
      ],
    );
  }

  Widget _addButton(FloorPlanCabinetActions actions) {
    final kinds = actions.addableKinds;
    if (kinds.isEmpty) {
      return const CompactTooltip(
        message:
            'Ορίστε πρώτα ένα είδος (π.χ. switch) στα «Είδη αντικειμένων».',
        child: OutlinedButton(onPressed: null, child: Text('+ Προσθήκη')),
      );
    }
    final free = floorPlanFreeRackUs(
      units: widget.units,
      contents: widget.contents,
    );
    if (free.isEmpty) {
      return const CompactTooltip(
        message: 'Η καμπίνα δεν έχει ελεύθερο U.',
        child: OutlinedButton(onPressed: null, child: Text('+ Προσθήκη')),
      );
    }
    return MenuAnchor(
      menuChildren: [
        for (final kind in kinds)
          MenuItemButton(
            leadingIcon: FloorPlanSymbolIcon(kind.symbol, size: 20),
            onPressed: () => _askFreeU(actions, kind, free),
            child: Text(kind.name),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton.icon(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.add),
        label: const Text('Προσθήκη'),
      ),
    );
  }

  /// «Προσθήκη»: σε ποιο από τα ελεύθερα U, με πρώτο το πρώτο ελεύθερο.
  Future<void> _askFreeU(
    FloorPlanCabinetActions actions,
    FloorPlanObjectKind kind,
    List<int> free,
  ) async {
    final u = await showDialog<int>(
      context: context,
      builder: (_) => _FreeUDialog(
        kindName: kind.name,
        free: free,
        label: (position) => _u(position),
      ),
    );
    if (u != null && mounted) actions.onAdd(kind.id, u);
  }

  Future<void> _askUnits(
    BuildContext context,
    FloorPlanCabinetActions actions,
  ) async {
    final result = await showDialog<({int units, bool fromBottom})>(
      context: context,
      builder: (_) => _CabinetSlotsDialog(
        units: widget.units,
        fromBottom: widget.rackFromBottom,
        canNumber: actions.onSetRackFromBottom != null,
      ),
    );
    if (result == null) return;
    if (result.fromBottom != widget.rackFromBottom) {
      actions.onSetRackFromBottom?.call(result.fromBottom);
    }
    if (result.units != widget.units) actions.onSetUnits(result.units);
  }
}

/// Ζητά έναν ακέραιο από 1 ως [max]· `null` όταν ακυρωθεί.
Future<int?> _askNumber(
  BuildContext context, {
  required String title,
  required String label,
  required int initial,
  required int max,
}) {
  return showDialog<int>(
    context: context,
    builder: (context) =>
        _NumberDialog(title: title, label: label, initial: initial, max: max),
  );
}

/// Η επιλογή U για νέα συσκευή: μόνο τα ελεύθερα, με πρώτο το πρώτο
/// ελεύθερο.
class _FreeUDialog extends StatefulWidget {
  const _FreeUDialog({
    required this.kindName,
    required this.free,
    required this.label,
  });

  final String kindName;

  /// Οι ελεύθερες θέσεις, από πάνω προς τα κάτω — όπως είναι στην καμπίνα.
  final List<int> free;

  /// Ο αριθμός U που γράφεται για κάθε θέση.
  final String Function(int position) label;

  @override
  State<_FreeUDialog> createState() => _FreeUDialogState();
}

class _FreeUDialogState extends State<_FreeUDialog> {
  late int _u = widget.free.first;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Προσθήκη: ${widget.kindName}'),
      content: SizedBox(
        width: 280,
        child: DropdownButtonFormField<int>(
          initialValue: _u,
          decoration: const InputDecoration(
            labelText: 'Ελεύθερη θέση',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final u in widget.free)
              DropdownMenuItem(value: u, child: Text(widget.label(u))),
          ],
          onChanged: (u) {
            if (u != null) setState(() => _u = u);
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Άκυρο'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_u),
          child: const Text('Προσθήκη'),
        ),
      ],
    );
  }
}

/// «Θέσεις U…»: πόσα U έχει η καμπίνα και από πού ξεκινά η αρίθμησή τους.
class _CabinetSlotsDialog extends StatefulWidget {
  const _CabinetSlotsDialog({
    required this.units,
    required this.fromBottom,
    required this.canNumber,
  });

  final int units;
  final bool fromBottom;
  final bool canNumber;

  @override
  State<_CabinetSlotsDialog> createState() => _CabinetSlotsDialogState();
}

class _CabinetSlotsDialogState extends State<_CabinetSlotsDialog> {
  late final _text = TextEditingController(text: '${widget.units}')
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: '${widget.units}'.length,
    );
  late bool _fromBottom = widget.fromBottom;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final value = int.tryParse(_text.text.trim());
    if (value == null || value < 1 || value > kFloorPlanMaxCabinetUnits) {
      setState(() => _error = 'Από 1 ως $kFloorPlanMaxCabinetUnits.');
      return;
    }
    Navigator.of(context).pop((units: value, fromBottom: _fromBottom));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Θέσεις καμπίνας'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _text,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Πόσα U έχει η καμπίνα',
                errorText: _error,
              ),
              onSubmitted: (_) => _submit(),
            ),
            if (widget.canNumber) ...[
              const SizedBox(height: 16),
              Text('Αρίθμηση', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: true,
                    label: Text('Από κάτω'),
                    tooltip: 'Το U1 είναι η βάση της καμπίνας',
                  ),
                  ButtonSegment(
                    value: false,
                    label: Text('Από πάνω'),
                    tooltip: 'Το U1 είναι η κορυφή της καμπίνας',
                  ),
                ],
                selected: {_fromBottom},
                onSelectionChanged: (s) =>
                    setState(() => _fromBottom = s.first),
              ),
              const SizedBox(height: 6),
              Text(
                'Οι συσκευές μένουν στη θέση τους· αλλάζουν μόνο οι αριθμοί.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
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

class _NumberDialog extends StatefulWidget {
  const _NumberDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.max,
  });

  final String title;
  final String label;
  final int initial;
  final int max;

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final _text = TextEditingController(text: '${widget.initial}')
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: '${widget.initial}'.length,
    );
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final value = int.tryParse(_text.text.trim());
    if (value == null || value < 1 || value > widget.max) {
      setState(() => _error = 'Από 1 ως ${widget.max}.');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _text,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: widget.label, errorText: _error),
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
