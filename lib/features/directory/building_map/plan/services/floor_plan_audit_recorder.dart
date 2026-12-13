import '../../../../../core/database/floor_plan_audit_repository.dart';
import 'floor_plan_audit_tally.dart';

/// Πόση παύση χωρίς καμία αλλαγή κλείνει τη συνεδρία σχεδίασης: ο χάρτης
/// που μένει ανοιχτός όλη μέρα δεν γράφει «08:00–16:00» (απόφαση 10/12/2026).
const Duration kFloorPlanAuditIdleGap = Duration(minutes: 30);

/// Γράφει στο Ιστορικό ό,τι γίνεται σε **έναν** όροφο, όσο είναι ανοιχτός.
///
/// Φτιάχνεται μαζί με την οθόνη σχεδίασης του ορόφου και πεθαίνει μαζί της —
/// άρα το κλείσιμο του ορόφου ή η μετάβαση σε άλλον κλείνει τη συνεδρία χωρίς
/// να χρειαστεί να το θυμηθεί κανείς. Το άνοιγμα μόνο για να κοιτάξει κανείς
/// δεν γράφει τίποτα: η σύνοψη γεννιέται με την πρώτη αλλαγή.
///
/// Οι εγγραφές μπαίνουν σε σειρά, ώστε η ενημέρωση της σύνοψης να μη φτάσει
/// ποτέ πριν από τη γέννησή της.
class FloorPlanAuditRecorder {
  FloorPlanAuditRecorder({
    required FloorPlanAuditRepository repository,
    required this.floorId,
    required this.floorLabel,
    required this.onError,
    DateTime Function()? now,
    this.idleGap = kFloorPlanAuditIdleGap,
  }) : _repo = repository,
       _now = now ?? DateTime.now;

  final FloorPlanAuditRepository _repo;
  final int floorId;
  final String floorLabel;
  final Duration idleGap;
  final DateTime Function() _now;

  /// Μήνυμα προς τον χρήστη όταν το Ιστορικό δεν γράφεται. Δίνεται **μία**
  /// φορά: η σχεδίαση συνεχίζει κανονικά, και ένα μήνυμα σε κάθε κλικ θα
  /// έκανε την οθόνη άχρηστη.
  final void Function(String message) onError;

  _Session? _current;
  bool _errorShown = false;
  Future<void> _queue = Future.value();

  /// Ολοκληρώνεται όταν γραφτούν όσα έχουν ζητηθεί ως τώρα.
  Future<void> get idle => _queue;

  /// Καταχωρεί μια κίνηση του χάρτη.
  void record(FloorPlanAuditChange change, FloorPlanAuditNames names) {
    final session = _session();
    final events = session.tally.apply(change, names);
    _write(events, session);
  }

  /// Η εικόνα κάτοψης άλλαξε, σβήστηκε, μετακινήθηκε ή βαθμονομήθηκε.
  void notePatternChanged() {
    final session = _session();
    session.tally.notePatternChanged();
    _write(const [], session);
  }

  /// Ο όροφος πέρασε στον νέο χάρτη. Γράφεται χωριστά από την ενεργοποίηση:
  /// αν το Ιστορικό δεν γραφτεί, ο όροφος έχει ήδη περάσει.
  void floorActivated() {
    _enqueue(
      () => _repo.logFloor(
        action: FloorPlanAuditActions.activateFloor,
        floorId: floorId,
        floorLabel: floorLabel,
      ),
    );
  }

  _Session _session() {
    final now = _now();
    var session = _current;
    if (session == null || now.difference(session.lastAt) > idleGap) {
      session = _current = _Session(now);
    }
    session.lastAt = now;
    return session;
  }

  void _write(List<FloorPlanAuditEvent> events, _Session session) {
    final counts = session.tally.counts;
    final startedAt = session.startedAt;
    final details =
        '${_time(startedAt)}–${_time(session.lastAt)}. '
        '${counts.describe()}';
    _enqueue(() async {
      for (final e in events) {
        await _repo.logEvent(
          floorId: floorId,
          floorLabel: floorLabel,
          action: e.kind.action,
          name: e.name,
          details: e.details,
        );
      }
      // Η συνεδρία που άλλαξε ακόμη μόνο ό,τι πήρε δική του γραμμή δεν
      // γεννά σύνοψη· αν γεννήθηκε ήδη, κρατά τα νούμερα σωστά ακόμη κι αν
      // μια αναίρεση τα μηδένισε.
      final id = session.summaryId;
      if (id == null) {
        if (counts.isEmpty) return;
        session.summaryId = await _repo.insertSession(
          floorId: floorId,
          floorLabel: floorLabel,
          startedAt: startedAt,
          details: details,
          counts: counts.toJson(),
        );
      } else {
        await _repo.updateSession(
          id,
          details: details,
          counts: counts.toJson(),
        );
      }
    });
  }

  /// Βάζει μια εγγραφή στη σειρά· η αποτυχία της δεν σταματά τις επόμενες.
  void _enqueue(Future<void> Function() write) {
    _queue = _queue.then((_) async {
      try {
        await write();
      } catch (e) {
        if (_errorShown) return;
        _errorShown = true;
        onError('Το Ιστορικό του χάρτη δεν γράφτηκε: $e');
      }
    });
  }

  static String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';
}

/// Μία συνεδρία: τα νούμερά της και η γραμμή-σύνοψη που της ανήκει.
class _Session {
  _Session(this.startedAt) : lastAt = startedAt;

  final FloorPlanAuditTally tally = FloorPlanAuditTally();
  final DateTime startedAt;
  DateTime lastAt;
  int? summaryId;
}
