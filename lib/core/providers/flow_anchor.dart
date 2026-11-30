import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/transient_database_notice.dart';

/// Ό,τι χρειάζεται μια ροή με αναμονή για να **τελειώσει**, πιασμένο πριν από
/// την αναμονή.
///
/// Το `WidgetRef` και το `BuildContext` πεθαίνουν μαζί με την οθόνη. Αν ο
/// χρήστης φύγει όσο τρέχει ένα αντίγραφο ή μια διαγραφή, κάθε `ref.read` μετά
/// την αναμονή ρίχνει `StateError` και τα υπόλοιπα βήματα χάνονται (το
/// αντίγραφο φτιάχτηκε αλλά δεν σημειώθηκε, η διαγραφή έγινε αλλά ο Κατάλογος
/// δεν ενημερώθηκε). Ο κάτοχος των providers της εφαρμογής και ο «ταχυδρόμος»
/// μηνυμάτων της δεν κλείνουν ποτέ.
///
/// **Συμβόλαιο:** μια ροή που περιμένει κάτι μακρύ δεν στηρίζεται στην οθόνη
/// που την ξεκίνησε. Παίρνει `FlowAnchor.of(context)` ΠΡΙΝ από το πρώτο
/// `await` και μετά από αυτό χρησιμοποιεί μόνο το [container] και το
/// [showSnackBar]. Ό,τι αφορά την ίδια την οθόνη (διάλογος, `setState`)
/// φυλάγεται με [screenAlive].
class FlowAnchor {
  FlowAnchor.of(BuildContext context)
    : container = ProviderScope.containerOf(context, listen: false),
      colorScheme = Theme.of(context).colorScheme,
      _context = context;

  /// Ο κάτοχος των providers — ζει όσο η εφαρμογή.
  final ProviderContainer container;

  /// Τα χρώματα του θέματος τη στιγμή που ξεκίνησε η ροή, για μηνύματα που
  /// θα εμφανιστούν όταν η οθόνη ίσως δεν υπάρχει πια.
  final ColorScheme colorScheme;

  final BuildContext _context;

  /// Η οθόνη που ξεκίνησε τη ροή είναι ακόμη ανοιχτή.
  bool get screenAlive => _context.mounted;

  /// Εκεί που βρίσκεται ο χρήστης: στην οθόνη της ροής αν ζει ακόμη, αλλιώς
  /// στον «ταχυδρόμο» της εφαρμογής, ώστε το αποτέλεσμα να μη χαθεί.
  ScaffoldMessengerState? get messenger => _context.mounted
      ? ScaffoldMessenger.maybeOf(_context)
      : appScaffoldMessengerKey.currentState;

  /// Εμφανίζει το μήνυμα εκεί που βρίσκεται ο χρήστης.
  void showSnackBar(SnackBar snackBar) => messenger?.showSnackBar(snackBar);
}
