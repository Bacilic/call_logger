import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Τοπικό [ScaffoldMessenger] μέσα σε διάλογο — τα snackbar εμφανίζονται πάνω
/// από το σκούρο φόντο του διαλόγου, όχι θολά πίσω του.
///
/// **Το κλείσιμο του παραθύρου περνά ανέπαφο.** Το [Scaffold] που χρειάζεται
/// το snackbar απλώνεται σε όλη την οθόνη: τρώει το κλικ έξω από το παράθυρο
/// (δεν φτάνει ποτέ στο φόντο του διαλόγου) και κρατά το Esc για τον εαυτό
/// του (η δική του ενέργεια «κλείσε το πλαϊνό μενού» είναι πιο κοντά στο
/// πεδίο με την εστίαση από εκείνη του διαλόγου). Γι' αυτό εδώ ξαναδίνονται
/// και τα δύο στον διάλογο, **με τους δικούς του όρους**: κλείνει μόνο όπου
/// ο διάλογος ανοίχτηκε με `barrierDismissible: true`, και πάντα μέσω
/// `maybePop`, ώστε ο φρουρός εξόδου μιας φόρμας να ρωτά κανονικά.
class DialogSnackbarScope extends StatelessWidget {
  const DialogSnackbarScope({
    required this.messengerKey,
    required this.child,
    this.messageContextKey,
    super.key,
  });

  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final Widget child;

  /// Σημείο **μέσα** στο φύλλο μηνυμάτων — βλ. [DialogSnackbarHost.messageContext].
  final GlobalKey? messageContextKey;

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final dismissible = route is PopupRoute && route.barrierDismissible;
    return ScaffoldMessenger(
      key: messengerKey,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Actions(
          actions: <Type, Action<Intent>>{
            DismissIntent: _DismissDialogAction(context, enabled: dismissible),
          },
          child: Stack(
            children: [
              // Το «φόντο» που βλέπει ο χρήστης έξω από το παράθυρο.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: dismissible
                      ? () => Navigator.of(context).maybePop()
                      : null,
                ),
              ),
              KeyedSubtree(key: messageContextKey, child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// Το Esc του διαλόγου, όπως θα το χειριζόταν ο ίδιος χωρίς [Scaffold].
class _DismissDialogAction extends DismissAction {
  _DismissDialogAction(this.context, {required this.enabled});

  final BuildContext context;
  final bool enabled;

  @override
  bool isEnabled(DismissIntent intent) => enabled;

  @override
  void invoke(DismissIntent intent) {
    unawaited(Navigator.of(context).maybePop());
  }
}

/// Mixin για State διαλόγου με τοπικό messenger και προαιρετική αντιγραφή κειμένου.
mixin DialogSnackbarHost<T extends StatefulWidget> on State<T> {
  final GlobalKey<ScaffoldMessengerState> dialogMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  /// Δίνεται στο [DialogSnackbarScope.messageContextKey].
  final GlobalKey dialogMessageContextKey = GlobalKey();

  /// Context για μηνύματα που αφορούν τη φόρμα **όσο μένει ανοιχτή**.
  ///
  /// Το `context` του ίδιου του State κάθεται **πάνω** από το φύλλο μηνυμάτων,
  /// οπότε `ScaffoldMessenger.of(context)` βρίσκει την οθόνη από κάτω — σωστό
  /// για το «Αποθηκεύτηκε» μετά το κλείσιμο, λάθος για μια απόρριψη, που
  /// βγαίνει θολή πίσω από το σκούρο φόντο. Αυτό εδώ κάθεται **μέσα**. Πριν
  /// χτιστεί το φύλλο (ή χωρίς αυτό) πέφτει στο `context`, ώστε το μήνυμα να
  /// μη χαθεί.
  BuildContext get messageContext =>
      dialogMessageContextKey.currentContext ?? context;

  /// Εμφανίζει το μήνυμα στον τοπικό messenger του διαλόγου· αν εκείνος δεν
  /// μπορεί να το δείξει, πέφτει στον ριζικό.
  ///
  /// **Γιατί υπάρχει η εφεδρεία:** ένας [ScaffoldMessenger] χωρίς [Scaffold]
  /// από κάτω δεν έχει πού να εμφανίσει τίποτα. Σε debug σκάει με
  /// «no descendant Scaffolds» τη στιγμή που ο κώδικας πάει να μιλήσει στον
  /// χρήστη· σε release δεν σκάει, απλώς **χάνει σιωπηλά** το μήνυμα — που
  /// είναι χειρότερο. Γι' αυτό ο έλεγχος γίνεται στο δέντρο και όχι με
  /// `try/catch`: το `catch` πιάνει μόνο το debug σύμπτωμα.
  ///
  /// Η κατάσταση προκύπτει όταν ένας διάλογος δηλώνει σκέτο
  /// [ScaffoldMessenger] αντί για [DialogSnackbarScope] — αναγκαστική επιλογή
  /// μέσα σε `DraggableDialogShell`, που απαγορεύει τοπικό `Scaffold` επειδή
  /// σκοτώνει το κλείσιμο με κλικ στο φόντο.
  void showDialogSnackBar(SnackBar snackBar, {String? copyText}) {
    if (!mounted) return;
    final toShow = _composeSnackBar(snackBar, copyText);
    final local = dialogMessengerKey.currentState;
    if (local != null && _canPresent(dialogMessengerKey.currentContext)) {
      _replaceCurrent(local, toShow);
      return;
    }
    final root = ScaffoldMessenger.maybeOf(context);
    if (root != null) _replaceCurrent(root, toShow);
  }

  /// Κλείνει τον διάλογο και δείχνει το μήνυμα στην **οθόνη από κάτω**.
  ///
  /// Για μηνύματα που πρέπει να φανούν *αφού* κλείσει ο διάλογος («Κλήση
  /// αποθηκεύτηκε»). Ο messenger της οθόνης βρίσκεται **πριν** το κλείσιμο και
  /// από το `context` του ίδιου του State — που κάθεται πάνω από το
  /// [DialogSnackbarScope] του διαλόγου. Ένα `context` από μέσα στον διάλογο
  /// (π.χ. ενός `LayoutBuilder`) βρίσκει τον τοπικό messenger, που πεθαίνει με
  /// τον διάλογο, και το μήνυμα χάνεται χωρίς να φανεί ποτέ.
  void closeDialogWithSnackBar<R>(SnackBar snackBar, {R? result}) {
    if (!mounted) return;
    final screenMessenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop(result);
    if (screenMessenger != null) _replaceCurrent(screenMessenger, snackBar);
  }

  /// Το νέο μήνυμα παίρνει **αμέσως** τη θέση του προηγούμενου.
  ///
  /// Ο [ScaffoldMessenger] βάζει από μόνος του τα μηνύματα σε ουρά. Σε
  /// εφαρμογή γραφείου αυτό είναι πάντα λάθος: ο χρήστης θέλει να διαβάσει
  /// ό,τι αφορά την **τελευταία** του ενέργεια, όχι μια προηγούμενη — και
  /// ένα μήνυμα με υπολογισμένο χρόνο («ξαναδοκιμάζεται σε 5 λεπτά») παγώνει
  /// τη στιγμή που εμφανίζεται. Χειρότερα: όταν αυτό που κάθεται μπροστά δεν
  /// φεύγει μόνο του, η ουρά δεν προχωρά ποτέ και ο διάλογος βουβαίνεται.
  static void _replaceCurrent(
    ScaffoldMessengerState messenger,
    SnackBar snackBar,
  ) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(snackBar);
  }

  /// True όταν κάτω από τον [ScaffoldMessenger] υπάρχει [Scaffold] να
  /// φιλοξενήσει το snackbar.
  static bool _canPresent(BuildContext? messengerContext) {
    if (messengerContext == null) return false;
    var found = false;
    void visit(Element element) {
      if (found) return;
      if (element.widget is Scaffold) {
        found = true;
        return;
      }
      element.visitChildren(visit);
    }

    messengerContext.visitChildElements(visit);
    return found;
  }

  /// Το snackbar όπως θα εμφανιστεί: με κουμπί αντιγραφής όταν ζητηθεί.
  ///
  /// Το `SnackBar` δεν έχει `copyWith`, οπότε το αντίγραφο χτίζεται στο χέρι.
  /// Αντιγράφονται **όλα** τα πεδία, με πρότυπο το `SnackBar.withAnimation` του
  /// ίδιου του framework — αλλάζει μόνο το `content`.
  ///
  /// Η πληρότητα δεν είναι σχολαστικότητα: όσο μεταφέρονταν μόνο η διάρκεια και
  /// η συμπεριφορά, κάθε άλλη ρύθμιση του καλούντος έσβηνε σιωπηλά μόλις ζητούσε
  /// αντιγραφή — ένα χρώμα φόντου ή ένα πλάτος χάνονταν χωρίς προειδοποίηση από
  /// τον μεταγλωττιστή. Αν κάποτε προστεθεί νέο πεδίο στο `SnackBar`, η λίστα
  /// εδώ ενημερώνεται από εκεί.
  SnackBar _composeSnackBar(SnackBar snackBar, String? copyText) {
    final textToCopy = (copyText ?? '').trim();
    if (textToCopy.isEmpty) return snackBar;
    return SnackBar(
      key: snackBar.key,
      content: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: snackBar.content),
          IconButton(
            tooltip: 'Αντιγραφή',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            icon: const Icon(Icons.content_copy_outlined, size: 18),
            color: Theme.of(context).colorScheme.inversePrimary,
            onPressed: () => unawaited(_copyDialogSnackBarText(textToCopy)),
          ),
        ],
      ),
      backgroundColor: snackBar.backgroundColor,
      elevation: snackBar.elevation,
      margin: snackBar.margin,
      padding: snackBar.padding,
      width: snackBar.width,
      shape: snackBar.shape,
      hitTestBehavior: snackBar.hitTestBehavior,
      behavior: snackBar.behavior,
      action: snackBar.action,
      actionOverflowThreshold: snackBar.actionOverflowThreshold,
      showCloseIcon: snackBar.showCloseIcon,
      closeIconColor: snackBar.closeIconColor,
      duration: snackBar.duration,
      persist: snackBar.persist,
      animation: snackBar.animation,
      onVisible: snackBar.onVisible,
      dismissDirection: snackBar.dismissDirection,
      clipBehavior: snackBar.clipBehavior,
    );
  }

  Future<void> _copyDialogSnackBarText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    showDialogSnackBar(
      const SnackBar(
        content: Text('Αντιγραφή στο πρόχειρο.'),
        duration: Duration(seconds: 2),
      ),
    );
  }
}
