import 'dart:async';

import 'package:flutter/foundation.dart';

import '../widgets/modal_route_tracker.dart';

/// Ειδοποιήσεις που περιμένουν να φτάσει ο χειριστής στην κύρια οθόνη.
///
/// **Το περιστατικό (28/10/2026):** ο έλεγχος του φακέλου αντιγράφων τρέχει
/// στο παρασκήνιο από την πρώτη στιγμή της εκκίνησης, και ο διάλογός του
/// άνοιγε πάνω από ό,τι βρισκόταν μπροστά — και πάνω από το «Ποιος
/// χρησιμοποιεί την εφαρμογή;». Μια ερώτηση που δεν είναι επείγουσα έκλεβε
/// τη σειρά από μια που πρέπει να απαντηθεί πριν από οτιδήποτε άλλο.
///
/// **Ο κανόνας:** η πύλη ανοίγει μόνο όσο υπάρχει η κύρια οθόνη. Ό,τι ζητηθεί
/// νωρίτερα κρατιέται και εμφανίζεται μόλις ανοίξει — καμία ειδοποίηση δεν
/// χάνεται, απλώς περιμένει. Κάθε οθόνη πριν από την κύρια (κάρτα εκκίνησης,
/// επιλογή χρήστη, ορισμός διαχειριστή, οθόνη σφάλματος) καλύπτεται χωρίς να
/// χρειάζεται να το ξέρει.
///
/// **Και όσο ρωτά το κλείσιμο** («Κλείσιμο εφαρμογής» — [hold]/[release],
/// περιστατικό 30/10/2026): ο χρήστης αποφασίζει αν φεύγει, και μια
/// ειδοποίηση από πάνω θα του έκλεβε την ερώτηση. Με «Επιστροφή» βγαίνει· με
/// «Κλείσιμο» η εφαρμογή κλείνει χωρίς αυτήν.
///
/// **Και όσο ο χρήστης βρίσκεται σε άλλον διάλογο** (περιστατικό 29/11/2026):
/// στη διαγραφή τμήματος ο διάλογος του φακέλου αντιγράφων άνοιξε πάνω από το
/// «Δημιουργία νέου τμήματος» και το πάτημα «Επιβεβαίωση» χάθηκε. Η ειδοποίηση
/// περιμένει να κλείσουν **όλοι** οι διάλογοι, και μετά [settleDelay] ηρεμίας:
/// πολλές ροές κλείνουν ένα παράθυρο, ρωτούν τη βάση και ανοίγουν το επόμενο,
/// και η ειδοποίηση δεν πρέπει να χωθεί σε αυτό το κενό.
class MainScreenAnnouncements {
  MainScreenAnnouncements._();

  static bool _open = false;
  static bool _held = false;
  static final List<void Function()> _pending = [];

  /// Ποιος ξέρει τους ανοιχτούς διαλόγους — ο παρατηρητής της εφαρμογής.
  static ModalRouteTracker _dialogs = appModalRouteTracker;
  static bool _listeningToDialogs = false;
  static Timer? _settle;

  /// Πόση ηρεμία χωρίς κανέναν διάλογο χρειάζεται πριν βγει μια ειδοποίηση.
  static const Duration settleDelay = Duration(milliseconds: 500);

  /// Είναι η κύρια οθόνη μπροστά στον χειριστή;
  static bool get isOpen => _open;

  /// Πρέπει τώρα να περιμένει κάθε ειδοποίηση; Ναι όσο ρωτά το κλείσιμο της
  /// εφαρμογής ή υπάρχει **οποιοσδήποτε** ανοιχτός διάλογος.
  static bool get isHeld => _held || _dialogs.hasOpenDialog;

  /// Εμφανίζει τώρα, αν η κύρια οθόνη υπάρχει και τίποτα δεν την κρατά·
  /// αλλιώς μόλις γίνει.
  static void announce(void Function() show) {
    if (_open && !isHeld) {
      show();
      return;
    }
    _pending.add(show);
    _listenToDialogs();
  }

  static void _listenToDialogs() {
    if (_listeningToDialogs) return;
    _listeningToDialogs = true;
    _dialogs.addAllClosedListener(_onAllDialogsClosed);
  }

  /// Έκλεισε ο τελευταίος διάλογος: ό,τι περίμενε βγαίνει μετά την ηρεμία, αν
  /// στο μεταξύ δεν άνοιξε άλλος (το [_flush] ξαναρωτά).
  static void _onAllDialogsClosed() {
    if (_pending.isEmpty) return;
    _settle?.cancel();
    _settle = Timer(settleDelay, _flush);
  }

  /// Η κύρια οθόνη εμφανίστηκε: ό,τι περίμενε, βγαίνει με τη σειρά του.
  static void open() {
    _open = true;
    _flush();
  }

  /// Η ερώτηση κλεισίματος είναι μπροστά: ό,τι ζητηθεί περιμένει.
  static void hold() => _held = true;

  /// Ο χρήστης επέστρεψε στην εφαρμογή: ό,τι περίμενε βγαίνει, αν η κύρια
  /// οθόνη είναι μπροστά.
  static void release() {
    _held = false;
    _flush();
  }

  static void _flush() {
    if (!_open || isHeld) return;
    final waiting = List.of(_pending);
    _pending.clear();
    for (final show in waiting) {
      show();
    }
  }

  /// Η κύρια οθόνη έφυγε (π.χ. αλλαγή βάσης): ό,τι ζητηθεί ως την επόμενη
  /// εμφάνισή της περιμένει ξανά.
  static void close() => _open = false;

  /// Μηδενισμός για τα τεστ — η κατάσταση είναι καθολική. Το [dialogs] δίνει
  /// δικό του μετρητή διαλόγων, ώστε το τεστ να μην αγγίζει της εφαρμογής.
  @visibleForTesting
  static void resetForTest({ModalRouteTracker? dialogs}) {
    _open = false;
    _held = false;
    _pending.clear();
    _settle?.cancel();
    _settle = null;
    if (_listeningToDialogs) {
      _dialogs.removeAllClosedListener(_onAllDialogsClosed);
      _listeningToDialogs = false;
    }
    _dialogs = dialogs ?? appModalRouteTracker;
  }
}
