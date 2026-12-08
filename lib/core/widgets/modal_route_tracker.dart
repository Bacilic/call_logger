import 'package:flutter/material.dart';

/// Μετρά πόσοι διάλογοι είναι ανοιχτοί αυτή τη στιγμή.
///
/// Υπάρχει για μία ερώτηση: «δουλεύει τώρα ο χρήστης πάνω σε κάτι;». Την κάνει
/// η αυτόματη ανανέωση της κοινόχρηστης βάσης, ώστε να μην τραβήξει το χαλί
/// κάτω από τα πόδια κάποιου που γράφει λύση σε διάλογο.
///
/// **Ένα σημείο για όλους τους διαλόγους:** μπαίνει στα `navigatorObservers`
/// της εφαρμογής, οπότε πιάνει κάθε `showDialog` — και τα 295 σημεία της
/// εφαρμογής — χωρίς κανένα από αυτά να χρειάζεται να το ξέρει.
///
/// Μετρά μόνο [PopupRoute] (διάλογοι, μενού, φύλλα): η κανονική πλοήγηση
/// ανάμεσα σε οθόνες δεν είναι «απασχόληση».
class ModalRouteTracker extends NavigatorObserver {
  /// Οι ανοιχτοί διάλογοι, με τη σειρά που άνοιξαν — ο τελευταίος είναι αυτός
  /// που βλέπει ο χρήστης.
  final List<Route<dynamic>> _open = <Route<dynamic>>[];

  /// Υπάρχει ανοιχτός διάλογος — η ερώτηση του «Χ» πριν το κλείσιμο.
  bool get hasOpenDialog => _open.isNotEmpty;

  /// Ο διάλογος στην κορυφή, `null` όταν δεν υπάρχει κανένας.
  Route<dynamic>? get topDialog => _open.isEmpty ? null : _open.last;

  /// Ο ψηλότερος ανοιχτός διάλογος που **αξίζει ερώτηση** στο κλείσιμο.
  ///
  /// Παραλείπει όσους μόνο δείχνουν στοιχεία ([readOnlyRouteSettings]): εκεί
  /// δεν υπάρχει τίποτα να χαθεί. Απόφαση Διευθυντή 24/10/2026, μετά από
  /// ερώτηση «ανοιχτό ζήτημα» πάνω από τις «Αναφορές Εκκρεμοτήτων». Μια φόρμα
  /// κάτω ή πάνω από τέτοιο παράθυρο ρωτά κανονικά.
  Route<dynamic>? get topDialogNeedingAttention {
    for (final route in _open.reversed) {
      if (!_isReadOnly(route.settings)) return route;
    }
    return null;
  }

  /// Όσοι περιμένουν να κλείσει ο **τελευταίος** ανοιχτός διάλογος.
  ///
  /// Έτσι μια κρατημένη ανανέωση ή ειδοποίηση εκτελείται με το που
  /// ελευθερώνεται ο χρήστης, αντί να περιμένει τον επόμενο κύκλο της.
  ///
  /// **Λίστα και όχι μία θέση:** ακούνε και η ανανέωση της κοινόχρηστης βάσης
  /// και οι ειδοποιήσεις της κύριας οθόνης. Με μία θέση, ο δεύτερος που
  /// γραφόταν έσβηνε σιωπηλά τον πρώτο.
  final List<VoidCallback> _allClosedListeners = <VoidCallback>[];

  void addAllClosedListener(VoidCallback listener) =>
      _allClosedListeners.add(listener);

  void removeAllClosedListener(VoidCallback listener) =>
      _allClosedListeners.remove(listener);

  /// Ο ανοιχτός διάλογος αντέχει ανανέωση **όσο** αυτή η συνθήκη είναι αληθής.
  ///
  /// Υπάρχει για μία οθόνη με ξεχωριστή ανάγκη: η Αναφορά Lansweeper είναι
  /// διάλογος, και είναι ακριβώς εκείνη που χρειάζεται περισσότερο τη φρεσκάδα
  /// — δύο άνθρωποι δουλεύουν την ίδια ουρά κάθε μεσημέρι. Όσο ο χρήστης δεν
  /// έχει τσεκάρει καμία κλήση, η λίστα μπορεί να ανανεωθεί χωρίς να του
  /// χαλάσει τίποτα· μόλις επιλέξει, παγώνει.
  ///
  /// **Συνθήκη και όχι σημαία:** η επιλογή αλλάζει σε επτά σημεία μέσα στον
  /// διάλογο. Μια σημαία θα ήθελε ενημέρωση σε καθένα, και το πρώτο που θα την
  /// ξεχνούσε θα άφηνε την ουρά παγωμένη για πάντα.
  bool Function()? refreshTolerantWhile;

  /// Δουλεύει τώρα ο χρήστης πάνω σε κάτι που δεν πρέπει να διακοπεί;
  bool get isUserBusy {
    if (_open.isEmpty) return false;
    final tolerant = refreshTolerantWhile;
    // Μόνο όταν ο ανεκτικός διάλογος είναι ο ΜΟΝΟΣ ανοιχτός: ένας δεύτερος από
    // πάνω του (επιβεβαίωση, φόρμα, επιλογέας) σημαίνει ότι ο χρήστης όντως
    // δουλεύει, ό,τι κι αν λέει ο από κάτω.
    if (tolerant != null && _open.length == 1 && tolerant()) return false;
    return true;
  }

  bool _counts(Route<dynamic>? route) => route is PopupRoute;

  void _release(Route<dynamic> route) {
    if (!_open.remove(route)) return;
    if (_open.isNotEmpty) return;
    for (final listener in List.of(_allClosedListeners)) {
      listener();
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route)) _open.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route)) _release(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route)) _release(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null && _counts(oldRoute)) {
      final index = _open.indexOf(oldRoute);
      if (index >= 0 && newRoute != null && _counts(newRoute)) {
        _open[index] = newRoute;
        return;
      }
      _release(oldRoute);
    }
    if (newRoute != null && _counts(newRoute)) _open.add(newRoute);
  }
}

/// Η σήμανση των παραθύρων που **μόνο δείχνουν** στοιχεία — στατιστικά,
/// αναφορές αποτελεσμάτων, προεπισκοπήσεις.
///
/// Δηλώνεται στο σημείο που ανοίγει το παράθυρο (`routeSettings:`), ώστε η
/// απόφαση να ζει δίπλα σε αυτόν που ξέρει τι κάνει το παράθυρο. Το κλείσιμο
/// της εφαρμογής δεν ρωτά γι' αυτά — δες [ModalRouteTracker.topDialogNeedingAttention].
const RouteSettings readOnlyRouteSettings = RouteSettings(name: 'read-only');

/// Η ίδια σήμανση για παράθυρο που **μόνο δείχνει όσο** ισχύει το
/// [whileTrue] — π.χ. ο χάρτης κτιρίου στην «Προβολή», όχι στην
/// «Επεξεργασία». Η συνθήκη ρωτιέται τη στιγμή του κλεισίματος, όχι όταν
/// ανοίγει το παράθυρο.
RouteSettings readOnlyRouteSettingsWhile(bool Function() whileTrue) =>
    RouteSettings(name: _readOnlyWhileName, arguments: whileTrue);

const String _readOnlyWhileName = 'read-only-while';

bool _isReadOnly(RouteSettings settings) => switch (settings.name) {
  'read-only' => true,
  _readOnlyWhileName => switch (settings.arguments) {
    final bool Function() whileTrue => whileTrue(),
    _ => false,
  },
  _ => false,
};

/// Ο παρατηρητής της τρέχουσας συνεδρίας.
///
/// Καθολικός επίτηδες: ο `NavigatorObserver` δηλώνεται στο `MaterialApp`, πολύ
/// πάνω από όποιον ρωτά. Ένα δεύτερο αντίγραφο θα μετρούσε τους μισούς
/// διαλόγους και θα απαντούσε «ελεύθερος» ενώ κάποιος γράφει.
final ModalRouteTracker appModalRouteTracker = ModalRouteTracker();
