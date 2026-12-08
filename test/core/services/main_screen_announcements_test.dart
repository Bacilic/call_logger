// Ειδοποιήσεις που περιμένουν την κύρια οθόνη, αντί να ανοίγουν πάνω από την
// επιλογή χρήστη ή την κάρτα εκκίνησης.
//
//   flutter test test/core/services/main_screen_announcements_test.dart

import 'package:call_logger/core/services/main_screen_announcements.dart';
import 'package:call_logger/core/widgets/modal_route_tracker.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ένας διάλογος όπως τον βλέπει ο μετρητής: ελάχιστη «αναδυόμενη» διαδρομή.
/// Όχι `DialogRoute`: εκείνη θέλει ζωντανό context, ενώ ο μετρητής κοιτά μόνο
/// τον τύπο της διαδρομής.
Route<void> _dialog() => _TestPopupRoute();

class _TestPopupRoute extends PopupRoute<void> {
  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => const SizedBox.shrink();
}

void main() {
  late ModalRouteTracker dialogs;
  setUp(() {
    dialogs = ModalRouteTracker();
    MainScreenAnnouncements.resetForTest(dialogs: dialogs);
  });
  tearDown(MainScreenAnnouncements.resetForTest);

  test('πριν από την κύρια οθόνη η ειδοποίηση περιμένει', () {
    // Περιστατικό 28/10/2026: ο διάλογος του φακέλου αντιγράφων άνοιγε πάνω
    // από το «Ποιος χρησιμοποιεί την εφαρμογή;».
    var shown = 0;

    MainScreenAnnouncements.announce(() => shown++);

    expect(shown, 0);
  });

  test('μόλις εμφανιστεί η κύρια οθόνη, η ειδοποίηση βγαίνει μία φορά', () {
    var shown = 0;
    MainScreenAnnouncements.announce(() => shown++);

    MainScreenAnnouncements.open();
    MainScreenAnnouncements.open();

    expect(shown, 1);
  });

  test('με την κύρια οθόνη μπροστά, η ειδοποίηση βγαίνει αμέσως', () {
    var shown = 0;
    MainScreenAnnouncements.open();

    MainScreenAnnouncements.announce(() => shown++);

    expect(shown, 1);
  });

  test('όταν η κύρια οθόνη φύγει, η επόμενη ειδοποίηση περιμένει ξανά', () {
    // Αλλαγή βάσης: η κύρια οθόνη ξαναστήνεται, και στο μεταξύ μπορεί να
    // περάσουν πάλι επιλογή χρήστη και κάρτα εκκίνησης.
    var shown = 0;
    MainScreenAnnouncements.open();
    MainScreenAnnouncements.close();

    MainScreenAnnouncements.announce(() => shown++);
    expect(shown, 0);

    MainScreenAnnouncements.open();
    expect(shown, 1);
  });

  group('όσο ρωτά το κλείσιμο της εφαρμογής', () {
    // Περιστατικό 30/10/2026: ο διάλογος του φακέλου αντιγράφων άνοιγε πάνω
    // από την ερώτηση «Κλείσιμο εφαρμογής».
    test('η ειδοποίηση σωπαίνει, και βγαίνει με την «Επιστροφή»', () {
      var shown = 0;
      MainScreenAnnouncements.open();
      MainScreenAnnouncements.hold();

      MainScreenAnnouncements.announce(() => shown++);
      expect(shown, 0);

      MainScreenAnnouncements.release();
      expect(shown, 1);
    });

    test('η «Επιστροφή» πριν από την κύρια οθόνη δεν τη βγάζει νωρίς', () {
      var shown = 0;
      MainScreenAnnouncements.hold();
      MainScreenAnnouncements.announce(() => shown++);

      MainScreenAnnouncements.release();
      expect(shown, 0);

      MainScreenAnnouncements.open();
      expect(shown, 1);
    });
  });

  group('όσο ο χρήστης βρίσκεται σε άλλον διάλογο', () {
    // Περιστατικό 29/11/2026: στη διαγραφή τμήματος ο διάλογος του φακέλου
    // αντιγράφων άνοιξε πάνω από το «Δημιουργία νέου τμήματος» και το πάτημα
    // «Επιβεβαίωση» χάθηκε.
    test('η ειδοποίηση περιμένει, δεν ανοίγει από πάνω', () {
      var shown = 0;
      MainScreenAnnouncements.open();
      dialogs.didPush(_dialog(), null);

      MainScreenAnnouncements.announce(() => shown++);

      expect(shown, 0);
    });

    test('βγαίνει όταν κλείσει και ο τελευταίος, μετά από λίγη ηρεμία', () {
      fakeAsync((async) {
        var shown = 0;
        MainScreenAnnouncements.open();
        final first = _dialog();
        final second = _dialog();
        dialogs.didPush(first, null);
        dialogs.didPush(second, first);
        MainScreenAnnouncements.announce(() => shown++);

        dialogs.didPop(second, first);
        async.elapse(const Duration(seconds: 2));
        expect(shown, 0, reason: 'μένει ακόμη ένας ανοιχτός');

        dialogs.didPop(first, null);
        expect(shown, 0, reason: 'η ροή μπορεί να ανοίξει αμέσως το επόμενο');
        async.elapse(const Duration(seconds: 1));
        expect(shown, 1);
      });
    });

    test('ροή με διαδοχικά παράθυρα: το κενό ανάμεσά τους δεν της αρκεί', () {
      fakeAsync((async) {
        var shown = 0;
        MainScreenAnnouncements.open();
        final confirm = _dialog();
        dialogs.didPush(confirm, null);
        MainScreenAnnouncements.announce(() => shown++);

        // Η επιβεβαίωση κλείνει, η βάση απαντά, και ανοίγει το επόμενο βήμα.
        dialogs.didPop(confirm, null);
        async.elapse(const Duration(milliseconds: 200));
        final next = _dialog();
        dialogs.didPush(next, null);
        async.elapse(const Duration(seconds: 2));
        expect(shown, 0);

        dialogs.didPop(next, null);
        async.elapse(const Duration(seconds: 1));
        expect(shown, 1);
      });
    });
  });
}
