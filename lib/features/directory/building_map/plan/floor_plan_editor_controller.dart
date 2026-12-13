import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Offset, Size;

import '../../../../core/database/floor_plan_objects_repository.dart';
import '../../../../core/database/floor_plan_placements_repository.dart';
import '../../../../core/database/floor_plan_ports_repository.dart';
import '../../../../core/database/floor_plan_repository.dart';
import '../../../../core/models/floor_plan_element.dart';
import '../../../../core/models/floor_plan_object.dart';
import '../../../../core/models/floor_plan_object_kind.dart';
import '../../../../core/models/floor_plan_placement.dart';
import '../../../../core/models/floor_plan_port.dart';
import '../../../../core/models/floor_plan_state.dart';
import 'floor_plan_cabinet.dart';
import 'floor_plan_geometry.dart';
import 'floor_plan_layers.dart';
import 'floor_plan_objects.dart';
import 'floor_plan_ports.dart';
import 'floor_plan_rooms.dart' show polygonContains;
import 'floor_plan_selection.dart';
import 'floor_plan_stack.dart';
import 'floor_plan_wall_clearance.dart';
import 'services/floor_plan_audit_recorder.dart';
import 'services/floor_plan_audit_tally.dart';
import 'services/floor_plan_pattern_cache.dart';

/// Τα εργαλεία της οθόνης σχεδίασης.
enum FloorPlanTool {
  /// Κλικ σε στοιχείο για επιλογή· σύρσιμο στο κενό μετακινεί τον καμβά.
  select,
  wall,
  opening,

  /// Χώρος: διπλό κλικ μέσα σε κλειστούς τοίχους ή κλικ στις γωνίες.
  room,

  /// Ελεύθερο κείμενο: κλικ και πληκτρολόγηση.
  text,

  /// Γραμμή διάστασης: κλικ στα δύο άκρα και τρίτο κλικ για την απόσταση.
  dimension,

  /// Μέτρηση απόστασης της στιγμής (π.χ. μήκος καλωδίου): κλικ σε κάθε
  /// στροφή, Enter ή διπλό κλικ για τέλος. Δεν αποθηκεύεται.
  measure,

  /// Γραμμή πάνω σε κάτι γνωστό, για την κλίμακα του πατρόν.
  calibrate,

  /// Σύρσιμο του πατρόν ώστε να ταιριάξει με το σχέδιο.
  movePattern,

  /// Τοποθέτηση αντικειμένου του είδους που διαλέχτηκε: κλικ για σύμβολο,
  /// δύο γωνίες για έπιπλο.
  object,

  /// Τοποθέτηση υπαλλήλων, τηλεφώνων και εξοπλισμού από τον Κατάλογο, με το
  /// πάνελ στα δεξιά.
  place,
}

/// Μία ενέργεια στη στοίβα αναίρεσης: πώς ήταν τα στοιχεία που άγγιξε
/// ([before]) και πώς έγιναν ([after]). Νέο στοιχείο υπάρχει μόνο στο
/// [after], σβησμένο μόνο στο [before], αλλαγμένο και στα δύο με το ίδιο id.
/// Τα αντικείμενα ([objectsBefore], [objectsAfter]) με τον ίδιο τρόπο: μία
/// μετακίνηση στοιχείων και αντικειμένων μαζί είναι μία αναίρεση.
/// Η αναίρεση γράφει κι αυτή αμέσως στη βάση.
class _PlanChange {
  const _PlanChange({
    this.before = const [],
    this.after = const [],
    this.objectsBefore = const [],
    this.objectsAfter = const [],
    this.placementsBefore = const [],
    this.placementsAfter = const [],
    this.portsBefore = const [],
    this.portsAfter = const [],
    this.cablesBefore = const [],
    this.cablesAfter = const [],
  });

  final List<FloorPlanElement> before;
  final List<FloorPlanElement> after;
  final List<FloorPlanObject> objectsBefore;
  final List<FloorPlanObject> objectsAfter;
  final List<FloorPlanPlacement> placementsBefore;
  final List<FloorPlanPlacement> placementsAfter;

  /// Οι θύρες με τον ίδιο τρόπο: η διαγραφή ενός switch παίρνει και τις
  /// θύρες του, και η αναίρεση τις φέρνει πίσω.
  final List<FloorPlanPort> portsBefore;
  final List<FloorPlanPort> portsAfter;

  /// Και τα καλώδια: η πρίζα που σβήνεται επιστρέφει δεμένη με το patch panel.
  final List<FloorPlanCable> cablesBefore;
  final List<FloorPlanCable> cablesAfter;

  _PlanChange get inverse => _PlanChange(
    cablesBefore: cablesAfter,
    cablesAfter: cablesBefore,
    before: after,
    after: before,
    objectsBefore: objectsAfter,
    objectsAfter: objectsBefore,
    placementsBefore: placementsAfter,
    placementsAfter: placementsBefore,
    portsBefore: portsAfter,
    portsAfter: portsBefore,
  );
}

/// Η κατάσταση και οι ενέργειες της οθόνης σχεδίασης ενός ορόφου.
///
/// **Κάθε ολοκληρωμένη κίνηση γράφεται αμέσως** στη βάση (απόφαση: χωρίς
/// κουμπί «Αποθήκευση»): ο τοίχος με κάθε κλικ γωνίας, το άνοιγμα όταν αφήσετε
/// το ποντίκι, το πατρόν όταν τελειώσει η μετακίνηση ή η ρύθμιση. Ό,τι είναι
/// ακόμη «στον αέρα» (το κομμάτι που ακολουθεί τον δείκτη) δεν γράφεται.
class FloorPlanEditorController extends ChangeNotifier {
  FloorPlanEditorController({
    required this.floorId,
    required FloorPlanRepository repository,
    required this.onError,
    FloorPlanObjectsRepository? objectsRepository,
    FloorPlanPlacementsRepository? placementsRepository,
    FloorPlanPortsRepository? portsRepository,
    FloorPlanPatternCache? patternCache,
    FloorPlanAuditRecorder? auditRecorder,
  }) : _repo = repository,
       _audit = auditRecorder,
       _objectsRepo = objectsRepository,
       _placementsRepo = placementsRepository,
       _portsRepo = portsRepository,
       _patternCache = patternCache ?? FloorPlanPatternCache.instance;

  final int floorId;
  final FloorPlanRepository _repo;

  /// Η εικόνα πατρόν που δεν ξανακατεβαίνει όσο δεν άλλαξε.
  ///
  /// Κοινή για όλη την εφαρμογή επειδή ο ελεγκτής φτιάχνεται από την αρχή σε
  /// κάθε άνοιγμα ορόφου· ρητή εξάρτηση ώστε τα τεστ να μπορούν να **δουν** τι
  /// ζητήθηκε από το δίκτυο και τι όχι.
  final FloorPlanPatternCache _patternCache;

  /// Τα αντικείμενα του χάρτη· χωρίς αυτό η σχεδίαση δεν έχει αντικείμενα.
  final FloorPlanObjectsRepository? _objectsRepo;

  /// Οι θέσεις του Καταλόγου· χωρίς αυτό η σχεδίαση δεν τοποθετεί τίποτα.
  final FloorPlanPlacementsRepository? _placementsRepo;

  /// Οι θύρες· χωρίς αυτό η σχεδίαση δεν έχει θύρες.
  final FloorPlanPortsRepository? _portsRepo;

  /// Μήνυμα προς τον χρήστη όταν μια εγγραφή αποτύχει.
  final void Function(String message) onError;

  /// Το Ιστορικό του ορόφου· χωρίς αυτό η σχεδίαση δεν αφήνει ίχνος.
  final FloorPlanAuditRecorder? _audit;

  /// Τα καλώδια όπως ήταν πριν από την τρέχουσα εγγραφή: ένα καλώδιο που
  /// μόλις σβήστηκε λείπει πια από τα [portCables], αλλά το Ιστορικό θέλει
  /// να γράψει ποιες θύρες ένωνε.
  List<FloorPlanCableLine> _linesBeforeWrite = const [];

  bool _loading = true;
  bool get loading => _loading;

  List<FloorPlanElement> _elements = const [];

  /// Τα στοιχεία όπως φαίνονται τώρα: όσο σύρεται ή γυρίζει μια επιλογή,
  /// με τη θέση που έχουν «στον αέρα».
  List<FloorPlanElement> get elements {
    final preview = _preview;
    if (preview == null) return _elements;
    return [for (final e in _elements) preview[e.id] ?? e];
  }

  /// Οι θέσεις «στον αέρα» των επιλεγμένων, ως την εγγραφή τους.
  Map<int, FloorPlanElement>? _preview;

  List<FloorPlanObject> _objects = const [];

  /// Τα αντικείμενα όπως φαίνονται τώρα, με όσα σύρονται «στον αέρα».
  List<FloorPlanObject> get objects {
    final preview = _objectPreview;
    if (preview == null) return _objects;
    return [for (final o in _objects) preview[o.id] ?? o];
  }

  Map<int, FloorPlanObject>? _objectPreview;

  Map<int, FloorPlanObjectKind> _kinds = const {};

  List<FloorPlanPort> _ports = const [];

  /// Οι θύρες των αντικειμένων του ορόφου.
  List<FloorPlanPort> get ports => _ports;

  Set<int> _occupiedPorts = const {};

  /// Οι θύρες με καλώδιο· οι υπόλοιπες είναι ελεύθερες.
  Set<int> get occupiedPortIds => _occupiedPorts;

  List<FloorPlanPortLink> _portLinks = const [];

  /// Οι συνδέσεις πρίζας — patch panel που αγγίζουν αυτόν τον όροφο.
  List<FloorPlanPortLink> get portLinks => _portLinks;

  FloorPlanPortCables _portCables = FloorPlanPortCables.empty;

  /// Ποια καλώδια έχει κάθε θύρα που αγγίζει αυτόν τον όροφο.
  FloorPlanPortCables get portCables => _portCables;

  /// Όλες οι θύρες patch panel του κτιρίου, για το «Σύνδεση με patch panel…».
  Future<List<FloorPlanPatchPortOption>> patchPortOptions() async =>
      await _portsRepo?.patchPortOptions() ?? const [];

  /// Οι θύρες των συσκευών σε καμπίνες των άλλων ορόφων — για τη σύνδεση
  /// καμπίνας με καμπίνα.
  Future<List<FloorPlanOtherFloorPort>> otherFloorPorts() async =>
      await _portsRepo?.otherFloorPorts(floorId) ?? const [];

  /// Οι θύρες του αντικειμένου [objectId], με τη σειρά των αριθμών τους.
  List<FloorPlanPort> portsOf(int objectId) => [
    for (final p in _ports)
      if (p.objectId == objectId) p,
  ];

  /// Τα είδη αντικειμένων, κατά id.
  Map<int, FloorPlanObjectKind> get kinds => _kinds;

  /// Τα αντικείμενα **και** οι θέσεις του Καταλόγου, έτοιμα για σχεδίαση και
  /// για το ποντίκι — οι θέσεις τελευταίες, ώστε να πιάνονται πρώτες.
  ///
  /// Ό,τι ανήκει σε κρυμμένη στρώση λείπει — ούτε φαίνεται ούτε πιάνεται.
  List<FloorPlanObjectView> get objectViews =>
      visibleFloorPlanLayers(_allObjectViews, _hiddenLayers);

  List<FloorPlanObjectView> get _allObjectViews => [
    ...buildFloorPlanObjectViews(objects, _kinds),
    ...buildFloorPlanPlacementViews(placements, _catalog),
  ];

  /// Οι στρώσεις με σύμβολο σε αυτόν τον όροφο, κρυμμένες ή όχι — όσες
  /// δείχνει το μενού «Στρώσεις».
  Set<String> get presentLayers => floorPlanPresentLayers(_allObjectViews);

  Set<String> _hiddenLayers = const {};
  Set<String> get hiddenLayers => _hiddenLayers;

  /// Κρύβει τις στρώσεις [hidden]· ό,τι κρύφτηκε βγαίνει και από την
  /// επιλογή, ώστε να μη σβηστεί ή μετακινηθεί αθέατο.
  void setHiddenLayers(Set<String> hidden) {
    _hiddenLayers = Set.unmodifiable(hidden);
    final visible = objectViews;
    bool shown(FloorPlanItemSource source, int id) =>
        visible.any((v) => v.source == source && v.id == id);
    _selectedObjects = {
      for (final id in _selectedObjects)
        if (shown(FloorPlanItemSource.object, id)) id,
    };
    _selectedPlacements = {
      for (final id in _selectedPlacements)
        if (shown(FloorPlanItemSource.placement, id)) id,
    };
    notifyListeners();
  }

  /// Όσα χρειάζεται η υπόδειξη για να περιγράψει ένα σύμβολο.
  ({Map<int, FloorPlanObject> objects, Map<int, FloorPlanPlacement> placements})
  get infoMaps => (
    objects: {for (final o in _objects) o.id: o},
    placements: {for (final p in _placements) p.id: p},
  );

  List<FloorPlanPlacement> _placements = const [];

  /// Οι θέσεις του Καταλόγου σε αυτόν τον όροφο, όπως φαίνονται τώρα.
  List<FloorPlanPlacement> get placements {
    final preview = _placementPreview;
    if (preview == null) return _placements;
    return [for (final p in _placements) preview[p.id] ?? p];
  }

  Map<int, FloorPlanPlacement>? _placementPreview;

  Map<(FloorPlanPlacementType, int), FloorPlanCatalogEntry> _catalog = const {};

  /// Οι εγγραφές του Καταλόγου που τοποθετούνται, κατά (τύπο, id).
  Map<(FloorPlanPlacementType, int), FloorPlanCatalogEntry> get catalog =>
      _catalog;

  List<FloorPlanPlacement> _allPlacements = const [];

  /// Οι θέσεις όλων των ορόφων — για το «έχει ήδη θέση, και πού».
  List<FloorPlanPlacement> get allPlacements => _allPlacements;

  Set<int> _selectedPlacements = const {};
  Set<int> get selectedPlacementIds => _selectedPlacements;

  /// Το είδος που τοποθετεί το εργαλείο «Αντικείμενο».
  int? _objectKindId;
  FloorPlanObjectKind? get objectKind => _kinds[_objectKindId];

  Set<int> _selectedObjects = const {};
  Set<int> get selectedObjectIds => _selectedObjects;

  bool get hasSelection =>
      _selected.isNotEmpty ||
      _selectedObjects.isNotEmpty ||
      _selectedPlacements.isNotEmpty;

  FloorPlanState _state = const FloorPlanState(floorId: 0);
  FloorPlanState get state => _state;

  ui.Image? _patternImage;
  ui.Image? get patternImage => _patternImage;

  /// Αυξάνει σε κάθε φόρτωση πατρόν: μόνο η **τελευταία** κρατά την εικόνα της.
  int _patternGeneration = 0;

  /// Ο επεξεργαστής έκλεισε. Ό,τι φτάνει μετά (κατέβασμα, αποκωδικοποίηση,
  /// εγγραφή στη βάση) δεν ενημερώνει πια την οθόνη, και η εικόνα που φτάνει
  /// αποδεσμεύεται αμέσως αντί να μείνει στη μνήμη.
  bool _disposed = false;

  FloorPlanTool _tool = FloorPlanTool.wall;
  FloorPlanTool get tool => _tool;

  bool _gridVisible = true;
  bool get gridVisible => _gridVisible;

  Set<int> _selected = const {};
  Set<int> get selectedIds => _selected;

  /// Κλείδωμα σχεδίου: τοίχοι, ανοίγματα, χώροι, κείμενα και διαστάσεις δεν
  /// πιάνονται με το ποντίκι, ώστε να μη μετακινηθεί κάτι κατά λάθος. Τα
  /// αντικείμενα κινούνται κανονικά — γι' αυτό υπάρχει το κλείδωμα.
  bool _locked = false;
  bool get locked => _locked;

  /// Ό,τι αντιγράφηκε με Ctrl+C ή Ctrl+X.
  List<FloorPlanElement> _clipboard = const [];
  List<FloorPlanObject> _objectClipboard = const [];
  bool get canPaste => _clipboard.isNotEmpty || _objectClipboard.isNotEmpty;

  /// Πόσες φορές επικολλήθηκε το ίδιο περιεχόμενο — κάθε επικόλληση πέφτει
  /// λίγο πιο πέρα, για να μην κρύβεται κάτω από την προηγούμενη.
  int _pasteCount = 0;

  final List<_PlanChange> _undo = [];
  final List<_PlanChange> _redo = [];
  bool get canUndo => _undo.isNotEmpty && !_busy;
  bool get canRedo => _redo.isNotEmpty && !_busy;

  /// Μία εγγραφή τη φορά: δύο γρήγορα Ctrl+Z δεν πρέπει να τρέξουν μαζί.
  bool _busy = false;

  // ── Δεδομένα ──────────────────────────────────────────────────────────

  Future<void> load() async {
    _loading = true;
    notifyListeners();
    try {
      _elements = await _repo.listElements(floorId);
      _state = await _repo.readState(floorId);
      await _reloadObjects();
      await _reloadPatternImage();
    } catch (e) {
      onError('Ο χάρτης δεν διαβάστηκε: $e');
    }
    try {
      await _mergeStackedOpenings();
    } catch (e) {
      // Ο όροφος διαβάστηκε· οι στοίβες απλώς μένουν ως είχαν.
      onError('Οι στοιβαγμένες πόρτες δεν ενώθηκαν: $e');
    }
    _loading = false;
    notifyListeners();
  }

  Future<void> _reloadObjects() async {
    final repo = _objectsRepo;
    if (repo != null) {
      _kinds = await repo.kinds();
      _objects = await repo.listObjects(floorId);
    }
    await _reloadPorts();
    final placements = _placementsRepo;
    if (placements != null) {
      _catalog = {for (final e in await placements.catalogEntries()) e.key: e};
      _placements = await placements.listPlacements(floorId);
      _allPlacements = await placements.allPlacements();
    }
  }

  /// Ξαναδιαβάζει τα είδη — μετά από αλλαγές στο παράθυρο «Είδη
  /// αντικειμένων». Είδος που σβήστηκε παύει να είναι το είδος του εργαλείου.
  Future<void> reloadKinds() async {
    final repo = _objectsRepo;
    if (repo == null) return;
    try {
      _kinds = await repo.kinds();
    } catch (e) {
      onError('Τα είδη δεν διαβάστηκαν: $e');
    }
    if (!_kinds.containsKey(_objectKindId)) {
      _objectKindId = null;
      if (_tool == FloorPlanTool.object) _tool = FloorPlanTool.select;
    }
    notifyListeners();
  }

  Future<void> _reloadPatternImage() async {
    final generation = ++_patternGeneration;
    _patternImage?.dispose();
    _patternImage = null;
    if (!_state.hasPattern) return;
    // Το αποτύπωμα της εικόνας έχει ήδη έρθει με την κατάσταση του ορόφου, και
    // απαντά «είναι η ίδια εικόνα που κατέβασα την προηγούμενη φορά;». Όσο
    // είναι ίδιο, η κάτοψη δεν ξανακατεβαίνει από το δίκτυο — και όταν ο
    // συνάδελφος φορτώσει άλλη, το αποτύπωμα αλλάζει και η μνήμη δεν απαντά.
    final hash = _state.patternHash;
    var bytes = _patternCache.get(hash);
    if (bytes == null) {
      bytes = await _repo.readPatternImage(floorId);
      if (bytes == null) return;
      _patternCache.put(hash, bytes);
    }
    final image = await _decode(bytes);
    // Όσο αποκωδικοποιούνταν, ο επεξεργαστής έκλεισε ή ξεκίνησε νεότερη
    // φόρτωση: αυτή η εικόνα δεν θα ζωγραφιστεί ποτέ.
    if (_disposed || generation != _patternGeneration) {
      image.dispose();
      return;
    }
    _patternImage = image;
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  /// Οι τοίχοι ως τμήματα, για γεωμετρία και σχεδίαση.
  List<FloorPlanSegment> get wallSegments => [
    for (final e in elements)
      if (e.kind == FloorPlanElementKind.wall && e.points.length >= 2)
        FloorPlanSegment.ofWall(e),
  ];

  /// Τα ανοίγματα κάθε τοίχου, ως αποστάσεις από την αρχή του.
  Map<int, List<({double start, double end})>> get openingsByWall {
    final map = <int, List<({double start, double end})>>{};
    for (final e in elements) {
      final parent = e.parentId;
      if (e.kind != FloorPlanElementKind.opening || parent == null) continue;
      if (e.points.length < 2) continue;
      (map[parent] ??= []).add((start: e.points[0].dx, end: e.points[1].dx));
    }
    return map;
  }

  // ── Εργαλεία ──────────────────────────────────────────────────────────

  /// Ο χρήστης διάλεξε ήδη εργαλείο: το [restoreTool] δεν τον διορθώνει.
  bool _toolChosen = false;

  /// Ξανανοίγει με το εργαλείο που θυμάται ο χρήστης — εκτός αν πρόλαβε να
  /// διαλέξει άλλο όσο φόρτωνε η σχεδίαση. Είδος αντικειμένου που δεν
  /// υπάρχει πια δίνει «Επιλογή». Καλείται μετά το [load].
  void restoreTool(FloorPlanTool tool, {int? objectKindId}) {
    if (_toolChosen) return;
    if (tool == FloorPlanTool.object) {
      if (objectKindId == null || !_kinds.containsKey(objectKindId)) {
        tool = FloorPlanTool.select;
      } else {
        _objectKindId = objectKindId;
      }
    }
    _tool = tool;
    notifyListeners();
  }

  void setTool(FloorPlanTool tool) {
    _toolChosen = true;
    if (_tool == tool) return;
    _tool = tool;
    if (tool != FloorPlanTool.select) {
      _selected = const {};
      _selectedObjects = const {};
      _selectedPlacements = const {};
    }
    notifyListeners();
  }

  /// Το εργαλείο «Αντικείμενο» με το είδος [kindId].
  void setObjectTool(int kindId) {
    if (!_kinds.containsKey(kindId)) return;
    _toolChosen = true;
    _objectKindId = kindId;
    _tool = FloorPlanTool.object;
    _selected = const {};
    _selectedObjects = const {};
    _selectedPlacements = const {};
    notifyListeners();
  }

  void toggleLock() {
    _locked = !_locked;
    if (_locked) _selected = const {};
    notifyListeners();
  }

  void toggleGrid() {
    _gridVisible = !_gridVisible;
    notifyListeners();
  }

  /// Επιλέγει μόνο το στοιχείο [id] (ή τίποτα, με `null`).
  void select(int? id) => selectMany(id == null ? const {} : {id});

  /// Επιλέγει μόνο το αντικείμενο [id].
  void selectObject(int id) => selectMany(const {}, objects: {id});

  /// Επιλέγει μόνο το σύμβολο [view] — αντικείμενο ή θέση του Καταλόγου.
  void selectItem(FloorPlanObjectView view) =>
      view.source == FloorPlanItemSource.object
      ? selectMany(const {}, objects: {view.id})
      : selectMany(const {}, placements: {view.id});

  /// Επιλέγει τα στοιχεία [ids], τα αντικείμενα [objects] και τις θέσεις
  /// [placements]. Με κλειδωμένο σχέδιο τα στοιχεία δεν επιλέγονται· τα
  /// αντικείμενα και οι θέσεις ναι.
  void selectMany(
    Set<int> ids, {
    Set<int> objects = const {},
    Set<int> placements = const {},
  }) {
    _selected = _locked ? const {} : Set.unmodifiable(ids);
    _selectedObjects = Set.unmodifiable(objects);
    _selectedPlacements = Set.unmodifiable(placements);
    notifyListeners();
  }

  /// Ctrl+κλικ: προσθέτει ή αφαιρεί το στοιχείο [id] από την επιλογή.
  void toggleSelected(int id) {
    final next = {..._selected};
    if (!next.remove(id)) next.add(id);
    selectMany(
      next,
      objects: _selectedObjects,
      placements: _selectedPlacements,
    );
  }

  /// Ctrl+κλικ σε αντικείμενο ή θέση.
  void toggleSelectedItem(FloorPlanObjectView view) {
    final objects = {..._selectedObjects};
    final placements = {..._selectedPlacements};
    final set = view.source == FloorPlanItemSource.object
        ? objects
        : placements;
    if (!set.remove(view.id)) set.add(view.id);
    selectMany(_selected, objects: objects, placements: placements);
  }

  /// Το σύμβολο [view] είναι στην επιλογή.
  bool isItemSelected(FloorPlanObjectView view) =>
      (view.source == FloorPlanItemSource.object
              ? _selectedObjects
              : _selectedPlacements)
          .contains(view.id);

  // ── Σχεδίαση ──────────────────────────────────────────────────────────

  /// Νέος τοίχος. Ό,τι βρεθεί από κάτω του σπρώχνεται στην πλευρά του, στην
  /// ίδια κίνηση αναίρεσης.
  Future<void> addWall(Offset a, Offset b) async {
    if ((b - a).distance < 1) return;
    final wall = FloorPlanElement(
      id: 0,
      floorId: floorId,
      kind: FloorPlanElementKind.wall,
      points: [a, b],
      // Το συνηθισμένο πάχος δεν γράφεται: κενό σημαίνει «όπως όλοι».
      thicknessCm: _nextWallThicknessCm == kFloorPlanDefaultWallThicknessCm
          ? null
          : _nextWallThicknessCm,
    );
    // Χωρίς κάτι που κινείται, το σπρώξιμο δεν αποτυγχάνει ποτέ.
    final pushed = _settleInWalls(after: [..._elements, wall])!;
    await _add([wall], objects: pushed.objects, placements: pushed.placements);
  }

  double _nextWallThicknessCm = kFloorPlanDefaultWallThicknessCm;

  /// Το πάχος που θα πάρει ο επόμενος τοίχος που θα σχεδιαστεί: το τελευταίο
  /// που ορίστηκε σε αυτό το άνοιγμα της σχεδίασης.
  double get nextWallThicknessCm => _nextWallThicknessCm;

  /// Οι επιλεγμένοι τοίχοι.
  List<FloorPlanElement> get selectedWalls => [
    for (final e in elements)
      if (e.kind == FloorPlanElementKind.wall && _selected.contains(e.id)) e,
  ];

  /// Δίνει πάχος [cm] σε όλους τους επιλεγμένους τοίχους — μία κίνηση
  /// αναίρεσης. Ο τοίχος παχαίνει ισόποσα και προς τις δύο πλευρές της
  /// γραμμής του, οπότε χώροι, πόρτες και πρίζες δεν μετακινούνται. Το ίδιο
  /// πάχος παίρνει και ο επόμενος τοίχος που θα σχεδιαστεί.
  Future<void> setSelectedWallThickness(double cm) async {
    final thickness = cm
        .clamp(kFloorPlanWallThicknessMinCm, kFloorPlanWallThicknessMaxCm)
        .roundToDouble();
    final changed = [
      for (final e in _elements)
        if (e.kind == FloorPlanElementKind.wall &&
            _selected.contains(e.id) &&
            e.wallThicknessCm != thickness)
          thickness == kFloorPlanDefaultWallThicknessCm
              ? e.copyWith(defaultThickness: true)
              : e.copyWith(thicknessCm: thickness),
    ];
    if (changed.isEmpty) return;
    _nextWallThicknessCm = thickness;
    final byId = {for (final e in changed) e.id: e};
    final pushed = _settleInWalls(
      after: [for (final e in _elements) byId[e.id] ?? e],
    )!;
    await _replace(
      changed,
      objects: pushed.objects,
      placements: pushed.placements,
    );
  }

  /// Νέα πόρτα στον τοίχο [wallId]. Αν πέφτει πάνω σε υπάρχουσες πόρτες του
  /// ίδιου τοίχου ή τις ακουμπά, δεν γράφεται χωριστά: η παλαιότερη μεγαλώνει
  /// ώστε να τις καλύπτει όλες, και οι υπόλοιπες σβήνονται — μία κίνηση, μία
  /// αναίρεση. Στοιβαγμένες πόρτες δεν φαίνονται, αλλά θέλουν μία διαγραφή η
  /// καθεμιά.
  Future<void> addOpening(int wallId, double start, double end) =>
      addOpenings([(wallId: wallId, start: start, end: end)]);

  /// Η ίδια πόρτα σε πολλούς τοίχους μαζί — ο διπλός τοίχος, όπου ένα
  /// σύρσιμο ανοίγει και τον παχύ και τον λεπτό από κάτω — ως **μία** κίνηση.
  /// Σε κάθε τοίχο ισχύει χωριστά ο κανόνας του [addOpening].
  Future<void> addOpenings(
    List<({int wallId, double start, double end})> cuts,
  ) async {
    if (cuts.isEmpty) return;
    final inserts = <FloorPlanElement>[];
    final mergedBefore = <FloorPlanElement>[];
    final mergedAfter = <FloorPlanElement>[];
    for (final cut in cuts) {
      final draft = FloorPlanElement(
        id: 0,
        floorId: floorId,
        kind: FloorPlanElementKind.opening,
        points: [Offset(cut.start, 0), Offset(cut.end, 0)],
        parentId: cut.wallId,
      );
      final group = stackedOpeningGroups([
        for (final e in _elements)
          if (e.kind == FloorPlanElementKind.opening &&
              e.parentId == cut.wallId)
            e,
        draft,
      ]).where((g) => g.any((o) => identical(o, draft))).firstOrNull;
      if (group == null) {
        inserts.add(draft);
      } else {
        mergedBefore.addAll(group.where((o) => o.id > 0));
        mergedAfter.add(mergedOpening(group));
      }
    }
    await _run(() async {
      final stored = <FloorPlanElement>[];
      for (final d in inserts) {
        stored.add(d.copyWith(id: await _repo.insertElement(d)));
      }
      var merged = _PlanChange(before: mergedBefore, after: mergedAfter);
      if (mergedBefore.isEmpty) {
        await _refreshElements();
      } else {
        merged = await _apply(merged);
      }
      _record(
        _PlanChange(before: merged.before, after: [...stored, ...merged.after]),
      );
    });
  }

  /// Ενώνει τις πόρτες που βρέθηκαν στοιβαγμένες στο άνοιγμα του ορόφου —
  /// γεννήθηκαν πριν η νέα πόρτα αρχίσει να ενώνεται με τις υπάρχουσες. Δεν
  /// αλλάζει τίποτα ορατό, οπότε δεν μπαίνει στην αναίρεση· γράφεται όμως στο
  /// Ιστορικό, όπως κάθε αλλαγή του χάρτη.
  Future<void> _mergeStackedOpenings() async {
    final groups = stackedOpeningGroups(_elements);
    if (groups.isEmpty) return;
    final applied = await _apply(
      _PlanChange(
        before: [for (final g in groups) ...g],
        after: [for (final g in groups) mergedOpening(g)],
      ),
    );
    _auditChange(applied);
  }

  /// Νέος χώρος με γωνίες [corners] — τμήμα **ή** ελεύθερο όνομα.
  Future<void> addRoom(
    List<Offset> corners, {
    String? name,
    int? departmentId,
  }) async {
    if (corners.length < 3) return;
    await _add([
      FloorPlanElement(
        id: 0,
        floorId: floorId,
        kind: FloorPlanElementKind.room,
        points: corners,
      ).withRoomIdentity(name: name, departmentId: departmentId),
    ]);
  }

  /// Αλλάζει το τμήμα ή το όνομα ενός υπάρχοντος χώρου.
  Future<void> renameRoom(int id, {String? name, int? departmentId}) async {
    final old = elementById(id);
    if (old == null || old.kind != FloorPlanElementKind.room) return;
    await _replace([
      old.withRoomIdentity(name: name, departmentId: departmentId),
    ]);
  }

  Future<void> addText(Offset center, String text, double sizeCm) async {
    final content = text.trim();
    if (content.isEmpty) return;
    await _add([
      FloorPlanElement(
        id: 0,
        floorId: floorId,
        kind: FloorPlanElementKind.text,
        points: [center],
        name: content,
        fontSize: sizeCm,
      ),
    ]);
  }

  /// Αλλάζει το περιεχόμενο, το μέγεθος και —αν δοθεί [center]— τη θέση ενός
  /// κειμένου, σε μία κίνηση αναίρεσης. Κείμενο που έμεινε άδειο διαγράφεται
  /// — και επιστρέφει με την αναίρεση.
  Future<void> updateText(
    int id,
    String text,
    double sizeCm, {
    Offset? center,
  }) async {
    final old = elementById(id);
    final content = text.trim();
    if (old == null || old.kind != FloorPlanElementKind.text) return;
    if (content.isEmpty) {
      await _run(() async {
        final removed = await _repo.deleteElements({id});
        if (removed.isEmpty) return;
        _record(_PlanChange(before: removed));
        _selected = _selected.difference({id});
        await _refreshElements();
      });
      return;
    }
    await _replace([
      old.copyWith(
        name: content,
        fontSize: sizeCm,
        points: center == null ? null : [center],
      ),
    ]);
  }

  /// Γραμμή διάστασης από το [a] στο [b], σε απόσταση που ορίζει το [offset].
  Future<void> addDimension(Offset a, Offset b, Offset offset) async {
    if ((b - a).distance < 1) return;
    await _add([
      FloorPlanElement(
        id: 0,
        floorId: floorId,
        kind: FloorPlanElementKind.dimension,
        points: [a, b, offset],
      ),
    ]);
  }

  // ── Αντικείμενα ───────────────────────────────────────────────────────

  /// Νέο αντικείμενο του είδους [kindId] με κέντρο [center] — και μέγεθος
  /// [size] για έπιπλο. Επιστρέφει το αντικείμενο όπως γράφτηκε.
  Future<FloorPlanObject?> addObject(
    int kindId,
    Offset center, {
    Size? size,
  }) async {
    final repo = _objectsRepo;
    if (repo == null) return null;
    final isOutlet = _kinds[kindId]?.symbol?.isOutlet ?? false;
    var draft = FloorPlanObject(
      id: 0,
      floorId: floorId,
      kindId: kindId,
      // Η πρίζα κουμπώνει στον πλησιέστερο τοίχο, αν υπάρχει κοντά.
      center: isOutlet
          ? snapToNearestWall(center, wallSegments, kFloorPlanOutletSnapCm)
          : center,
      size: size,
      // Η καμπίνα ξέρει από την αρχή πόσα U έχει, ώστε να μην αλλάξει
      // μέγεθος αν αλλάξει κάποτε η προεπιλογή.
      rackUnits: (_kinds[kindId]?.symbol?.isCabinet ?? false)
          ? kFloorPlanDefaultCabinetUnits
          : null,
      // Οι νέες καμπίνες αριθμούν από κάτω, όπως του νοσοκομείου (απόφαση
      // 13/11/2026)· οι παλιές κρατούν την αρίθμηση που είχαν.
      rackFromBottom: _kinds[kindId]?.symbol?.isCabinet ?? false,
    );
    // Ό,τι μπαίνει πάνω σε τοίχο σπρώχνεται έξω· αν δεν χωρά, δεν μπαίνει.
    final settled = _settleInWalls(after: _elements, moved: [draft]);
    if (settled == null) {
      onError(kNoRoomOutsideWallsMessage);
      return null;
    }
    draft = settled.objects.single;
    FloorPlanObject? stored;
    await _run(() async {
      final id = await repo.insertObject(draft);
      stored = draft.copyWith(id: id);
      final ports = await _defaultPortsOf(stored!);
      _record(_PlanChange(objectsAfter: [stored!], portsAfter: ports));
      _objects = [..._objects, stored!];
      if (ports.isNotEmpty) await _reloadPorts();
    });
    return stored;
  }

  /// Οι θύρες που έχει ένα αντικείμενο από τη γέννησή του.
  Future<List<FloorPlanPort>> _defaultPortsOf(FloorPlanObject object) async {
    final portsRepo = _portsRepo;
    final count = floorPlanDefaultPortCount(_kinds[object.kindId]);
    if (portsRepo == null || count == 0) return const [];
    return portsRepo.insertPorts([
      for (var n = 1; n <= count; n++)
        FloorPlanPort(id: 0, objectId: object.id, number: n),
    ]);
  }

  /// Αλλάζει όνομα, μοντέλο, IP, στοιχεία Lansweeper και σημειώσεις — μία
  /// κίνηση αναίρεσης. Τίποτα δεν γράφεται όταν τίποτα δεν άλλαξε.
  Future<void> updateObjectDetails(
    int id, {
    String? name,
    String? model,
    String? ip,
    String? lansweeperName,
    int? lansweeperAssetId,
    String? notes,
    String? portSeparator,
  }) async {
    final old = objectById(id);
    if (old == null) return;
    final next = old
        .withDetails(
          name: name,
          ip: ip,
          lansweeperName: lansweeperName,
          lansweeperAssetId: lansweeperAssetId,
          model: model,
          notes: notes,
        )
        // `null` = αυτόματο· κενό = χωρίς διαχωριστικό. Γράφεται όπως ήρθε.
        .withPortSeparator(portSeparator);
    if (next.name == old.name &&
        next.ip == old.ip &&
        next.lansweeperName == old.lansweeperName &&
        next.lansweeperAssetId == old.lansweeperAssetId &&
        next.model == old.model &&
        next.notes == old.notes &&
        next.portSeparator == old.portSeparator) {
      return;
    }
    await _replaceObjects([next]);
  }

  // ── Καμπίνες ──────────────────────────────────────────────────────────

  /// Ό,τι είναι μέσα στην καμπίνα [cabinetId], από πάνω προς τα κάτω.
  List<FloorPlanObject> cabinetContents(int cabinetId) =>
      floorPlanCabinetContents(cabinetId, objects);

  String _objectLabel(FloorPlanObject o) {
    final name = o.name?.trim() ?? '';
    return name.isNotEmpty ? name : (_kinds[o.kindId]?.name ?? 'Αντικείμενο');
  }

  FloorPlanObject? _cabinetOf(FloorPlanObject? o) {
    final id = o?.cabinetId;
    return id == null ? null : objectById(id);
  }

  /// Νέο αντικείμενο του είδους [kindId] μέσα στην καμπίνα [cabinetId], στο
  /// πρώτο ελεύθερο U από πάνω. Χωρίς ελεύθερο U δεν μπαίνει τίποτα και ο
  /// χρήστης το μαθαίνει.
  Future<FloorPlanObject?> addToCabinet(
    int cabinetId,
    int kindId, {
    int? atU,
  }) async {
    final repo = _objectsRepo;
    final cabinet = objectById(cabinetId);
    if (repo == null || cabinet == null) return null;
    final units = floorPlanCabinetUnits(cabinet);
    final contents = cabinetContents(cabinetId);
    final int? u;
    if (atU == null) {
      u = floorPlanFirstFreeRackU(units: units, contents: contents);
    } else {
      // Ζητήθηκε συγκεκριμένο U: μπαίνει μόνο αν είναι ακόμη ελεύθερο —
      // κατειλημμένη θέση δεν σπρώχνει ό,τι υπάρχει εκεί.
      final fits = floorPlanRackFits(
        units: units,
        contents: contents,
        u: atU,
        height: 1,
      );
      if (!fits) {
        onError(
          'Το ${floorPlanCabinetRackLabel(cabinet, atU)} δεν είναι πια '
          'ελεύθερο.',
        );
        return null;
      }
      u = atU;
    }
    if (u == null) {
      onError('Η καμπίνα «${_objectLabel(cabinet)}» δεν έχει ελεύθερο U.');
      return null;
    }
    final draft = FloorPlanObject(
      id: 0,
      floorId: floorId,
      kindId: kindId,
      center: cabinet.center,
      cabinetId: cabinetId,
      rackU: u,
    );
    FloorPlanObject? stored;
    await _run(() async {
      final id = await repo.insertObject(draft);
      stored = draft.copyWith(id: id);
      final ports = await _defaultPortsOf(stored!);
      _record(_PlanChange(objectsAfter: [stored!], portsAfter: ports));
      _objects = [..._objects, stored!];
      if (ports.isNotEmpty) await _reloadPorts();
    });
    return stored;
  }

  /// Το αντικείμενο [id] στη θέση [u] της καμπίνας του. Δύο αντικείμενα δεν
  /// πιάνουν το ίδιο U: όταν δεν χωρά, μένει όπου ήταν.
  Future<bool> moveInCabinet(int id, int u) async {
    final object = objectById(id);
    final cabinet = _cabinetOf(object);
    if (object == null || cabinet == null) return false;
    if (object.rackU == u) return true;
    final fits = floorPlanRackFits(
      units: floorPlanCabinetUnits(cabinet),
      contents: cabinetContents(cabinet.id),
      u: u,
      height: object.heightU,
      exceptId: id,
    );
    if (!fits) {
      onError(
        '«${_objectLabel(object)}» δεν χωρά στο '
        '${floorPlanCabinetRackLabel(cabinet, u)}: πιάνεται ή ξεπερνά '
        'το κάτω μέρος της καμπίνας.',
      );
      return false;
    }
    await _replaceObjects([
      object.withRack(
        cabinetId: cabinet.id,
        rackU: u,
        rackUnits: object.rackUnits,
      ),
    ]);
    return true;
  }

  /// Πόσα U πιάνει το [id] μέσα στην καμπίνα του. Μεγαλώνει προς τα κάτω·
  /// αν πατά κάτι ή βγαίνει έξω, δεν αλλάζει.
  Future<bool> setRackHeight(int id, int height) async {
    final object = objectById(id);
    final cabinet = _cabinetOf(object);
    if (object == null || cabinet == null || height < 1) return false;
    if (object.heightU == height) return true;
    final u = object.rackU ?? 1;
    final units = floorPlanCabinetUnits(cabinet);
    final fits = floorPlanRackFits(
      units: units,
      contents: cabinetContents(cabinet.id),
      u: u,
      height: height,
      exceptId: id,
    );
    if (!fits) {
      onError(
        u + height - 1 > units
            ? '«${_objectLabel(object)}» με $height U ξεπερνά το κάτω μέρος '
                  'της καμπίνας (${floorPlanCabinetRackLabel(cabinet, units)}).'
            : '«${_objectLabel(object)}» με $height U πατά πάνω σε άλλο '
                  'αντικείμενο.',
      );
      return false;
    }
    await _replaceObjects([
      object.withRack(
        cabinetId: cabinet.id,
        rackU: u,
        rackUnits: height == 1 ? null : height,
      ),
    ]);
    return true;
  }

  /// Βγάζει το [id] από την καμπίνα του και το αφήνει δίπλα της στον χάρτη.
  Future<void> takeOutOfCabinet(int id) async {
    final object = objectById(id);
    if (object == null || !object.inCabinet) return;
    final cabinet = _cabinetOf(object);
    final beside = cabinet == null
        ? object.center
        : floorPlanBesideCabinet(
            cabinet.center,
            floorPlanObjectSize(cabinet, _kinds[cabinet.kindId]?.symbol),
            cabinet.rotationDegrees,
          );
    // Το stack ζει μέσα σε μία καμπίνα: όποιο βγαίνει, βγαίνει και από αυτό.
    final leaving = floorPlanStackLeave(object, _objects);
    await _replaceObjects([
      object
          .withRack(
            cabinetId: null,
            rackU: null,
            rackUnits: null,
            center: beside,
          )
          .withStack(stackId: null, stackUnit: null),
      for (final o in leaving)
        if (o.id != object.id) o,
    ]);
  }

  /// Αλλάζει πόσα U έχει η καμπίνα — και με περιεχόμενο μέσα. Δεν μικραίνει
  /// κάτω από ό,τι έχει: τότε λέει τι εμποδίζει, για να μετακινηθεί πρώτα.
  Future<bool> setCabinetUnits(int cabinetId, int units) async {
    final cabinet = objectById(cabinetId);
    if (cabinet == null) return false;
    if (units < 1 || units > kFloorPlanMaxCabinetUnits) {
      onError('Η καμπίνα δέχεται από 1 ως $kFloorPlanMaxCabinetUnits U.');
      return false;
    }
    final oldUnits = floorPlanCabinetUnits(cabinet);
    if (oldUnits == units) return true;
    final contents = cabinetContents(cabinetId);
    // Ό,τι αριθμεί από κάτω κρατά τους αριθμούς του: τα U μπαίνουν ή φεύγουν
    // από την κορυφή, άρα οι θέσεις (που μετρούν από πάνω) μετατοπίζονται.
    // Ό,τι αριθμεί από πάνω αλλάζει στη βάση, και οι θέσεις μένουν.
    final shift = cabinet.rackFromBottom ? units - oldUnits : 0;
    final blocking = cabinet.rackFromBottom
        ? [
            for (final o in contents)
              if ((o.rackU ?? 1) + shift < 1) o,
          ]
        : floorPlanContentsBeyond(units, contents);
    if (blocking.isNotEmpty) {
      final names = [
        for (final o in blocking)
          '«${_objectLabel(o)}» '
              '(${floorPlanCabinetRackLabel(cabinet, o.rackU ?? 1, height: o.heightU)})',
      ].join(', ');
      onError(
        cabinet.rackFromBottom
            ? 'Η καμπίνα δεν μικραίνει σε $units U: πιο πάνω βρίσκονται '
                  '$names. Μετακινήστε τα πρώτα πιο κάτω.'
            : 'Η καμπίνα δεν μικραίνει σε $units U: πιο κάτω βρίσκονται '
                  '$names. Μετακινήστε τα πρώτα πιο πάνω.',
      );
      return false;
    }
    await _replaceObjects([
      cabinet.withRack(
        cabinetId: cabinet.cabinetId,
        rackU: cabinet.rackU,
        rackUnits: units,
      ),
      if (shift != 0)
        for (final o in contents)
          o.withRack(
            cabinetId: o.cabinetId,
            rackU: (o.rackU ?? 1) + shift,
            rackUnits: o.rackUnits,
          ),
    ]);
    return true;
  }

  /// Η καμπίνα [cabinetId] αριθμεί τα U της από κάτω ([fromBottom]) ή από
  /// πάνω. Καμία συσκευή δεν μετακινείται· αλλάζουν μόνο οι αριθμοί.
  Future<void> setCabinetRackFromBottom(int cabinetId, bool fromBottom) async {
    final cabinet = objectById(cabinetId);
    if (cabinet == null || cabinet.rackFromBottom == fromBottom) return;
    await _replaceObjects([cabinet.withRackFromBottom(fromBottom)]);
  }

  /// Σβήνει τα αντικείμενα [ids] (π.χ. από τη λίστα της καμπίνας) — μία
  /// κίνηση αναίρεσης.
  Future<void> deleteObjects(Set<int> ids) async {
    final repo = _objectsRepo;
    if (repo == null || ids.isEmpty) return;
    await _run(() async {
      final removed = await repo.deleteObjects(ids);
      if (removed.isEmpty) return;
      final removedPorts = await _deletePortsOf(removed);
      _record(
        _PlanChange(
          objectsBefore: removed,
          portsBefore: removedPorts.ports,
          cablesBefore: removedPorts.cables,
        ),
      );
      _selectedObjects = _selectedObjects.difference({
        for (final o in removed) o.id,
      });
      await _refreshElements();
    });
  }

  // ── Κανένα αντικείμενο μέσα σε τοίχο ─────────────────────────────────

  /// Το μήνυμα όταν όσα κινούνται δεν χωρούν πουθενά εκεί που αφέθηκαν.
  static const String kNoRoomOutsideWallsMessage =
      'Δεν χωρά εκεί χωρίς να πατήσει σε τοίχο ή σε πόρτα· έμεινε στη θέση '
      'του.';

  /// Το αποτύπωμα του αντικειμένου [o] που ο τοίχος δεν δέχεται· `null` για
  /// ό,τι εξαιρείται: η πρίζα, που ζει πάνω στον τοίχο, και ό,τι είναι μέσα
  /// σε καμπίνα, που δεν είναι στον χάρτη.
  List<Offset>? _footprintOf(FloorPlanObject o) {
    if (o.inCabinet) return null;
    final symbol = _kinds[o.kindId]?.symbol;
    if (symbol?.isOutlet ?? false) return null;
    return rotatedRectCorners(
      o.center,
      floorPlanObjectSize(o, symbol),
      o.rotationDegrees,
    );
  }

  static List<Offset> _placementFootprint(FloorPlanPlacement p) =>
      rotatedRectCorners(
        p.center,
        const Size.square(kFloorPlanSymbolSizeCm),
        p.rotationDegrees,
      );

  /// Τα σώματα των τοίχων ανάμεσα στα [elements] — ολόκληρα, μαζί με τις
  /// πόρτες τους.
  static List<List<Offset>> _wallBodiesOf(
    Iterable<FloorPlanElement> elements,
  ) => floorPlanWallBodies([
    for (final e in elements)
      if (e.kind == FloorPlanElementKind.wall && e.points.length >= 2)
        FloorPlanSegment.ofWall(e),
  ]);

  /// Η **μία** πύλη του κανόνα «κανένα αντικείμενο μέσα σε τοίχο» για κάθε
  /// κίνηση που γράφεται, με τα στοιχεία του σχεδίου όπως θα είναι μετά
  /// ([after]):
  ///
  /// - όσα **κινήθηκαν** ([moved], [movedPlacements]) σπρώχνονται **όλα μαζί**
  ///   έξω από τους τοίχους, ώστε το γραφείο να μη χάσει ό,τι έχει επάνω·
  /// - όσα **δεν** κινήθηκαν αλλά βρέθηκαν μέσα σε τοίχο που ήρθε πάνω τους
  ///   σπρώχνονται το καθένα στην πλευρά του· αν δεν χωρούν, μένουν·
  /// - ό,τι καθόταν ήδη σε τοίχο και δεν κινήθηκε μένει όπως είναι.
  ///
  /// Επιστρέφει όσα κινήθηκαν (σπρωγμένα) και, μετά από αυτά, όσα έσπρωξε
  /// ο τοίχος· `null` όταν όσα κινήθηκαν δεν χωρούν πουθενά εκεί γύρω.
  ({List<FloorPlanObject> objects, List<FloorPlanPlacement> placements})?
  _settleInWalls({
    required List<FloorPlanElement> after,
    List<FloorPlanObject> moved = const [],
    List<FloorPlanPlacement> movedPlacements = const [],
  }) {
    final bodies = _wallBodiesOf(after);
    final footprints = [
      for (final o in moved) ?_footprintOf(o),
      for (final p in movedPlacements) _placementFootprint(p),
    ];
    final shift = footprints.isEmpty
        ? Offset.zero
        : floorPlanWallClearance(footprints, bodies);
    if (shift == null) return null;
    final objects = [
      for (final o in moved)
        shift != Offset.zero && _footprintOf(o) != null
            ? translateFloorPlanObject(o, shift)
            : o,
    ];
    final placements = [
      for (final p in movedPlacements)
        shift == Offset.zero ? p : p.copyWith(center: p.center + shift),
    ];

    // Ο τοίχος που ήρθε πάνω σε ό,τι δεν κινήθηκε.
    if (!_wallsDiffer(after)) {
      return (objects: objects, placements: placements);
    }
    final before = _wallBodiesOf(_elements);
    Offset? pushOf(List<Offset> footprint) {
      if (!floorPlanFootprintInWalls(footprint, bodies)) return null;
      if (floorPlanFootprintInWalls(footprint, before)) return null;
      return floorPlanWallClearance([footprint], bodies);
    }

    final movedIds = {for (final o in moved) o.id};
    for (final o in _objects) {
      if (movedIds.contains(o.id)) continue;
      final footprint = _footprintOf(o);
      final push = footprint == null ? null : pushOf(footprint);
      if (push != null) objects.add(translateFloorPlanObject(o, push));
    }
    final movedPlacementIds = {for (final p in movedPlacements) p.id};
    for (final p in _placements) {
      if (movedPlacementIds.contains(p.id)) continue;
      final push = pushOf(_placementFootprint(p));
      if (push != null) placements.add(p.copyWith(center: p.center + push));
    }
    return (objects: objects, placements: placements);
  }

  /// Άλλαξε κάποιος τοίχος (θέση, μήκος, πάχος) ή προστέθηκε;
  bool _wallsDiffer(List<FloorPlanElement> after) {
    final before = {
      for (final e in _elements)
        if (e.kind == FloorPlanElementKind.wall) e.id: e,
    };
    for (final e in after) {
      if (e.kind != FloorPlanElementKind.wall) continue;
      final old = before[e.id];
      if (old == null ||
          !_samePlace(e, old) ||
          old.wallThicknessCm != e.wallThicknessCm) {
        return true;
      }
    }
    return false;
  }

  /// Οι πρίζες που σύρθηκαν κουμπώνουν στον πλησιέστερο τοίχο, αν υπάρχει
  /// κοντά· αλλιώς μένουν εκεί που αφέθηκαν.
  List<FloorPlanObject> _snapOutletsToWalls(List<FloorPlanObject> moved) {
    final walls = wallSegments;
    return [
      for (final o in moved)
        (_kinds[o.kindId]?.symbol?.isOutlet ?? false) && !o.inCabinet
            ? o.copyWith(
                center: snapToNearestWall(
                  o.center,
                  walls,
                  kFloorPlanOutletSnapCm,
                ),
              )
            : o,
    ];
  }

  /// Τα αντικείμενα που η μετακίνηση άφησε **πάνω σε καμπίνα** μπαίνουν μέσα
  /// της, στο πρώτο ελεύθερο U· ό,τι δεν χωρά μένει εκεί που αφέθηκε.
  List<FloorPlanObject> _dropIntoCabinets(List<FloorPlanObject> moved) {
    final cabinets = [
      for (final v in buildFloorPlanObjectViews(_objects, _kinds))
        if (v.isCabinet && !_selectedObjects.contains(v.id)) v,
    ];
    if (cabinets.isEmpty) return moved;
    final filling = <int, List<FloorPlanObject>>{};
    final full = <String>{};
    final result = <FloorPlanObject>[];
    for (final o in moved) {
      final fits = _kinds[o.kindId]?.symbol?.fitsInCabinet ?? false;
      final target = fits && !o.inCabinet
          ? _smallestCabinetAt(o.center, cabinets)
          : null;
      final cabinet = target == null ? null : objectById(target.id);
      if (cabinet == null) {
        result.add(o);
        continue;
      }
      final inside = filling[cabinet.id] ??= cabinetContents(cabinet.id);
      final u = floorPlanFirstFreeRackU(
        units: floorPlanCabinetUnits(cabinet),
        contents: inside,
        height: o.heightU,
      );
      if (u == null) {
        full.add('«${_objectLabel(cabinet)}»');
        result.add(o);
        continue;
      }
      final placed = o.withRack(
        cabinetId: cabinet.id,
        rackU: u,
        rackUnits: o.rackUnits,
        center: cabinet.center,
      );
      inside.add(placed);
      result.add(placed);
    }
    if (full.isNotEmpty) {
      onError(
        'Η καμπίνα ${full.join(', ')} δεν έχει ελεύθερο U· το αντικείμενο '
        'έμεινε πάνω της στον χάρτη.',
      );
    }
    return result;
  }

  static FloorPlanObjectView? _smallestCabinetAt(
    Offset p,
    List<FloorPlanObjectView> cabinets,
  ) {
    FloorPlanObjectView? best;
    var area = double.infinity;
    for (final c in cabinets) {
      if (!polygonContains(c.corners, p)) continue;
      final a = c.size.width * c.size.height;
      if (a < area) {
        area = a;
        best = c;
      }
    }
    return best;
  }

  // ── Θύρες ─────────────────────────────────────────────────────────────

  /// Οι θύρες των σβησμένων αντικειμένων φεύγουν μαζί τους, με τα καλώδιά
  /// τους.
  Future<FloorPlanPortsRemoval> _deletePortsOf(
    List<FloorPlanObject> objects,
  ) async {
    final portsRepo = _portsRepo;
    if (portsRepo == null || objects.isEmpty) {
      return const (ports: <FloorPlanPort>[], cables: <FloorPlanCable>[]);
    }
    return portsRepo.deletePortsOfObjects([for (final o in objects) o.id]);
  }

  /// Πόσα καλώδια έχουν οι θύρες των [objects] — για την ερώτηση πριν σβηστεί
  /// μια καμπίνα.
  int cableCountOf(Iterable<FloorPlanObject> objects) =>
      _portCables.countTouching({for (final o in objects) o.id});

  FloorPlanPort? _portById(int id) {
    for (final p in _ports) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Το αυτόματο όνομα της θύρας [port].
  String portName(FloorPlanPort port) {
    final object = objectById(port.objectId);
    if (object == null) return 'Θύρα ${port.number}';
    return floorPlanObjectPortName(
      object: object,
      port: port,
      symbol: _kinds[object.kindId]?.symbol,
      objects: infoMaps.objects,
    );
  }

  // ── Stack ─────────────────────────────────────────────────────────────

  /// Το switch [objectId] ενώνεται με το [otherId] της ίδιας καμπίνας σε ένα
  /// stack — μία κίνηση αναίρεσης.
  Future<void> joinStack(int objectId, int otherId) async {
    final object = objectById(objectId);
    final other = objectById(otherId);
    if (object == null || other == null || object.id == other.id) return;
    final isSwitch =
        _kinds[object.kindId]?.symbol == FloorPlanSymbol.networkSwitch &&
        _kinds[other.kindId]?.symbol == FloorPlanSymbol.networkSwitch;
    if (!isSwitch || object.cabinetId != other.cabinetId) {
      onError('Σε stack ενώνονται μόνο switches της ίδιας καμπίνας.');
      return;
    }
    final changes = floorPlanStackJoin(object, other, _objects);
    if (changes.any((o) => (o.stackUnit ?? 1) > kFloorPlanMaxStackUnit)) {
      onError('Ένα stack έχει το πολύ $kFloorPlanMaxStackUnit μέλη.');
      return;
    }
    await _replaceObjects(changes);
  }

  /// Το [objectId] φεύγει από το stack του. Οι θύρες και τα καλώδιά του μένουν.
  Future<void> leaveStack(int objectId) async {
    final object = objectById(objectId);
    if (object == null) return;
    final changes = floorPlanStackLeave(object, _objects);
    if (changes.isNotEmpty) await _replaceObjects(changes);
  }

  /// Το [objectId] γίνεται μέλος [unit] του stack του· αν το μέλος υπάρχει, οι
  /// δύο ανταλλάσσουν αριθμούς.
  Future<void> setStackUnit(int objectId, int unit) async {
    final object = objectById(objectId);
    if (object == null || unit < 1 || unit > kFloorPlanMaxStackUnit) return;
    final changes = floorPlanStackSetUnit(object, unit, _objects);
    if (changes.isNotEmpty) await _replaceObjects(changes);
  }

  /// Νέο καλώδιο ανάμεσα στις μπροστινές πλευρές δύο θυρών — μία κίνηση
  /// αναίρεσης. Όταν δεν γίνεται, ο χρήστης μαθαίνει γιατί και επιστρέφεται
  /// `false`.
  Future<bool> addCable(int fromPortId, int toPortId) async {
    final from = _portById(fromPortId);
    final to = _portById(toPortId);
    if (from == null || to == null) return false;
    return _connect(from, to);
  }

  /// Καλώδιο προς το αντικείμενο [objectId] με μία θύρα. Όσα μπήκαν πριν
  /// γεννιούνται τα αντικείμενα με τη θύρα τους την αποκτούν τώρα, στην ίδια
  /// κίνηση.
  Future<bool> addCableToObject(int fromPortId, int objectId) async {
    final portsRepo = _portsRepo;
    final from = _portById(fromPortId);
    if (portsRepo == null || from == null) return false;
    final existing = portsOf(objectId);
    if (existing.isNotEmpty) return _connect(from, existing.first);
    var connected = false;
    await _run(() async {
      final inserted = await portsRepo.insertPorts([
        FloorPlanPort(id: 0, objectId: objectId, number: 1),
      ]);
      final cable = await portsRepo.connectPorts(
        from.id,
        kFloorPlanCableFront,
        inserted.single.id,
        kFloorPlanCableFront,
      );
      connected = cable != null;
      _record(_PlanChange(portsAfter: inserted, cablesAfter: [?cable]));
      await _reloadPorts();
      if (!connected) onError('Η αρχική θύρα έχει ήδη καλώδιο.');
    });
    return connected;
  }

  Future<bool> _connect(FloorPlanPort from, FloorPlanPort to) async {
    final portsRepo = _portsRepo;
    if (portsRepo == null) return false;
    final problem = floorPlanCableProblem(
      from: from,
      to: to,
      toSymbol: _kinds[objectById(to.objectId)?.kindId]?.symbol,
      toName: portName(to),
      frontTaken: _portCables.front.contains,
    );
    if (problem != null) {
      onError(problem);
      return false;
    }
    var connected = false;
    await _run(() async {
      final cable = await portsRepo.connectPorts(
        from.id,
        kFloorPlanCableFront,
        to.id,
        kFloorPlanCableFront,
      );
      if (cable == null) {
        onError('Η θύρα πιάστηκε στο μεταξύ.');
      } else {
        connected = true;
        _record(_PlanChange(cablesAfter: [cable]));
      }
      await _reloadPorts();
    });
    return connected;
  }

  /// Σύνδεση της θύρας [fromPortId] με τη θύρα [to] καμπίνας άλλου ορόφου —
  /// μία κίνηση αναίρεσης. Σε patch panel πιάνει την πίσω πλευρά, αλλού τη
  /// μπροστινή· ο τύπος ξεκινά ως οπτική ίνα, αφού αυτή ενώνει τους ορόφους.
  Future<bool> addCableToOtherFloor(
    int fromPortId,
    FloorPlanOtherFloorPort to,
  ) async {
    final portsRepo = _portsRepo;
    final from = _portById(fromPortId);
    if (portsRepo == null || from == null) return false;
    final fromSide = floorPlanOtherFloorSide(
      _kinds[objectById(from.objectId)?.kindId]?.symbol,
    );
    final fromTaken = fromSide == kFloorPlanCableBack
        ? _portCables.back
        : _portCables.front;
    if (fromTaken.contains(from.id)) {
      onError(
        fromSide == kFloorPlanCableBack
            ? 'Η πίσω πλευρά της αρχικής θύρας έχει ήδη καλώδιο.'
            : 'Η αρχική θύρα έχει ήδη καλώδιο.',
      );
      return false;
    }
    if (!to.free) {
      onError('Η θύρα του άλλου ορόφου έχει ήδη καλώδιο.');
      return false;
    }
    var connected = false;
    await _run(() async {
      final cable = await portsRepo.connectPorts(
        from.id,
        fromSide,
        to.port.id,
        floorPlanOtherFloorSide(to.symbol),
        type: kFloorPlanFiberCableType,
      );
      if (cable == null) {
        onError('Η θύρα πιάστηκε στο μεταξύ.');
      } else {
        connected = true;
        _record(_PlanChange(cablesAfter: [cable]));
      }
      await _reloadPorts();
    });
    return connected;
  }

  /// Ο τύπος του καλωδίου [cableId] γίνεται [type] (Cat 5e, Cat 6…) — μία
  /// κίνηση αναίρεσης. Τίποτα δεν γράφεται όταν δεν αλλάζει.
  Future<void> setCableType(int cableId, String? type) async {
    final portsRepo = _portsRepo;
    FloorPlanCableLine? line;
    for (final l in _portCables.lines) {
      if (l.cableId == cableId) line = l;
    }
    if (portsRepo == null || line == null) return;
    final old = line.cable;
    final next = old.withType(type);
    if (next.type == old.type) return;
    await _run(() async {
      await portsRepo.restoreCables([next]);
      _record(_PlanChange(cablesBefore: [old], cablesAfter: [next]));
      await _reloadPorts();
    });
  }

  /// Αφαιρεί το καλώδιο [cableId] — μία κίνηση αναίρεσης.
  Future<void> removeCable(int cableId) async {
    final portsRepo = _portsRepo;
    if (portsRepo == null) return;
    await _run(() async {
      final removed = await portsRepo.deleteCables([cableId]);
      if (removed.isEmpty) return;
      _record(_PlanChange(cablesBefore: removed));
      await _reloadPorts();
    });
  }

  /// Αποθηκεύει το πλαίσιο της πρίζας [objectId]: πλήθος θυρών, γραμμένα
  /// ονόματα, σύνδεση με patch panel και τι είναι συνδεδεμένο — **μία** κίνηση
  /// αναίρεσης.
  Future<void> saveOutlet(
    int objectId,
    List<FloorPlanOutletPortDraft> drafts,
  ) async {
    final portsRepo = _portsRepo;
    if (portsRepo == null || objectById(objectId) == null) return;
    final existing = portsOf(objectId);
    final change = floorPlanOutletChange(
      objectId: objectId,
      existing: existing,
      patchPortOfOutletPort: {
        for (final l in _portLinks) l.outletPortId: l.patchPortId,
      },
      drafts: drafts,
      cableTypeOfOutletPort: {
        for (final p in existing)
          p.id: _portCables.lineAt(p.id, kFloorPlanCableFront)?.type,
      },
    );
    if (change.isEmpty) return;
    await _run(() async {
      final disconnected = await portsRepo.deleteCablesOfPorts(
        change.disconnect,
      );
      final removal = await portsRepo.deletePorts([
        for (final p in change.remove) p.id,
      ]);
      final inserted = await portsRepo.insertPorts(change.insert);
      await portsRepo.restorePorts(change.update);
      final idOfNumber = {
        for (final p in [...existing, ...inserted]) p.number: p.id,
      };
      final connected = <FloorPlanCable>[];
      final taken = <int>[];
      for (final c in change.connect) {
        final cable = await portsRepo.connectOutletPort(
          idOfNumber[c.number]!,
          c.patchPortId,
          type: c.type,
        );
        if (cable == null) {
          taken.add(c.number);
        } else {
          connected.add(cable);
        }
      }
      final retypedBefore = <FloorPlanCable>[];
      final retypedAfter = <FloorPlanCable>[];
      for (final r in change.retype) {
        final old = _portCables.lineAt(r.outletPortId, kFloorPlanCableFront);
        if (old == null) continue;
        retypedBefore.add(old.cable);
        retypedAfter.add(old.cable.withType(r.type));
      }
      await portsRepo.restoreCables(retypedAfter);
      final updatedIds = {for (final p in change.update) p.id};
      _record(
        _PlanChange(
          portsBefore: [
            ...removal.ports,
            for (final p in existing)
              if (updatedIds.contains(p.id)) p,
          ],
          portsAfter: [...inserted, ...change.update],
          cablesBefore: [...disconnected, ...removal.cables, ...retypedBefore],
          cablesAfter: [...connected, ...retypedAfter],
        ),
      );
      await _reloadPorts();
      if (taken.isNotEmpty) {
        onError(
          'Η θύρα ${taken.join(', ')} της πρίζας έμεινε χωρίς σύνδεση: η θύρα '
          'του patch panel που διαλέξατε πιάστηκε στο μεταξύ.',
        );
      }
    });
  }

  /// Οι ομάδες θυρών του [objectId] όπως είναι τώρα, με το πλήθος της
  /// καθεμιάς — η αφετηρία της φόρμας.
  List<FloorPlanPortGroupSpec> portGroupsOf(int objectId) {
    final object = objectById(objectId);
    if (object == null) return const [];
    return floorPlanCurrentPortGroups(object.portGroups, portsOf(objectId));
  }

  ({
    List<FloorPlanPort> add,
    List<FloorPlanPort> remove,
    List<FloorPlanPort> update,
  })?
  _portGroupsChange(int objectId, List<FloorPlanPortGroupSpec> specs) {
    final object = objectById(objectId);
    if (object == null) return null;
    return floorPlanPortGroupsChange(
      objectId: objectId,
      existing: portsOf(objectId),
      oldGroups: object.portGroups,
      specs: specs,
    );
  }

  /// Οι θύρες που θα έφευγαν αν οι ομάδες του [objectId] γίνονταν [specs] και
  /// έχουν καλώδιο — γι' αυτές ρωτά η οθόνη πριν.
  List<FloorPlanPort> cabledPortsRemovedBy(
    int objectId,
    List<FloorPlanPortGroupSpec> specs,
  ) => [
    for (final p in _portGroupsChange(objectId, specs)?.remove ?? const [])
      if (_occupiedPorts.contains(p.id)) p,
  ];

  /// Οι ομάδες θυρών του [objectId] γίνονται [specs]: στοιχεία ομάδων, νέες
  /// θύρες, όσες περισσεύουν φεύγουν με τα καλώδιά τους, και όσες αλλάζουν
  /// αριθμό κρατούν καλώδιο και γραμμένο όνομα. **Μία** κίνηση αναίρεσης.
  Future<void> setPortGroups(
    int objectId,
    List<FloorPlanPortGroupSpec> specs,
  ) async {
    final portsRepo = _portsRepo;
    final objectsRepo = _objectsRepo;
    final object = objectById(objectId);
    if (portsRepo == null || objectsRepo == null || object == null) return;
    if (specs.isEmpty || specs.length > kFloorPlanMaxPortGroups) {
      onError('Οι ομάδες θυρών είναι από 1 ως $kFloorPlanMaxPortGroups.');
      return;
    }
    if (specs.any((g) => g.count < 0 || g.count > kFloorPlanMaxPorts)) {
      onError('Οι θύρες κάθε ομάδας είναι από 0 ως $kFloorPlanMaxPorts.');
      return;
    }
    final isSwitch =
        _kinds[object.kindId]?.symbol == FloorPlanSymbol.networkSwitch;
    final groups = [
      for (final (i, spec) in specs.indexed)
        // Το Gi της πρώτης ομάδας ενός switch είναι η προεπιλογή: δεν
        // γράφεται, ώστε να μη μοιάζει με αλλαγή.
        i == 0 && isSwitch && spec.group.prefix == kFloorPlanDefaultPortType
            ? FloorPlanPortGroup(speed: spec.group.speed)
            : spec.group,
    ];
    final next = object.withPortGroups(groups);
    final objectChanged =
        next.portType != object.portType ||
        next.portGroupsData != object.portGroupsData;
    final change = _portGroupsChange(objectId, specs)!;
    if (!objectChanged &&
        change.add.isEmpty &&
        change.remove.isEmpty &&
        change.update.isEmpty) {
      return;
    }
    final updatedIds = {for (final p in change.update) p.id};
    final oldOfUpdated = [
      for (final p in portsOf(objectId))
        if (updatedIds.contains(p.id)) p,
    ];
    await _run(() async {
      if (objectChanged) await objectsRepo.restoreObjects([next]);
      final removed = await portsRepo.deletePorts([
        for (final p in change.remove) p.id,
      ]);
      await portsRepo.restorePorts(change.update);
      final added = await portsRepo.insertPorts(change.add);
      _record(
        _PlanChange(
          objectsBefore: [if (objectChanged) object],
          objectsAfter: [if (objectChanged) next],
          portsBefore: [...removed.ports, ...oldOfUpdated],
          portsAfter: [...added, ...change.update],
          cablesBefore: removed.cables,
        ),
      );
      await _refreshElements();
    });
  }

  /// Το [objectId] αποκτά [count] θύρες στην πρώτη του ομάδα — οι υπόλοιπες
  /// ομάδες μένουν ως έχουν. Για τα patch panel, που έχουν πάντα μία.
  Future<void> setPortCount(int objectId, int count) async {
    final groups = portGroupsOf(objectId);
    if (groups.isEmpty) return;
    await setPortGroups(objectId, [
      (source: 0, count: count, group: groups.first.group),
      ...groups.skip(1),
    ]);
  }

  /// Τα γραμμένα ονόματα θυρών όλου του κτιρίου.
  List<FloorPlanWrittenPortName> _writtenNames = const [];

  /// Η θύρα του κτιρίου που έχει ήδη το γραμμένο όνομα [name], εκτός από τις
  /// [exceptPortIds]· `null` όταν καμία. Μόνο για προειδοποίηση.
  FloorPlanWrittenPortName? writtenNameClash(
    String name, {
    Set<int> exceptPortIds = const {},
  }) => floorPlanWrittenNameClash(
    name,
    _writtenNames,
    exceptPortIds: exceptPortIds,
  );

  /// Το γραμμένο όνομα της θύρας [portId] — ό,τι γράφει πραγματικά η
  /// ετικέτα. Κενό το σβήνει. Με [continuePattern] οι επόμενες θύρες της
  /// ίδιας συσκευής που δεν έχουν όνομα το παίρνουν από το μοτίβο
  /// («MC.2.N01» → «MC.2.N02» …). Όλα μία κίνηση αναίρεσης.
  Future<void> setPortWrittenName(
    int portId,
    String? name, {
    bool continuePattern = false,
  }) async {
    final portsRepo = _portsRepo;
    FloorPlanPort? old;
    for (final p in _ports) {
      if (p.id == portId) old = p;
    }
    if (portsRepo == null || old == null) return;
    final next = old.withWrittenName(name);
    final before = <FloorPlanPort>[];
    final after = <FloorPlanPort>[];
    if (next.writtenName != old.writtenName) {
      before.add(old);
      after.add(next);
    }
    final seed = next.writtenName;
    if (continuePattern && seed != null) {
      final plan = floorPlanPatternFill(seed: seed, from: old, ports: _ports);
      for (final f in plan.fill) {
        before.add(f.port);
        after.add(f.port.withWrittenName(f.name));
      }
    }
    if (after.isEmpty) return;
    await _run(() async {
      await portsRepo.restorePorts(after);
      _record(_PlanChange(portsBefore: before, portsAfter: after));
      await _reloadPorts();
    });
  }

  // ── Θέσεις του Καταλόγου ──────────────────────────────────────────────

  /// Οι θέσεις της εγγραφής [entry] σε όλους τους ορόφους.
  List<FloorPlanPlacement> placementsOf(FloorPlanCatalogEntry entry) => [
    for (final p in _allPlacements)
      if (p.type == entry.type && p.entityId == entry.entityId) p,
  ];

  /// Τοποθετεί την [entry] στο [center] αυτού του ορόφου. Τηλέφωνο ή
  /// εξοπλισμός που έχει ήδη θέση **μεταφέρεται** — η ερώτηση γίνεται πριν,
  /// από την οθόνη. Μία κίνηση αναίρεσης.
  Future<FloorPlanPlacement?> placeEntry(
    FloorPlanCatalogEntry entry,
    Offset center,
  ) async {
    final repo = _placementsRepo;
    if (repo == null) return null;
    final existing = entry.type.single ? placementsOf(entry) : const [];
    // Ό,τι μπαίνει πάνω σε τοίχο σπρώχνεται έξω· αν δεν χωρά, δεν μπαίνει.
    final footprint = _placementFootprint(
      FloorPlanPlacement(
        id: 0,
        type: entry.type,
        entityId: entry.entityId,
        floorId: floorId,
        center: center,
        rotationDegrees: existing.isEmpty ? 0 : existing.first.rotationDegrees,
      ),
    );
    final shift = floorPlanWallClearance([footprint], _wallBodiesOf(_elements));
    if (shift == null) {
      onError(kNoRoomOutsideWallsMessage);
      return null;
    }
    final at = center + shift;
    FloorPlanPlacement? stored;
    await _run(() async {
      if (existing.isNotEmpty) {
        final moved = existing.first.copyWith(floorId: floorId, center: at);
        await repo.restorePlacements([moved]);
        _record(
          _PlanChange(
            placementsBefore: [existing.first],
            placementsAfter: [moved],
          ),
        );
        stored = moved;
      } else {
        final draft = FloorPlanPlacement(
          id: 0,
          type: entry.type,
          entityId: entry.entityId,
          floorId: floorId,
          center: at,
        );
        final id = await repo.insertPlacement(draft);
        stored = draft.copyWith(id: id);
        _record(_PlanChange(placementsAfter: [stored!]));
      }
      await _refreshElements();
    });
    return stored;
  }

  FloorPlanPlacement? placementById(int id) {
    for (final p in _placements) {
      if (p.id == id) return p;
    }
    return null;
  }

  FloorPlanObject? objectById(int id) {
    for (final o in _objects) {
      if (o.id == id) return o;
    }
    return null;
  }

  FloorPlanElement? elementById(int id) {
    for (final e in _elements) {
      if (e.id == id) return e;
    }
    return null;
  }

  List<FloorPlanElement> get rooms => [
    for (final e in elements)
      if (e.kind == FloorPlanElementKind.room && e.points.length >= 3) e,
  ];

  List<FloorPlanElement> get texts => [
    for (final e in elements)
      if (e.kind == FloorPlanElementKind.text && e.points.isNotEmpty) e,
  ];

  List<FloorPlanElement> get dimensions => [
    for (final e in elements)
      if (e.kind == FloorPlanElementKind.dimension && e.points.length >= 3) e,
  ];

  // ── Επιλογή: μετακίνηση, περιστροφή, διαγραφή ─────────────────────────

  /// Μετακινεί την επιλογή κατά [delta] **μόνο στην οθόνη** — όσο κρατά το
  /// σύρσιμο. Η εγγραφή γίνεται με [commitPreview].
  void previewMove(Offset delta) {
    _preview = {
      for (final e in _elements)
        if (_selected.contains(e.id)) e.id: translateElement(e, delta),
    };
    _objectPreview = {
      for (final o in _objects)
        if (_selectedObjects.contains(o.id))
          o.id: translateFloorPlanObject(o, delta),
    };
    _placementPreview = {
      for (final p in _placements)
        if (_selectedPlacements.contains(p.id))
          p.id: p.copyWith(center: p.center + delta),
    };
    notifyListeners();
  }

  /// Μετακινεί την επιλογή κατά [delta], κουμπώνοντας τις άκρες των
  /// επιλεγμένων τοίχων στους άλλους τοίχους και στους οδηγούς τους — όπως
  /// η σχεδίαση και οι λαβές. Με [magnetOff] (Shift) η μετακίνηση μένει
  /// ελεύθερη. Επιστρέφει πού κούμπωσε, για να ζωγραφιστεί.
  WallMoveSnap previewMoveSnapped(
    Offset delta, {
    required double toleranceCm,
    bool magnetOff = false,
    bool Function(Offset end)? guideEndVisible,
  }) {
    final movingEnds = [
      for (final e in _elements)
        if (e.kind == FloorPlanElementKind.wall &&
            _selected.contains(e.id) &&
            e.points.length >= 2) ...[
          e.points[0],
          e.points[1],
        ],
    ];
    final result = magnetOff || movingEnds.isEmpty
        ? WallMoveSnap(delta)
        : snapWallMove(
            movingEnds: movingEnds,
            delta: delta,
            others: [
              for (final e in _elements)
                if (e.kind == FloorPlanElementKind.wall &&
                    !_selected.contains(e.id) &&
                    e.points.length >= 2)
                  FloorPlanSegment.ofWall(e),
            ],
            toleranceCm: toleranceCm,
            guideEndVisible: guideEndVisible,
          );
    previewMove(result.delta);
    return result;
  }

  /// Γυρίζει την επιλογή κατά [radians] γύρω από το [center], μόνο στην
  /// οθόνη.
  ///
  /// Γωνία όπου κάποιο αντικείμενο θα έμπαινε σε τοίχο δεν δείχνεται: η
  /// περιστροφή μένει στην τελευταία γωνία που χωρούσε.
  void previewRotate(Offset center, double radians) {
    final elements = {
      for (final e in _elements)
        if (_selected.contains(e.id)) e.id: rotateElement(e, center, radians),
    };
    final objects = {
      for (final o in _objects)
        if (_selectedObjects.contains(o.id))
          o.id: rotateFloorPlanObject(o, center, radians),
    };
    final placements = {
      for (final p in _placements)
        if (_selectedPlacements.contains(p.id))
          p.id: rotateFloorPlanPlacement(p, center, radians),
    };
    if (_entersWalls(elements, objects.values, placements.values)) return;
    _preview = elements;
    _objectPreview = objects;
    _placementPreview = placements;
    notifyListeners();
  }

  /// Θα έμπαινε σε τοίχο κάποιο από τα [objects] ή [placements] (με τα
  /// στοιχεία [elements] στη νέα τους θέση), ενώ πριν από την κίνηση δεν
  /// ήταν σε τοίχο; Ό,τι καθόταν ήδη σε τοίχο δεν φρενάρει την κίνηση.
  bool _entersWalls(
    Map<int, FloorPlanElement> elements,
    Iterable<FloorPlanObject> objects,
    Iterable<FloorPlanPlacement> placements,
  ) {
    final after = _wallBodiesOf([
      for (final e in _elements) elements[e.id] ?? e,
    ]);
    final before = _wallBodiesOf(_elements);
    bool enters(List<Offset>? now, List<Offset>? was) =>
        now != null &&
        floorPlanFootprintInWalls(now, after) &&
        (was == null || !floorPlanFootprintInWalls(was, before));
    for (final o in objects) {
      final old = objectById(o.id);
      if (enters(_footprintOf(o), old == null ? null : _footprintOf(old))) {
        return true;
      }
    }
    for (final p in placements) {
      final old = placementById(p.id);
      if (enters(
        _placementFootprint(p),
        old == null ? null : _placementFootprint(old),
      )) {
        return true;
      }
    }
    return false;
  }

  /// Όσα σύρονται «στον αέρα» και κάθονται τώρα σε τοίχο ή πόρτα —
  /// ζωγραφίζονται κόκκινα, ώστε να φαίνεται από πριν ότι εκεί δεν θα
  /// μείνουν.
  ({Set<int> objects, Set<int> placements}) get previewInWalls {
    final objectPreview = _objectPreview;
    final placementPreview = _placementPreview;
    if ((objectPreview == null || objectPreview.isEmpty) &&
        (placementPreview == null || placementPreview.isEmpty)) {
      return (objects: const {}, placements: const {});
    }
    final bodies = _wallBodiesOf(elements);
    return (
      objects: {
        for (final o in objectPreview?.values ?? const <FloorPlanObject>[])
          if (_footprintOf(o) case final f?
              when floorPlanFootprintInWalls(f, bodies))
            o.id,
      },
      placements: {
        for (final p
            in placementPreview?.values ?? const <FloorPlanPlacement>[])
          if (floorPlanFootprintInWalls(_placementFootprint(p), bodies)) p.id,
      },
    );
  }

  /// Αλλάζει το μέγεθος του επίπλου [id] σέρνοντας τη γωνία [corner] στο
  /// [to], μόνο στην οθόνη· γράφεται με το [commitPreview].
  ///
  void previewResize(int id, int corner, Offset to) {
    final object = objectById(id);
    if (object == null) return;
    final size = floorPlanObjectSize(object, _kinds[object.kindId]?.symbol);
    final resized = resizeFloorPlanVolume(object, size, corner, to);
    // Η γωνία σταματά στον τοίχο: μέγεθος που θα έμπαινε σε τοίχο δεν
    // δείχνεται, μένει το τελευταίο που χωρούσε.
    if (_entersWalls(const {}, [resized], const [])) return;
    _objectPreview = {id: resized};
    notifyListeners();
  }

  /// Αλλάζει το μήκος του τοίχου [id] σέρνοντας την άκρη [end] (0 = αρχή,
  /// 1 = τέλος) προς το [to], μόνο στην οθόνη· γράφεται με το
  /// [commitPreview]. Επιστρέφει πού κατέληξε η άκρη και αν κούμπωσε.
  WallEndResize? previewWallEnd(
    int id,
    int end,
    Offset to, {
    required double toleranceCm,
    bool magnetOff = false,
    bool free = false,
    bool Function(Offset end)? guideEndVisible,
  }) {
    final wall = elementById(id);
    if (wall == null) return null;
    final result = resizeWallEnd(
      wall: wall,
      end: end,
      to: to,
      openings: _elements,
      others: [
        for (final e in _elements)
          if (e.kind == FloorPlanElementKind.wall &&
              e.id != id &&
              e.points.length >= 2)
            FloorPlanSegment(e.points[0], e.points[1], id: e.id),
      ],
      toleranceCm: toleranceCm,
      magnetOff: magnetOff,
      free: free,
      guideEndVisible: guideEndVisible,
    );
    if (result == null) return null;
    _preview = {id: result.wall, for (final o in result.openings) o.id: o};
    notifyListeners();
    return result;
  }

  /// Το ελάχιστο πλάτος πόρτας των «Ρυθμίσεων χάρτη», σε εκατοστά — η
  /// αλλαγή μεγέθους δεν μικραίνει πόρτα κάτω από αυτό.
  double minDoorWidthCm = kFloorPlanDefaultMinDoorWidthCm;

  /// Η αλλαγή μεγέθους πόρτας που σύρεται τώρα, ως την εγγραφή της.
  ({List<FloorPlanElement> kept, List<FloorPlanElement> removed})?
  _openingResize;

  /// Αλλάζει το μέγεθος της πόρτας [id] σέρνοντας την άκρη της [end] (0 =
  /// αρχή, 1 = τέλος) προς το [to], μόνο στην οθόνη· γράφεται με το
  /// [commitOpeningResize]. Σε διπλό τοίχο αλλάζουν μαζί και οι δίδυμες.
  void previewOpeningEnd(int id, int end, Offset to) {
    final span = openingSpan(id, _elements);
    if (span == null) return;
    final result = resizeOpeningSpan(
      span,
      end,
      to,
      _elements,
      minWidthCm: minDoorWidthCm,
    );
    _openingResize = result;
    _preview = {
      for (final o in result.kept) o.id: o,
      // Όσες φεύγουν δείχνονται ως άνοιγμα μηδενικού μήκους: τίποτα.
      for (final o in result.removed)
        o.id: o.copyWith(points: const [Offset.zero, Offset.zero]),
    };
    notifyListeners();
  }

  /// Γράφει την αλλαγή μεγέθους πόρτας ως **μία** κίνηση: οι πόρτες που
  /// άλλαξαν, όσες έφυγαν, και — με τον κανόνα του [addOpening] — η ένωση με
  /// όποια διπλανή πόρτα του ίδιου τοίχου ακούμπησαν.
  Future<void> commitOpeningResize() async {
    final resize = _openingResize;
    _openingResize = null;
    _preview = null;
    if (resize == null || resize.kept.isEmpty) {
      notifyListeners();
      return;
    }
    final keptById = {for (final o in resize.kept) o.id: o};
    final removedIds = {for (final o in resize.removed) o.id};
    final walls = {for (final o in resize.kept) o.parentId};
    final groups = stackedOpeningGroups([
      for (final e in _elements)
        if (e.kind == FloorPlanElementKind.opening &&
            walls.contains(e.parentId) &&
            !removedIds.contains(e.id))
          keptById[e.id] ?? e,
    ]);
    final grouped = {
      for (final g in groups)
        for (final o in g) o.id,
    };
    final after = [
      for (final o in resize.kept)
        if (!grouped.contains(o.id) && !_samePlace(o, elementById(o.id))) o,
      for (final g in groups) mergedOpening(g),
    ];
    final touched = {...removedIds, ...grouped, for (final o in after) o.id};
    final before = [
      for (final e in _elements)
        if (touched.contains(e.id)) e,
    ];
    if (after.isEmpty && removedIds.isEmpty) {
      notifyListeners();
      return;
    }
    await _run(() async {
      _record(await _apply(_PlanChange(before: before, after: after)));
    });
  }

  /// Σέρνει το όνομα του χώρου [id] στη θέση [offset] από το κέντρο του,
  /// μόνο στην οθόνη· γράφεται με το [commitPreview].
  void previewRoomLabel(int id, Offset offset) {
    final room = elementById(id);
    if (room == null || room.kind != FloorPlanElementKind.room) return;
    _preview = {id: room.copyWith(labelOffset: offset)};
    notifyListeners();
  }

  /// Αλλάζει το όνομα του χώρου [id]: μέγεθος γραμμάτων ([sizeCm]) ή
  /// επιστροφή στο κέντρο ([toCenter]). Μία κίνηση αναίρεσης.
  Future<void> setRoomLabel(
    int id, {
    double? sizeCm,
    bool toCenter = false,
  }) async {
    final room = elementById(id);
    if (room == null || room.kind != FloorPlanElementKind.room) return;
    await _replace([room.copyWith(fontSize: sizeCm, labelToCenter: toCenter)]);
  }

  /// Το μεγαλύτερο μήκος τοίχου ή πλευράς αντικειμένου που σέρνεται τώρα —
  /// για το ανώτατο μήκος των «Ρυθμίσεων χάρτη». 0 όταν δεν σέρνεται τίποτα.
  double get previewLongestCm {
    var longest = 0.0;
    for (final e in _preview?.values ?? const <FloorPlanElement>[]) {
      if (e.kind != FloorPlanElementKind.wall || e.points.length < 2) continue;
      final length = (e.points[1] - e.points[0]).distance;
      if (length > longest) longest = length;
    }
    for (final o in _objectPreview?.values ?? const <FloorPlanObject>[]) {
      final size = floorPlanObjectSize(o, _kinds[o.kindId]?.symbol);
      if (size.longestSide > longest) longest = size.longestSide;
    }
    return longest;
  }

  void cancelPreview() {
    _openingResize = null;
    if (_preview == null &&
        _objectPreview == null &&
        _placementPreview == null) {
      return;
    }
    _preview = null;
    _objectPreview = null;
    _placementPreview = null;
    notifyListeners();
  }

  /// Γράφει τη μετακίνηση ή την περιστροφή ως **μία** κίνηση — μία εγγραφή,
  /// μία αναίρεση, όσα κι αν ήταν τα στοιχεία και τα αντικείμενα.
  ///
  /// Με [dropIntoCabinets] (σύρσιμο με το ποντίκι) ό,τι αφέθηκε πάνω σε
  /// καμπίνα μπαίνει μέσα της, στην ίδια κίνηση.
  Future<void> commitPreview({bool dropIntoCabinets = false}) async {
    final preview = _preview;
    final objectPreview = _objectPreview;
    final placementPreview = _placementPreview;
    _preview = null;
    _objectPreview = null;
    _placementPreview = null;
    final changed = [
      for (final e in preview?.values ?? const <FloorPlanElement>[])
        if (!_samePlace(e, elementById(e.id))) e,
    ];
    var changedObjects = [
      for (final o in objectPreview?.values ?? const <FloorPlanObject>[])
        if (objectById(o.id) case final old? when !o.samePlaceAs(old)) o,
    ];
    if (dropIntoCabinets) {
      changedObjects = _snapOutletsToWalls(_dropIntoCabinets(changedObjects));
    }
    var changedPlacements = [
      for (final p in placementPreview?.values ?? const <FloorPlanPlacement>[])
        if (placementById(p.id) case final old?
            when old.center != p.center ||
                old.rotationDegrees != p.rotationDegrees)
          p,
    ];
    if (changed.isNotEmpty ||
        changedObjects.isNotEmpty ||
        changedPlacements.isNotEmpty) {
      final byId = {for (final e in changed) e.id: e};
      final settled = _settleInWalls(
        after: [for (final e in _elements) byId[e.id] ?? e],
        moved: changedObjects,
        movedPlacements: changedPlacements,
      );
      if (settled == null) {
        onError(kNoRoomOutsideWallsMessage);
        notifyListeners();
        return;
      }
      changedObjects = settled.objects;
      changedPlacements = settled.placements;
    }
    if (changed.isEmpty &&
        changedObjects.isEmpty &&
        changedPlacements.isEmpty) {
      notifyListeners();
      return;
    }
    await _replace(
      changed,
      objects: changedObjects,
      placements: changedPlacements,
    );
  }

  /// Μετακίνηση της επιλογής με τα βελάκια.
  Future<void> nudgeSelected(Offset delta) async {
    if (!hasSelection) return;
    previewMove(delta);
    await commitPreview();
  }

  static bool _samePlace(FloorPlanElement a, FloorPlanElement? b) {
    if (b == null || a.points.length != b.points.length) return false;
    for (var i = 0; i < a.points.length; i++) {
      if (a.points[i] != b.points[i]) return false;
    }
    return a.rotationDegrees == b.rotationDegrees &&
        a.labelOffset == b.labelOffset;
  }

  Future<void> deleteSelected() async {
    if (!hasSelection) return;
    final ids = withOpeningTwins(_selected, _elements);
    final objectIds = _selectedObjects;
    final placementIds = _selectedPlacements;
    await _run(() async {
      final removed = await _repo.deleteElements(ids);
      final removedObjects =
          await _objectsRepo?.deleteObjects(objectIds) ?? const [];
      final removedPorts = await _deletePortsOf(removedObjects);
      final removedPlacements =
          await _placementsRepo?.deletePlacements(placementIds) ?? const [];
      if (removed.isEmpty &&
          removedObjects.isEmpty &&
          removedPlacements.isEmpty) {
        return;
      }
      _record(
        _PlanChange(
          before: removed,
          objectsBefore: removedObjects,
          placementsBefore: removedPlacements,
          portsBefore: removedPorts.ports,
          cablesBefore: removedPorts.cables,
        ),
      );
      _selected = const {};
      _selectedObjects = const {};
      _selectedPlacements = const {};
      await _refreshElements();
    });
  }

  // ── Αντιγραφή / αποκοπή / επικόλληση ─────────────────────────────────

  /// Κρατά την επιλογή — μαζί με τα ανοίγματα των τοίχων της — για
  /// επικόλληση. Οι θέσεις του Καταλόγου δεν αντιγράφονται: τηλέφωνο και
  /// εξοπλισμός έχουν μία μόνο θέση.
  void copySelected() {
    if (!hasSelection) return;
    _clipboard = withOwnedOpenings(_selected, _elements);
    _objectClipboard = [
      for (final o in _objects)
        if (_selectedObjects.contains(o.id)) o,
    ];
    _pasteCount = 0;
    notifyListeners();
  }

  Future<void> cutSelected() async {
    copySelected();
    await deleteSelected();
  }

  /// Επικολλά ό,τι αντιγράφηκε, μετατοπισμένο κατά [step] για κάθε
  /// επικόλληση, και επιλέγει τα νέα στοιχεία.
  ///
  /// Επιστρέφει τα τμήματα που απέκτησαν δεύτερο χώρο, για ενημέρωση.
  ///
  /// Τα αντικείμενα επικολλώνται **χωρίς όνομα, IP και όνομα Lansweeper**:
  /// δύο εκτυπωτές δεν έχουν το ίδιο όνομα.
  Future<Set<int>> paste({Offset step = const Offset(100, 100)}) async {
    if (!canPaste) return const {};
    _pasteCount++;
    final delta = step * _pasteCount.toDouble();
    final source = _clipboard;
    final objectSource = _objectClipboard;
    // Η επικόλληση περνά από την ίδια πύλη του κανόνα «κανένα αντικείμενο
    // μέσα σε τοίχο» με κάθε άλλη κίνηση τοίχου:
    // - τα αντίγραφα που πέφτουν σε τοίχο σπρώχνονται όλα μαζί έξω· αν δεν
    //   χωρούν, μένουν εκεί που έπεσαν, για να τα μετακινήσει ο χρήστης·
    // - ό,τι υπήρχε ήδη κάτω από επικολλημένο τοίχο σπρώχνεται στην πλευρά
    //   του, στην ίδια κίνηση αναίρεσης.
    // Τα αντίγραφα παίρνουν προσωρινά αρνητικό αριθμό: με τον αριθμό του
    // πρωτοτύπου, η πύλη θα νόμιζε ότι το πρωτότυπο κινήθηκε και δεν θα το
    // έσπρωχνε.
    final pastedElements = [for (final e in source) translateElement(e, delta)];
    final landed = [
      for (final (i, o) in objectSource.indexed)
        translateFloorPlanObject(o, delta).copyWith(id: -1 - i),
    ];
    final after = [..._elements, ...pastedElements];
    final settled =
        _settleInWalls(after: after, moved: landed) ??
        // Τα αντίγραφα δεν χωρούν: μένουν όπου έπεσαν, ενώ τα υπάρχοντα
        // σπρώχνονται κανονικά (χωρίς κάτι που κινείται, δεν αποτυγχάνει).
        (() {
          final pushedOnly = _settleInWalls(after: after)!;
          return (
            objects: [...landed, ...pushedOnly.objects],
            placements: pushedOnly.placements,
          );
        })();
    final copyCenters = [
      for (final o in settled.objects.take(landed.length)) o.center,
    ];
    final pushedObjects = settled.objects.skip(landed.length).toList();
    final pushedPlacements = settled.placements;
    final pushedObjectsBefore = [
      for (final o in pushedObjects) ?objectById(o.id),
    ];
    final pushedPlacementsBefore = [
      for (final p in pushedPlacements) ?placementById(p.id),
    ];
    final departments = <int>{};
    await _run(() async {
      final stored = <FloorPlanElement>[];
      final newIds = <int, int>{};
      // Πρώτα οι τοίχοι, ώστε τα ανοίγματά τους να ξέρουν τον νέο τοίχο.
      final ordered = [
        ...source.where((e) => e.kind != FloorPlanElementKind.opening),
        ...source.where((e) => e.kind == FloorPlanElementKind.opening),
      ];
      for (final e in ordered) {
        var copy = translateElement(e, delta);
        if (e.kind == FloorPlanElementKind.opening) {
          final parent = newIds[e.parentId];
          if (parent == null) continue;
          copy = copy.copyWith(parentId: parent);
        }
        final id = await _repo.insertElement(copy);
        newIds[e.id] = id;
        stored.add(copy.copyWith(id: id));
        final department = e.departmentId;
        if (department != null) departments.add(department);
      }
      final storedObjects = <FloorPlanObject>[];
      final storedPorts = <FloorPlanPort>[];
      final objectsRepo = _objectsRepo;
      if (objectsRepo != null) {
        for (final (i, o) in objectSource.indexed) {
          // Χωρίς stack: το αντίγραφο είναι άλλο μηχάνημα, όχι δεύτερο μέλος
          // με τον ίδιο αριθμό. Κρατά μοντέλο και σημειώσεις· όνομα, IP και
          // σελίδα Lansweeper ανήκουν στο πρωτότυπο.
          final copy = translateFloorPlanObject(
            o
                .withDetails(notes: o.notes, model: o.model)
                .withStack(stackId: null, stackUnit: null),
            copyCenters[i] - o.center,
          );
          final id = await objectsRepo.insertObject(copy);
          storedObjects.add(copy.copyWith(id: id));
          // Ίδιες ομάδες και αριθμοί θυρών, χωρίς γραμμένα ονόματα: είναι
          // άλλη συσκευή.
          final ports = portsOf(o.id);
          if (ports.isNotEmpty && _portsRepo != null) {
            storedPorts.addAll(
              await _portsRepo.insertPorts([
                for (final p in ports)
                  FloorPlanPort(
                    id: 0,
                    objectId: id,
                    groupIndex: p.groupIndex,
                    number: p.number,
                  ),
              ]),
            );
          }
        }
      }
      if (pushedObjects.isNotEmpty) {
        await _objectsRepo?.restoreObjects(pushedObjects);
      }
      if (pushedPlacements.isNotEmpty) {
        await _placementsRepo?.restorePlacements(pushedPlacements);
      }
      _record(
        _PlanChange(
          after: stored,
          objectsBefore: pushedObjectsBefore,
          objectsAfter: [...storedObjects, ...pushedObjects],
          placementsBefore: pushedPlacementsBefore,
          placementsAfter: pushedPlacements,
          portsAfter: storedPorts,
        ),
      );
      _elements = [..._elements, ...stored];
      _objects = [..._objects, ...storedObjects];
      if (pushedObjects.isNotEmpty || pushedPlacements.isNotEmpty) {
        await _refreshElements();
      }
      if (storedPorts.isNotEmpty) await _reloadPorts();
      _selected = {
        for (final e in stored)
          if (e.kind != FloorPlanElementKind.opening) e.id,
      };
      _selectedObjects = {for (final o in storedObjects) o.id};
      _selectedPlacements = const {};
    });
    return departments;
  }

  /// Νέα στοιχεία — και, στην ίδια κίνηση αναίρεσης, νέες θέσεις για
  /// υπάρχοντα [objects] και [placements] (όσα έσπρωξε ένας νέος τοίχος).
  Future<void> _add(
    List<FloorPlanElement> drafts, {
    List<FloorPlanObject> objects = const [],
    List<FloorPlanPlacement> placements = const [],
  }) async {
    final objectsBefore = [for (final o in objects) ?objectById(o.id)];
    final placementsBefore = [for (final p in placements) ?placementById(p.id)];
    await _run(() async {
      final stored = <FloorPlanElement>[];
      for (final d in drafts) {
        final id = await _repo.insertElement(d);
        stored.add(d.copyWith(id: id));
      }
      if (objects.isNotEmpty) await _objectsRepo?.restoreObjects(objects);
      if (placements.isNotEmpty) {
        await _placementsRepo?.restorePlacements(placements);
      }
      _record(
        _PlanChange(
          after: stored,
          objectsBefore: objectsBefore,
          objectsAfter: objects,
          placementsBefore: placementsBefore,
          placementsAfter: placements,
        ),
      );
      _elements = [..._elements, ...stored];
      if (objects.isNotEmpty || placements.isNotEmpty) {
        await _refreshElements();
      }
    });
  }

  /// Γράφει νέες εκδοχές υπαρχόντων στοιχείων και αντικειμένων (ίδια id)
  /// ως μία κίνηση.
  Future<void> _replace(
    List<FloorPlanElement> next, {
    List<FloorPlanObject> objects = const [],
    List<FloorPlanPlacement> placements = const [],
  }) async {
    final before = [for (final e in next) ?elementById(e.id)];
    final objectsBefore = [for (final o in objects) ?objectById(o.id)];
    final placementsBefore = [for (final p in placements) ?placementById(p.id)];
    await _run(() async {
      await _repo.restoreElements(next);
      if (objects.isNotEmpty) await _objectsRepo?.restoreObjects(objects);
      if (placements.isNotEmpty) {
        await _placementsRepo?.restorePlacements(placements);
      }
      _record(
        _PlanChange(
          before: before,
          after: next,
          objectsBefore: objectsBefore,
          objectsAfter: objects,
          placementsBefore: placementsBefore,
          placementsAfter: placements,
        ),
      );
      await _refreshElements();
    });
  }

  Future<void> _replaceObjects(List<FloorPlanObject> next) =>
      _replace(const [], objects: next);

  void _record(_PlanChange change) {
    _undo.add(change);
    _redo.clear();
    _auditChange(change);
  }

  /// Κάθε κίνηση του χάρτη περνά από εδώ — και η αναίρεση — ώστε καμία να μη
  /// μείνει χωρίς ίχνος στο Ιστορικό.
  void _auditChange(_PlanChange change) {
    _audit?.record(
      FloorPlanAuditChange(
        elementsBefore: change.before,
        elementsAfter: change.after,
        objectsBefore: change.objectsBefore,
        objectsAfter: change.objectsAfter,
        placementsBefore: change.placementsBefore,
        placementsAfter: change.placementsAfter,
        cablesBefore: change.cablesBefore,
        cablesAfter: change.cablesAfter,
      ),
      FloorPlanAuditNames(
        placement: _placementAuditName,
        cable: _cableAuditName,
      ),
    );
  }

  String _placementAuditName(FloorPlanPlacement p) {
    final label = _catalog[(p.type, p.entityId)]?.label.trim() ?? '';
    if (label.isNotEmpty) return label;
    return switch (p.type) {
      FloorPlanPlacementType.user => 'Υπάλληλος #${p.entityId}',
      FloorPlanPlacementType.phone => 'Τηλέφωνο #${p.entityId}',
      FloorPlanPlacementType.equipment => 'Εξοπλισμός #${p.entityId}',
    };
  }

  String _cableAuditName(FloorPlanCable cable) {
    String end(FloorPlanCableEnd e) {
      final written = e.writtenName?.trim() ?? '';
      return written.isNotEmpty ? written : floorPlanCableEndName(e);
    }

    for (final line in [..._portCables.lines, ..._linesBeforeWrite]) {
      if (line.cableId == cable.id) return '${end(line.a)} ↔ ${end(line.b)}';
    }
    return 'Καλώδιο #${cable.id}';
  }

  Future<void> undo() async {
    if (!canUndo) return;
    final change = _undo.removeLast();
    await _run(() async {
      final applied = await _apply(change.inverse);
      _redo.add(applied.inverse);
      _auditChange(applied);
    });
  }

  Future<void> redo() async {
    if (!canRedo) return;
    final change = _redo.removeLast();
    await _run(() async {
      final applied = await _apply(change);
      _undo.add(applied);
      _auditChange(applied);
    });
  }

  /// Φέρνει τη βάση από το [_PlanChange.before] στο [_PlanChange.after] και
  /// επιστρέφει την αλλαγή όπως πραγματικά έγινε — η διαγραφή ενός τοίχου
  /// παίρνει μαζί και τα ανοίγματά του, που πρέπει να επιστρέψουν όλα με την
  /// αντίστροφη κίνηση.
  Future<_PlanChange> _apply(_PlanChange change) async {
    final keep = {for (final e in change.after) e.id};
    final removed = await _repo.deleteElements([
      for (final e in change.before)
        if (!keep.contains(e.id)) e.id,
    ]);
    await _repo.restoreElements(change.after);
    final removedIds = {for (final e in removed) e.id};
    if (_selected.any(removedIds.contains)) {
      _selected = _selected.difference(removedIds);
    }

    final keepObjects = {for (final o in change.objectsAfter) o.id};
    final objectsRepo = _objectsRepo;
    var removedObjects = const <FloorPlanObject>[];
    if (objectsRepo != null) {
      removedObjects = await objectsRepo.deleteObjects([
        for (final o in change.objectsBefore)
          if (!keepObjects.contains(o.id)) o.id,
      ]);
      await objectsRepo.restoreObjects(change.objectsAfter);
    }
    final removedObjectIds = {for (final o in removedObjects) o.id};
    if (_selectedObjects.any(removedObjectIds.contains)) {
      _selectedObjects = _selectedObjects.difference(removedObjectIds);
    }

    // Οι θύρες: όσες σβήστηκαν μαζί με τα αντικείμενά τους πριν, και όσες
    // ζητά ρητά η αλλαγή.
    final keepPorts = {for (final p in change.portsAfter) p.id};
    final portsRepo = _portsRepo;
    var removedPorts = const <FloorPlanPort>[];
    final keepCables = {for (final c in change.cablesAfter) c.id};
    final removedCables = <int, FloorPlanCable>{};
    if (portsRepo != null) {
      for (final c in await portsRepo.deleteCables([
        for (final c in change.cablesBefore)
          if (!keepCables.contains(c.id)) c.id,
      ])) {
        removedCables[c.id] = c;
      }
      final ofObjects = await portsRepo.deletePortsOfObjects(removedObjectIds);
      final explicit = await portsRepo.deletePorts([
        for (final p in change.portsBefore)
          if (!keepPorts.contains(p.id)) p.id,
      ]);
      removedPorts = [...ofObjects.ports, ...explicit.ports];
      for (final c in [...ofObjects.cables, ...explicit.cables]) {
        removedCables[c.id] = c;
      }
      await portsRepo.restorePorts(change.portsAfter);
      // Οι θύρες πρώτα: το καλώδιο θέλει και τα δύο του άκρα.
      final skipped = await portsRepo.restoreCables(change.cablesAfter);
      if (skipped.isNotEmpty) {
        onError(
          'Μία σύνδεση με patch panel δεν επανήλθε: η θύρα του έχει πια άλλη '
          'σύνδεση ή δεν υπάρχει.',
        );
      }
    }
    final removedPortIds = {for (final p in removedPorts) p.id};

    final keepPlacements = {for (final p in change.placementsAfter) p.id};
    final placementsRepo = _placementsRepo;
    var removedPlacements = const <FloorPlanPlacement>[];
    if (placementsRepo != null) {
      removedPlacements = await placementsRepo.deletePlacements([
        for (final p in change.placementsBefore)
          if (!keepPlacements.contains(p.id)) p.id,
      ]);
      await placementsRepo.restorePlacements(change.placementsAfter);
    }
    final removedPlacementIds = {for (final p in removedPlacements) p.id};
    _selectedPlacements = _selectedPlacements.difference({
      ...removedPlacementIds,
      // Θέση που η αναίρεση γύρισε σε άλλον όροφο δεν είναι πια εδώ.
      for (final p in change.placementsAfter)
        if (p.floorId != floorId) p.id,
    });
    await _refreshElements();
    return _PlanChange(
      before: [
        ...removed,
        for (final e in change.before)
          if (keep.contains(e.id) && !removedIds.contains(e.id)) e,
      ],
      after: change.after,
      objectsBefore: [
        ...removedObjects,
        for (final o in change.objectsBefore)
          if (keepObjects.contains(o.id) && !removedObjectIds.contains(o.id)) o,
      ],
      objectsAfter: change.objectsAfter,
      placementsBefore: [
        ...removedPlacements,
        for (final p in change.placementsBefore)
          if (keepPlacements.contains(p.id) &&
              !removedPlacementIds.contains(p.id))
            p,
      ],
      placementsAfter: change.placementsAfter,
      portsBefore: [
        ...removedPorts,
        for (final p in change.portsBefore)
          if (keepPorts.contains(p.id) && !removedPortIds.contains(p.id)) p,
      ],
      portsAfter: change.portsAfter,
      cablesBefore: removedCables.values.toList(),
      cablesAfter: change.cablesAfter,
    );
  }

  Future<void> _reloadPorts() async {
    final portsRepo = _portsRepo;
    if (portsRepo == null) return;
    _ports = await portsRepo.listForFloor(floorId);
    _writtenNames = await portsRepo.writtenNames();
    _occupiedPorts = await portsRepo.occupiedPortIds([
      for (final p in _ports) p.id,
    ]);
    _portLinks = await portsRepo.linksForFloor(floorId);
    _portCables = FloorPlanPortCables(
      await portsRepo.cableLinesForFloor(floorId),
    );
  }

  Future<void> _refreshElements() async {
    _elements = await _repo.listElements(floorId);
    final objectsRepo = _objectsRepo;
    if (objectsRepo != null) _objects = await objectsRepo.listObjects(floorId);
    await _reloadPorts();
    final placementsRepo = _placementsRepo;
    if (placementsRepo != null) {
      _placements = await placementsRepo.listPlacements(floorId);
      _allPlacements = await placementsRepo.allPlacements();
    }
  }

  /// Τρέχει μια εγγραφή· σε αποτυχία ενημερώνει τον χρήστη και ξαναδιαβάζει
  /// τη βάση, ώστε η οθόνη να δείχνει ό,τι πραγματικά γράφτηκε.
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    _linesBeforeWrite = _portCables.lines;
    try {
      await action();
    } catch (e) {
      onError('Η αλλαγή δεν αποθηκεύτηκε: $e');
      try {
        await _refreshElements();
      } catch (_) {
        // Η βάση δεν απαντά καθόλου· το μήνυμα έχει ήδη δοθεί.
      }
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  // ── Πατρόν ────────────────────────────────────────────────────────────

  /// Φορτώνει νέα εικόνα πατρόν, κεντραρισμένη στο [center].
  ///
  /// Αν ο όροφος έχει ήδη βαθμονομηθεί, η κλίμακα κρατιέται: το νέο σχέδιο
  /// της Τεχνικής Υπηρεσίας του ίδιου ορόφου πιθανότατα έχει άλλη, αλλά
  /// είναι καλύτερη αφετηρία από το «ένα pixel = ένα εκατοστό».
  Future<void> setPatternImage(
    Uint8List bytes, {
    required Offset center,
  }) async {
    await _run(() async {
      final placement = _state.copyWith(
        patternCenter: center,
        patternRotationDegrees: 0,
        patternHidden: false,
      );
      await _repo.setPattern(floorId, bytes, placement);
      _audit?.notePatternChanged();
      _state = await _repo.readState(floorId);
      // Τα bytes είναι ήδη εδώ — μόλις τα γράψαμε. Χωρίς αυτό, η φόρτωση
      // κάτοψης θα κατέβαζε αμέσως από το δίκτυο ό,τι μόλις ανέβασε.
      _patternCache.put(_state.patternHash, bytes);
      await _reloadPatternImage();
    });
  }

  Future<void> removePattern() async {
    await _run(() async {
      await _repo.clearPattern(floorId);
      _audit?.notePatternChanged();
      _state = await _repo.readState(floorId);
      await _reloadPatternImage();
    });
  }

  /// Αλλάζει την τοποθέτηση **μόνο στην οθόνη** — για όσο κρατά ένα σύρσιμο
  /// ή η κίνηση ενός ρυθμιστή. Η εγγραφή γίνεται με [commitPattern].
  void previewPattern(FloorPlanState next) {
    _state = next;
    notifyListeners();
  }

  Future<void> commitPattern() async {
    await _run(() async {
      await _repo.savePatternPlacement(_state);
      _audit?.notePatternChanged();
    });
  }

  Future<void> updatePattern(FloorPlanState next) async {
    _state = next;
    notifyListeners();
    await commitPattern();
  }

  /// Βαθμονόμηση: η γραμμή [a]–[b] είναι στην πραγματικότητα [realCm]. Το
  /// [a] μένει ακίνητο, και η εικόνα μεγαλώνει ή μικραίνει γύρω του.
  Future<void> calibrate(Offset a, Offset b, double realCm) async {
    final measured = (b - a).distance;
    if (measured <= 0 || realCm <= 0) return;
    final factor = realCm / measured;
    await updatePattern(
      _state.copyWith(
        cmPerPixel: calibratedCmPerPixel(
          currentCmPerPixel: _state.cmPerPixel,
          measuredCm: measured,
          realCm: realCm,
        ),
        patternCenter: scaleCenterAbout(
          center: _state.patternCenter,
          anchor: a,
          factor: factor,
        ),
        patternCalibrated: true,
      ),
    );
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _patternImage?.dispose();
    _patternImage = null;
    super.dispose();
  }
}
