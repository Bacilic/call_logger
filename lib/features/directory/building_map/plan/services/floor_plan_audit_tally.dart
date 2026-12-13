import '../../../../../core/models/floor_plan_element.dart';
import '../../../../../core/models/floor_plan_object.dart';
import '../../../../../core/models/floor_plan_placement.dart';
import '../../../../../core/models/floor_plan_port.dart';

/// Τι μετρά η σύνοψη μιας συνεδρίας σχεδίασης.
enum FloorPlanAuditCategory {
  wall('τοίχος', 'τοίχοι'),
  opening('πόρτα', 'πόρτες'),
  room('χώρος', 'χώροι'),
  text('κείμενο', 'κείμενα'),
  dimension('διάσταση', 'διαστάσεις'),
  object('αντικείμενο', 'αντικείμενα'),
  placement('θέση Καταλόγου', 'θέσεις Καταλόγου'),
  cable('καλώδιο', 'καλώδια');

  const FloorPlanAuditCategory(this.one, this.many);

  final String one;
  final String many;

  /// Όπως διαβάζεται μέσα στη σύνοψη: «1 τοίχος», «12 τοίχοι».
  String counted(int n) => '$n ${n == 1 ? one : many}';

  static FloorPlanAuditCategory ofElement(FloorPlanElementKind kind) =>
      switch (kind) {
        FloorPlanElementKind.wall => wall,
        FloorPlanElementKind.opening => opening,
        FloorPlanElementKind.room => room,
        FloorPlanElementKind.text => text,
        FloorPlanElementKind.dimension => dimension,
      };
}

/// Μία κίνηση του χάρτη όπως τη βλέπει το Ιστορικό: πώς ήταν όσα άγγιξε και
/// πώς έγιναν. Νέο στοιχείο υπάρχει μόνο στο «μετά», σβησμένο μόνο στο «πριν».
class FloorPlanAuditChange {
  const FloorPlanAuditChange({
    this.elementsBefore = const [],
    this.elementsAfter = const [],
    this.objectsBefore = const [],
    this.objectsAfter = const [],
    this.placementsBefore = const [],
    this.placementsAfter = const [],
    this.cablesBefore = const [],
    this.cablesAfter = const [],
  });

  final List<FloorPlanElement> elementsBefore;
  final List<FloorPlanElement> elementsAfter;
  final List<FloorPlanObject> objectsBefore;
  final List<FloorPlanObject> objectsAfter;
  final List<FloorPlanPlacement> placementsBefore;
  final List<FloorPlanPlacement> placementsAfter;
  final List<FloorPlanCable> cablesBefore;
  final List<FloorPlanCable> cablesAfter;
}

/// Τα είδη των χωριστών γραμμών του Ιστορικού.
enum FloorPlanAuditEventKind {
  placementMoved('ΜΕΤΑΚΙΝΗΣΗ ΣΤΟΝ ΧΑΡΤΗ'),
  placementRemoved('ΑΦΑΙΡΕΣΗ ΑΠΟ ΤΟΝ ΧΑΡΤΗ'),
  placementRestored('ΕΠΑΝΑΦΟΡΑ ΣΤΟΝ ΧΑΡΤΗ'),
  cableDisconnected('ΑΠΟΣΥΝΔΕΣΗ ΚΑΛΩΔΙΟΥ'),
  cableReconnected('ΕΠΑΝΑΣΥΝΔΕΣΗ ΚΑΛΩΔΙΟΥ'),
  objectDeleted('ΔΙΑΓΡΑΦΗ ΑΝΤΙΚΕΙΜΕΝΟΥ ΧΑΡΤΗ'),
  objectRestored('ΕΠΑΝΑΦΟΡΑ ΑΝΤΙΚΕΙΜΕΝΟΥ ΧΑΡΤΗ');

  const FloorPlanAuditEventKind(this.action);

  /// Η ενέργεια όπως γράφεται στο Ιστορικό.
  final String action;
}

/// Μία χωριστή γραμμή του Ιστορικού.
class FloorPlanAuditEvent {
  const FloorPlanAuditEvent({
    required this.kind,
    required this.name,
    this.details,
  });

  final FloorPlanAuditEventKind kind;

  /// Τι αφορά: «Παπαδοπούλου Μαρία», «Πρίζα Β-07 ↔ SW-2 Gi2/0/14».
  final String name;
  final String? details;
}

/// Πώς ονομάζονται όσα δεν κουβαλούν μόνα τους το όνομά τους.
class FloorPlanAuditNames {
  const FloorPlanAuditNames({required this.placement, required this.cable});

  /// Το όνομα της εγγραφής του Καταλόγου που έχει τη θέση.
  final String Function(FloorPlanPlacement placement) placement;

  /// Τα δύο άκρα του καλωδίου.
  final String Function(FloorPlanCable cable) cable;
}

/// Η λογιστική μιας συνεδρίας σχεδίασης.
///
/// **Ο κανόνας:** ό,τι **γεννήθηκε** μέσα στη συνεδρία μετρά μόνο στη σύνοψη·
/// ό,τι **υπήρχε πριν** και μετακινείται, αποσυνδέεται ή σβήνεται (θέση
/// Καταλόγου, καλώδιο, αντικείμενο με όνομα ή IP) παίρνει δική του γραμμή και
/// από εκεί και πέρα δεν μετρά στη σύνοψη — ποτέ και τα δύο.
///
/// Η σύνοψη συγκρίνει **την αρχή της συνεδρίας με το τώρα**, όχι τις κινήσεις
/// μία-μία: ένας τοίχος που σχεδιάστηκε και αναιρέθηκε δεν μετρά πουθενά, και
/// μια μετακίνηση που αναιρέθηκε δεν είναι μετακίνηση.
class FloorPlanAuditTally {
  /// Η πρώτη γνωστή μορφή κάθε στοιχείου στη συνεδρία· `null` = γεννήθηκε εδώ.
  final Map<(FloorPlanAuditCategory, int), String?> _baseline = {};

  /// Η τωρινή μορφή· `null` = δεν υπάρχει πια.
  final Map<(FloorPlanAuditCategory, int), String?> _current = {};

  /// Όσα πήραν δική τους γραμμή και δεν μετρούν πια στη σύνοψη.
  final Set<(FloorPlanAuditCategory, int)> _reported = {};

  bool _patternChanged = false;

  /// Η εικόνα κάτοψης άλλαξε, σβήστηκε, μετακινήθηκε ή βαθμονομήθηκε.
  void notePatternChanged() => _patternChanged = true;

  /// Καταχωρεί μια κίνηση και επιστρέφει όσες χωριστές γραμμές γεννά.
  List<FloorPlanAuditEvent> apply(
    FloorPlanAuditChange change,
    FloorPlanAuditNames names,
  ) {
    final events = <FloorPlanAuditEvent>[];

    for (final e in change.elementsBefore) {
      _seeBefore((FloorPlanAuditCategory.ofElement(e.kind), e.id), _fp(e));
    }
    for (final o in change.objectsBefore) {
      _seeBefore((FloorPlanAuditCategory.object, o.id), _fpObject(o));
    }
    for (final p in change.placementsBefore) {
      _seeBefore((FloorPlanAuditCategory.placement, p.id), _fpPlacement(p));
    }
    for (final c in change.cablesBefore) {
      _seeBefore((FloorPlanAuditCategory.cable, c.id), _fpCable(c));
    }

    // Η μορφή μετά την κίνηση: ό,τι ήταν στο «πριν» και λείπει από το «μετά»
    // σβήστηκε.
    void settle<T>(
      FloorPlanAuditCategory Function(T) category,
      List<T> before,
      List<T> after,
      int Function(T) id,
      String Function(T) fp,
    ) {
      final afterIds = {for (final a in after) id(a)};
      for (final b in before) {
        if (!afterIds.contains(id(b))) _current[(category(b), id(b))] = null;
      }
      for (final a in after) {
        final key = (category(a), id(a));
        _baseline.putIfAbsent(key, () => null);
        _current[key] = fp(a);
      }
    }

    settle<FloorPlanElement>(
      (e) => FloorPlanAuditCategory.ofElement(e.kind),
      change.elementsBefore,
      change.elementsAfter,
      (e) => e.id,
      _fp,
    );
    settle<FloorPlanObject>(
      (_) => FloorPlanAuditCategory.object,
      change.objectsBefore,
      change.objectsAfter,
      (o) => o.id,
      _fpObject,
    );
    settle<FloorPlanPlacement>(
      (_) => FloorPlanAuditCategory.placement,
      change.placementsBefore,
      change.placementsAfter,
      (p) => p.id,
      _fpPlacement,
    );
    settle<FloorPlanCable>(
      (_) => FloorPlanAuditCategory.cable,
      change.cablesBefore,
      change.cablesAfter,
      (c) => c.id,
      _fpCable,
    );

    bool existedBefore((FloorPlanAuditCategory, int) key) =>
        _baseline[key] != null;

    // Θέσεις του Καταλόγου.
    final placementsAfter = {for (final p in change.placementsAfter) p.id: p};
    final placementsBefore = {for (final p in change.placementsBefore) p.id: p};
    for (final b in change.placementsBefore) {
      final key = (FloorPlanAuditCategory.placement, b.id);
      if (!existedBefore(key)) continue;
      final a = placementsAfter[b.id];
      if (a == null) {
        _reported.add(key);
        events.add(
          FloorPlanAuditEvent(
            kind: FloorPlanAuditEventKind.placementRemoved,
            name: names.placement(b),
          ),
        );
      } else if (a.floorId != b.floorId || a.center != b.center) {
        _reported.add(key);
        events.add(
          FloorPlanAuditEvent(
            kind: FloorPlanAuditEventKind.placementMoved,
            name: names.placement(a),
            details: a.floorId != b.floorId
                ? 'Μεταφέρθηκε από άλλον όροφο.'
                : 'Νέα θέση στον ίδιο όροφο.',
          ),
        );
      }
    }
    for (final a in change.placementsAfter) {
      final key = (FloorPlanAuditCategory.placement, a.id);
      if (existedBefore(key) && !placementsBefore.containsKey(a.id)) {
        _reported.add(key);
        events.add(
          FloorPlanAuditEvent(
            kind: FloorPlanAuditEventKind.placementRestored,
            name: names.placement(a),
          ),
        );
      }
    }

    // Αντικείμενα με όνομα ή IP. Τα καλώδια που φεύγουν μαζί τους δεν
    // γράφονται ένα-ένα — ένα switch 48 θυρών θα έγραφε 48 γραμμές· τα λέει
    // η γραμμή του αντικειμένου.
    final objectsAfterIds = {for (final o in change.objectsAfter) o.id};
    final objectsBeforeIds = {for (final o in change.objectsBefore) o.id};
    final objectRemoved = change.objectsBefore.any(
      (o) => !objectsAfterIds.contains(o.id),
    );
    final objectReturned = change.objectsAfter.any(
      (o) => !objectsBeforeIds.contains(o.id),
    );
    final cablesAfterIds = {for (final c in change.cablesAfter) c.id};
    final cablesBeforeIds = {for (final c in change.cablesBefore) c.id};
    final cablesGone = [
      for (final c in change.cablesBefore)
        if (!cablesAfterIds.contains(c.id)) c,
    ];
    final cablesBack = [
      for (final c in change.cablesAfter)
        if (!cablesBeforeIds.contains(c.id)) c,
    ];
    String? withCables(int count) => count == 0
        ? null
        : count == 1
        ? 'Μαζί με 1 καλώδιο.'
        : 'Μαζί με $count καλώδια.';

    final namedGone = [
      for (final o in change.objectsBefore)
        if (!objectsAfterIds.contains(o.id) &&
            existedBefore((FloorPlanAuditCategory.object, o.id)) &&
            _objectName(o) != null)
          o,
    ];
    for (final o in namedGone) {
      _reported.add((FloorPlanAuditCategory.object, o.id));
      events.add(
        FloorPlanAuditEvent(
          kind: FloorPlanAuditEventKind.objectDeleted,
          name: _objectName(o)!,
          details: _joinDetails([
            _objectIp(o),
            if (namedGone.length == 1) withCables(cablesGone.length),
          ]),
        ),
      );
    }
    final namedBack = [
      for (final o in change.objectsAfter)
        if (!objectsBeforeIds.contains(o.id) &&
            existedBefore((FloorPlanAuditCategory.object, o.id)) &&
            _objectName(o) != null)
          o,
    ];
    for (final o in namedBack) {
      _reported.add((FloorPlanAuditCategory.object, o.id));
      events.add(
        FloorPlanAuditEvent(
          kind: FloorPlanAuditEventKind.objectRestored,
          name: _objectName(o)!,
          details: _joinDetails([
            _objectIp(o),
            if (namedBack.length == 1) withCables(cablesBack.length),
          ]),
        ),
      );
    }

    // Καλώδια που υπήρχαν πριν από τη συνεδρία.
    if (!objectRemoved) {
      for (final c in cablesGone) {
        final key = (FloorPlanAuditCategory.cable, c.id);
        if (!existedBefore(key)) continue;
        _reported.add(key);
        events.add(
          FloorPlanAuditEvent(
            kind: FloorPlanAuditEventKind.cableDisconnected,
            name: names.cable(c),
          ),
        );
      }
    }
    if (!objectReturned) {
      for (final c in cablesBack) {
        final key = (FloorPlanAuditCategory.cable, c.id);
        if (!existedBefore(key)) continue;
        _reported.add(key);
        events.add(
          FloorPlanAuditEvent(
            kind: FloorPlanAuditEventKind.cableReconnected,
            name: names.cable(c),
          ),
        );
      }
    }

    return events;
  }

  void _seeBefore((FloorPlanAuditCategory, int) key, String fingerprint) {
    _baseline.putIfAbsent(key, () => fingerprint);
    _current.putIfAbsent(key, () => fingerprint);
  }

  /// Πόσα προστέθηκαν, άλλαξαν και σβήστηκαν, ανά είδος — από την αρχή της
  /// συνεδρίας ως τώρα, χωρίς όσα πήραν δική τους γραμμή.
  FloorPlanAuditCounts get counts {
    final added = <FloorPlanAuditCategory, int>{};
    final changed = <FloorPlanAuditCategory, int>{};
    final removed = <FloorPlanAuditCategory, int>{};
    void bump(Map<FloorPlanAuditCategory, int> m, FloorPlanAuditCategory c) =>
        m[c] = (m[c] ?? 0) + 1;
    for (final entry in _current.entries) {
      final key = entry.key;
      if (_reported.contains(key)) continue;
      final was = _baseline[key];
      final now = entry.value;
      if (was == null && now != null) {
        bump(added, key.$1);
      } else if (was != null && now == null) {
        bump(removed, key.$1);
      } else if (was != null && now != null && was != now) {
        bump(changed, key.$1);
      }
    }
    return FloorPlanAuditCounts(
      added: added,
      changed: changed,
      removed: removed,
      patternChanged: _patternChanged,
    );
  }

  static String? _objectName(FloorPlanObject o) {
    final name = o.name?.trim() ?? '';
    if (name.isNotEmpty) return name;
    final ip = o.ip?.trim() ?? '';
    return ip.isEmpty ? null : ip;
  }

  static String? _objectIp(FloorPlanObject o) {
    final name = o.name?.trim() ?? '';
    final ip = o.ip?.trim() ?? '';
    return name.isEmpty || ip.isEmpty ? null : 'IP: $ip';
  }

  static String? _joinDetails(List<String?> parts) {
    final kept = [
      for (final p in parts)
        if (p != null && p.isNotEmpty) p,
    ];
    return kept.isEmpty ? null : kept.join(' ');
  }

  static String _fp(FloorPlanElement e) => '${e.toInsertMap()}';
  static String _fpObject(FloorPlanObject o) => '${o.toInsertMap()}';
  static String _fpPlacement(FloorPlanPlacement p) => '${p.toInsertMap()}';
  static String _fpCable(FloorPlanCable c) =>
      '${c.portA}/${c.sideA}-${c.portB}/${c.sideB}:${c.type}';
}

/// Τα νούμερα της σύνοψης.
class FloorPlanAuditCounts {
  const FloorPlanAuditCounts({
    required this.added,
    required this.changed,
    required this.removed,
    required this.patternChanged,
  });

  final Map<FloorPlanAuditCategory, int> added;
  final Map<FloorPlanAuditCategory, int> changed;
  final Map<FloorPlanAuditCategory, int> removed;
  final bool patternChanged;

  bool get isEmpty =>
      added.isEmpty && changed.isEmpty && removed.isEmpty && !patternChanged;

  /// Η σύνοψη όπως τη διαβάζει ο χρήστης στο Ιστορικό:
  /// «Προστέθηκαν: 12 τοίχοι, 3 χώροι. Άλλαξαν: 15 αντικείμενα.»
  String describe() {
    String part(String title, Map<FloorPlanAuditCategory, int> m) {
      final items = [
        for (final c in FloorPlanAuditCategory.values)
          if ((m[c] ?? 0) > 0) c.counted(m[c]!),
      ];
      return items.isEmpty ? '' : '$title: ${items.join(', ')}.';
    }

    final parts = [
      part('Προστέθηκαν', added),
      part('Άλλαξαν ή μετακινήθηκαν', changed),
      part('Σβήστηκαν', removed),
      if (patternChanged) 'Άλλαξε η εικόνα κάτοψης.',
    ].where((p) => p.isNotEmpty);
    return parts.isEmpty ? 'Καμία αλλαγή που να μένει.' : parts.join(' ');
  }

  /// Τα ίδια νούμερα σε μορφή για την αποθήκευση.
  Map<String, dynamic> toJson() => {
    for (final c in FloorPlanAuditCategory.values)
      if ((added[c] ?? 0) + (changed[c] ?? 0) + (removed[c] ?? 0) > 0)
        c.name: {
          if ((added[c] ?? 0) > 0) 'added': added[c],
          if ((changed[c] ?? 0) > 0) 'changed': changed[c],
          if ((removed[c] ?? 0) > 0) 'removed': removed[c],
        },
    if (patternChanged) 'pattern': true,
  };
}
