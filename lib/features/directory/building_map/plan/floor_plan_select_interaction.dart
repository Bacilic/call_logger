import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import '../../../../core/models/floor_plan_element.dart';
import 'floor_plan_editor_controller.dart';
import 'floor_plan_geometry.dart';
import 'floor_plan_objects.dart';
import 'floor_plan_selection.dart';
import 'floor_plan_view_transform.dart';

enum _SelectMode {
  none,
  rect,
  move,
  moveObject,
  rotate,
  label,
  resize,
  wallEnd,
  openingEnd,
}

/// Η συμπεριφορά του εργαλείου «Επιλογή» με το ποντίκι:
///
/// - κλικ σε στοιχείο → επιλογή μόνο αυτού· Ctrl+κλικ → προσθήκη/αφαίρεση·
/// - κλικ στο κενό → καμία επιλογή·
/// - σύρσιμο από το κενό → ορθογώνιο επιλογής (ό,τι χωρά ολόκληρο)·
/// - σύρσιμο από στοιχείο → μετακίνηση όλης της επιλογής·
/// - σύρσιμο της λαβής πάνω από την επιλογή → περιστροφή, ανά 15° (Shift:
///   ελεύθερα)·
/// - σύρσιμο του ονόματος ενός χώρου → μετακίνηση μόνο του ονόματος· ο χώρος
///   μένει όπου ήταν·
/// - σύρσιμο μιας γωνίας του μόνου επιλεγμένου επίπλου → αλλαγή μεγέθους, με
///   την απέναντι γωνία ακίνητη·
/// - σύρσιμο μιας άκρης του μόνου επιλεγμένου τοίχου → αλλαγή μήκους, με την
///   άλλη άκρη ακίνητη και την ίδια κλίση (Shift: χωρίς μαγνήτη)· με Ctrl η
///   άκρη πηγαίνει ελεύθερα και ο τοίχος αλλάζει και κλίση·
/// - σύρσιμο μιας άκρης της μόνης επιλεγμένης πόρτας → αλλαγή μεγέθους, με
///   την άλλη άκρη ακίνητη· σε διπλό τοίχο αλλάζουν μαζί και οι δίδυμες.
///
/// Τα αντικείμενα πιάνονται πρώτα, πριν από τα στοιχεία του σχεδίου, και
/// πιάνονται **και με κλειδωμένο σχέδιο**.
///
/// Κάθε σύρσιμο γράφεται ως **μία** κίνηση όταν αφήσετε το ποντίκι.
class FloorPlanSelectInteraction {
  FloorPlanSelectInteraction(
    this.controller, {
    this.roomLabelAt,
    this.confirmLength,
  });

  final FloorPlanEditorController controller;

  /// Ρωτά, όταν αφεθεί το ποντίκι μετά από σύρσιμο άκρης τοίχου ([wall]) ή
  /// γωνίας αντικειμένου, αν κρατιέται το μήκος [lengthCm]· `false` = όλα
  /// μένουν όπως ήταν.
  final Future<bool> Function(double lengthCm, {required bool wall})?
  confirmLength;

  /// Ο χώρος του οποίου το όνομα βρίσκεται στο σημείο της οθόνης· `null` όταν
  /// εκεί δεν υπάρχει όνομα χώρου.
  final int? Function(Offset screen, FloorPlanViewTransform view)? roomLabelAt;
  Offset _labelStart = Offset.zero;

  static const double handleDistancePixels = 30;
  static const double handleRadiusPixels = 10;
  static const double pickPixels = 10;

  _SelectMode _mode = _SelectMode.none;
  Offset? _downWorld;
  Offset? _downScreen;
  FloorPlanElement? _hit;
  FloorPlanObjectView? _hitObject;
  int _resizeCorner = 0;
  int _wallEnd = 0;
  int _openingEnd = 0;
  WallEndResize? _wallEndResult;
  FloorPlanSnap? _moveSnap;
  Rect? _rectScreen;
  Offset? _rotateCenterWorld;
  Offset? _rotateCenterScreen;

  /// Το ορθογώνιο που σύρεται, για να ζωγραφιστεί.
  Rect? get selectionRectScreen => _rectScreen;

  /// Πού κούμπωσε η επιλογή που μετακινείται τώρα (άκρη τοίχου σε άλλον
  /// τοίχο ή σε οδηγό)· `null` όταν δεν σύρεται ή έμεινε ελεύθερη.
  FloorPlanSnap? get moveSnap =>
      _mode == _SelectMode.move || _mode == _SelectMode.moveObject
      ? _moveSnap
      : null;

  /// Το στοιχείο που πατήθηκε τελευταίο — για το διπλό κλικ.
  FloorPlanElement? get lastHit => _hit;

  /// Το αντικείμενο που πατήθηκε τελευταίο — για το διπλό κλικ.
  FloorPlanObjectView? get lastHitObject => _hitObject;

  /// Το πλαίσιο της επιλογής στην οθόνη· `null` χωρίς επιλογή.
  Rect? selectionFrame(FloorPlanViewTransform view) {
    final ids = controller.selectedIds;
    if (!controller.hasSelection) return null;
    final walls = {
      for (final e in controller.elements)
        if (e.kind == FloorPlanElementKind.wall) e.id: e,
    };
    Rect? frame;
    void include(Offset p) {
      final s = view.toScreen(p);
      final r = Rect.fromLTWH(s.dx, s.dy, 0, 0);
      frame = frame == null ? r : frame!.expandToInclude(r);
    }

    for (final e in controller.elements) {
      if (!ids.contains(e.id)) continue;
      if (e.kind == FloorPlanElementKind.wall && e.points.length >= 2) {
        // Ο τοίχος όπως φαίνεται, με το πάχος του: αλλιώς η λαβή
        // περιστροφής πέφτει πάνω στον παχύ τοίχο και στη λαβή μήκους του.
        wallOutlineCorners(
          e.points[0],
          e.points[1],
          e.wallThicknessCm,
        ).forEach(include);
        continue;
      }
      elementWorldPoints(e, walls).forEach(include);
    }
    for (final o in controller.objectViews) {
      if (controller.isItemSelected(o)) o.corners.forEach(include);
    }
    return frame;
  }

  /// Ο τοίχος που αλλάζει μήκος από τις άκρες του: μόνο όταν είναι το μόνο
  /// επιλεγμένο.
  FloorPlanElement? _resizableWall() {
    if (controller.selectedIds.length != 1 ||
        controller.selectedObjectIds.isNotEmpty ||
        controller.selectedPlacementIds.isNotEmpty) {
      return null;
    }
    final id = controller.selectedIds.single;
    for (final e in controller.elements) {
      if (e.id != id) continue;
      return e.kind == FloorPlanElementKind.wall && e.points.length >= 2
          ? e
          : null;
    }
    return null;
  }

  /// Πόσο έξω από το ορατό άκρο του τοίχου κάθεται η λαβή, σε pixel.
  static const double wallHandleGapPixels = 8;

  /// Πόσο πέρα από την άκρη του τοίχου [wall] κάθεται η λαβή του, σε
  /// εκατοστά: μισό πάχος (εκεί τελειώνει ο τοίχος στο μάτι) και ένα μικρό
  /// κενό.
  double _wallHandleReachCm(
    FloorPlanElement wall,
    FloorPlanViewTransform view,
  ) => wall.wallThicknessCm / 2 + view.screenToCm(wallHandleGapPixels);

  /// Οι λαβές μήκους, λίγο έξω από τις δύο άκρες του τοίχου, σε pixel
  /// οθόνης· κενό όταν η επιλογή δεν είναι ένας τοίχος.
  List<Offset> wallEndHandles(FloorPlanViewTransform view) {
    final wall = _resizableWall();
    if (wall == null) return const [];
    return [
      for (final p in wallEndHandlePoints(
        wall.points[0],
        wall.points[1],
        _wallHandleReachCm(wall, view),
      ))
        view.toScreen(p),
    ];
  }

  /// Ο τοίχος του οποίου το μήκος αλλάζει τώρα, όπως φαίνεται «στον αέρα»,
  /// και αν η άκρη του κούμπωσε· `null` όταν δεν σύρεται άκρη.
  WallEndResize? get wallEndDrag =>
      _mode == _SelectMode.wallEnd ? _wallEndResult : null;

  /// Η πόρτα που αλλάζει μέγεθος από τις άκρες της: μόνο όταν είναι το μόνο
  /// επιλεγμένο.
  FloorPlanElement? _resizableOpening() {
    if (controller.selectedIds.length != 1 ||
        controller.selectedObjectIds.isNotEmpty ||
        controller.selectedPlacementIds.isNotEmpty) {
      return null;
    }
    final e = controller.elementById(controller.selectedIds.single);
    return e?.kind == FloorPlanElementKind.opening ? e : null;
  }

  /// Οι λαβές μεγέθους στις δύο ορατές άκρες της πόρτας — σε διπλό τοίχο,
  /// της πόρτας όπως φαίνεται, μαζί με τη δίδυμή της — σε pixel οθόνης· κενό
  /// όταν η επιλογή δεν είναι μία πόρτα.
  List<Offset> openingEndHandles(FloorPlanViewTransform view) {
    final door = _resizableOpening();
    if (door == null) return const [];
    final span = openingSpan(door.id, controller.elements);
    if (span == null) return const [];
    return [
      view.toScreen(span.origin + span.dir * span.start),
      view.toScreen(span.origin + span.dir * span.end),
    ];
  }

  /// Το έπιπλο που αλλάζει μέγεθος από τις γωνίες του: μόνο όταν είναι το
  /// μόνο επιλεγμένο.
  FloorPlanObjectView? _resizable() {
    if (controller.selectedIds.isNotEmpty ||
        controller.selectedPlacementIds.isNotEmpty) {
      return null;
    }
    final ids = controller.selectedObjectIds;
    if (ids.length != 1) return null;
    for (final o in controller.objectViews) {
      if (o.source == FloorPlanItemSource.object && o.id == ids.single) {
        return o.isVolume ? o : null;
      }
    }
    return null;
  }

  /// Οι λαβές μεγέθους στις γωνίες του επίπλου, σε pixel οθόνης· κενό όταν
  /// η επιλογή δεν είναι ένα έπιπλο.
  List<Offset> resizeHandles(FloorPlanViewTransform view) {
    final volume = _resizable();
    if (volume == null) return const [];
    return [for (final c in volume.corners) view.toScreen(c)];
  }

  /// Η λαβή περιστροφής, πάνω από το πλαίσιο.
  Offset? rotationHandle(FloorPlanViewTransform view) {
    final frame = selectionFrame(view);
    if (frame == null) return null;
    return Offset(frame.center.dx, frame.top - handleDistancePixels);
  }

  void down(Offset screen, FloorPlanViewTransform view) {
    _downScreen = screen;
    _downWorld = view.toWorld(screen);
    _rectScreen = null;

    _hit = null;
    _hitObject = null;
    final handle = rotationHandle(view);
    if (handle != null && (handle - screen).distance <= handleRadiusPixels) {
      final frame = selectionFrame(view)!;
      _mode = _SelectMode.rotate;
      _rotateCenterScreen = frame.center;
      _rotateCenterWorld = view.toWorld(frame.center);
      return;
    }

    final corners = resizeHandles(view);
    for (var i = 0; i < corners.length; i++) {
      if ((corners[i] - screen).distance <= handleRadiusPixels) {
        _mode = _SelectMode.resize;
        _resizeCorner = i;
        _hitObject = _resizable();
        return;
      }
    }

    final ends = wallEndHandles(view);
    for (var i = 0; i < ends.length; i++) {
      if ((ends[i] - screen).distance <= handleRadiusPixels) {
        _mode = _SelectMode.wallEnd;
        _wallEnd = i;
        _wallEndResult = null;
        _hit = _resizableWall();
        return;
      }
    }

    final doorEnds = openingEndHandles(view);
    for (var i = 0; i < doorEnds.length; i++) {
      if ((doorEnds[i] - screen).distance <= handleRadiusPixels) {
        _mode = _SelectMode.openingEnd;
        _openingEnd = i;
        _hit = _resizableOpening();
        return;
      }
    }

    final labelRoom = controller.locked
        ? null
        : roomLabelAt?.call(screen, view);
    final labelHit = labelRoom == null
        ? null
        : controller.elementById(labelRoom);
    if (labelHit != null) {
      _mode = _SelectMode.label;
      _hit = labelHit;
      _labelStart = labelHit.labelOffset ?? Offset.zero;
      return;
    }

    // Ό,τι δεν φαίνεται σε αυτό το ζουμ δεν πιάνεται.
    final object = hitTestFloorPlanObject(
      _downWorld!,
      floorPlanObjectsAtZoom(controller.objectViews, view.pixelsPerCm),
    );
    if (object != null) {
      _hitObject = object;
      _mode = _SelectMode.moveObject;
      return;
    }

    _hit = controller.locked
        ? null
        : hitTestElement(
            _downWorld!,
            controller.elements,
            view.screenToCm(pickPixels),
          );
    _mode = _hit == null ? _SelectMode.rect : _SelectMode.move;
  }

  void move(
    Offset screen,
    FloorPlanViewTransform view, {
    required bool dragged,
    required bool freeAngle,
    bool freeEnd = false,
    bool Function(Offset world)? onScreen,
  }) {
    if (!dragged) return;
    switch (_mode) {
      case _SelectMode.rect:
        _rectScreen = Rect.fromPoints(_downScreen!, screen);
      case _SelectMode.move:
        final hit = _hit!;
        // Σύρσιμο από στοιχείο εκτός επιλογής: η επιλογή γίνεται αυτό.
        if (!controller.selectedIds.contains(hit.id)) {
          controller.select(hit.id);
        }
        _previewMove(screen, view, freeAngle: freeAngle, onScreen: onScreen);
      case _SelectMode.moveObject:
        final hit = _hitObject!;
        if (!controller.isItemSelected(hit)) controller.selectItem(hit);
        _previewMove(screen, view, freeAngle: freeAngle, onScreen: onScreen);
      case _SelectMode.resize:
        final volume = _hitObject;
        if (volume != null) {
          controller.previewResize(
            volume.id,
            _resizeCorner,
            view.toWorld(screen),
          );
        }
      case _SelectMode.wallEnd:
        final wall = _hit;
        if (wall != null) {
          // Η λαβή κάθεται έξω από το άκρο: η άκρη είναι τόσο πιο μέσα.
          _wallEndResult = controller.previewWallEnd(
            wall.id,
            _wallEnd,
            wallEndFromHandle(
              view.toWorld(screen),
              wall.points[1 - _wallEnd],
              _wallHandleReachCm(wall, view),
            ),
            toleranceCm: view.screenToCm(pickPixels),
            magnetOff: freeAngle,
            free: freeEnd,
            guideEndVisible: onScreen,
          );
        }
      case _SelectMode.openingEnd:
        final door = _hit;
        if (door != null) {
          controller.previewOpeningEnd(
            door.id,
            _openingEnd,
            view.toWorld(screen),
          );
        }
      case _SelectMode.label:
        controller.previewRoomLabel(
          _hit!.id,
          _labelStart + view.toWorld(screen) - _downWorld!,
        );
      case _SelectMode.rotate:
        final center = _rotateCenterScreen!;
        double angleOf(Offset p) =>
            math.atan2(p.dy - center.dy, p.dx - center.dx);
        var angle = angleOf(screen) - angleOf(_downScreen!);
        if (!freeAngle) angle = snapRadians(angle);
        controller.previewRotate(_rotateCenterWorld!, angle);
      case _SelectMode.none:
        break;
    }
  }

  /// Μετακίνηση της επιλογής ως τον δείκτη: οι επιλεγμένοι τοίχοι κουμπώνουν
  /// όπως στη σχεδίαση (Shift: ελεύθερα).
  void _previewMove(
    Offset screen,
    FloorPlanViewTransform view, {
    required bool freeAngle,
    bool Function(Offset world)? onScreen,
  }) {
    _moveSnap = controller
        .previewMoveSnapped(
          view.toWorld(screen) - _downWorld!,
          toleranceCm: view.screenToCm(pickPixels),
          magnetOff: freeAngle,
          guideEndVisible: onScreen,
        )
        .snap;
  }

  Future<void> up(
    Offset screen,
    FloorPlanViewTransform view, {
    required bool dragged,
    required bool additive,
  }) async {
    final mode = _mode;
    _mode = _SelectMode.none;
    _moveSnap = null;
    final rect = _rectScreen;
    _rectScreen = null;
    switch (mode) {
      case _SelectMode.rect:
        if (!dragged || rect == null) {
          if (!additive) controller.select(null);
          return;
        }
        // Μέτρηση στην οθόνη: σε περιστραμμένο όροφο το ορθογώνιο που
        // βλέπει ο χρήστης δεν είναι ορθογώνιο του σχεδίου.
        bool contains(Offset p) => rect.contains(view.toScreen(p));
        final inside = elementsInside(contains, controller.elements);
        final views = controller.objectViews;
        Set<int> insideOf(FloorPlanItemSource source) =>
            floorPlanObjectsInside(contains, [
              for (final v in views)
                if (v.source == source) v,
            ]);
        final objectsInside = insideOf(FloorPlanItemSource.object);
        final placementsInside = insideOf(FloorPlanItemSource.placement);
        controller.selectMany(
          additive ? {...controller.selectedIds, ...inside} : inside,
          objects: additive
              ? {...controller.selectedObjectIds, ...objectsInside}
              : objectsInside,
          placements: additive
              ? {...controller.selectedPlacementIds, ...placementsInside}
              : placementsInside,
        );
      case _SelectMode.move:
        if (dragged) {
          await controller.commitPreview();
          return;
        }
        final hit = _hit!;
        if (additive) {
          controller.toggleSelected(hit.id);
        } else {
          controller.select(hit.id);
        }
      case _SelectMode.moveObject:
        if (dragged) {
          // Αντικείμενο που αφέθηκε πάνω σε καμπίνα μπαίνει μέσα της.
          await controller.commitPreview(dropIntoCabinets: true);
          return;
        }
        final hit = _hitObject!;
        if (additive) {
          controller.toggleSelectedItem(hit);
        } else {
          controller.selectItem(hit);
        }
      case _SelectMode.label:
        if (dragged) await controller.commitPreview();
        controller.select(_hit!.id);
      case _SelectMode.rotate:
        if (dragged) await controller.commitPreview();
      case _SelectMode.openingEnd:
        if (dragged) {
          await controller.commitOpeningResize();
        } else {
          controller.cancelPreview();
        }
      case _SelectMode.resize:
      case _SelectMode.wallEnd:
        _wallEndResult = null;
        if (!dragged) break;
        final confirm = confirmLength;
        if (confirm != null &&
            !await confirm(
              controller.previewLongestCm,
              wall: mode == _SelectMode.wallEnd,
            )) {
          controller.cancelPreview();
          return;
        }
        await controller.commitPreview();
      case _SelectMode.none:
        break;
    }
  }

  void cancel() {
    _mode = _SelectMode.none;
    _rectScreen = null;
    _wallEndResult = null;
    _moveSnap = null;
    controller.cancelPreview();
  }
}
