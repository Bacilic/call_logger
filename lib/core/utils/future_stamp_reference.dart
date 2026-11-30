import 'package:flutter/foundation.dart';

/// Από πότε μετράμε τον χρόνο που πέρασε από μια σφραγίδα ώρας, όταν αυτή
/// είναι στο μέλλον.
///
/// Η σφραγίδα τη γράφει το ρολόι **άλλου** σταθμού (ίχνος ζωής, ώρα
/// τελευταίου αντιγράφου ασφαλείας). Αν εκείνο πάει μπροστά, η αφαίρεση
/// «τώρα − σφραγίδα» βγαίνει αρνητική ώσπου να φτάσει εκείνη η ώρα: ο νεκρός
/// σταθμός μετρά ως «μόλις τώρα», και το αντίγραφο ως «μόλις έγινε».
///
/// Σωστό ρολόι δεν υπάρχει για να το ρωτήσουμε, αλλά η διάρκεια δεν το
/// χρειάζεται: θυμόμαστε πότε **είδαμε** για πρώτη φορά αυτή τη σφραγίδα, και
/// μετράμε από εκεί. Ο σταθμός που ζει γράφει νέα σφραγίδα σε κάθε παλμό, άρα
/// μένει φρέσκος· ο νεκρός αφήνει την ίδια, και παλιώνει όπως κάθε φάντασμα.
///
/// **Ο κανόνας ζει μόνο εδώ.** Κάθε μνήμη ([FutureStampReference.new]) είναι
/// ανεξάρτητη· η [instance] είναι η κοινή της διεργασίας, ώστε όλες οι οθόνες
/// και οι φρουροί να κρίνουν το ίδιο ίχνος από το ίδιο σημείο.
class FutureStampReference {
  FutureStampReference();

  static final FutureStampReference instance = FutureStampReference();

  /// Ανά σφραγίδα ([key]): η τιμή που είδαμε και πότε την πρωτοείδαμε.
  final Map<String, ({DateTime stamp, DateTime firstSeen})> _seen = {};

  /// Η στιγμή από την οποία μετρά ο χρόνος της σφραγίδας [key] με τιμή
  /// [stamp], τη στιγμή [now].
  ///
  /// Σφραγίδα όχι στο μέλλον: η ίδια — ο κανόνας μένει όπως ήταν. Η πρώτη
  /// ματιά θυμάται και τότε, ώστε αν γυρίσει πίσω το δικό μας ρολόι η μέτρηση
  /// να συνεχίσει από όταν την είδαμε, αντί να ξεκινήσει από την αρχή.
  DateTime measureFrom({
    required String key,
    required DateTime stamp,
    required DateTime now,
  }) {
    final known = _seen[key];
    final firstSeen = (known != null && known.stamp == stamp)
        ? known.firstSeen
        : now;
    if (!stamp.isAfter(now)) {
      _seen[key] = (stamp: stamp, firstSeen: firstSeen);
      return stamp;
    }
    // Το δικό μας ρολόι γύρισε πίσω μετά την πρώτη ματιά: από τώρα, αλλιώς η
    // μέτρηση θα ξανάβγαινε αρνητική.
    final from = firstSeen.isAfter(now) ? now : firstSeen;
    _seen[key] = (stamp: stamp, firstSeen: from);
    return from;
  }

  /// Ξεχνά κάθε σφραγίδα εκτός από τις [keys] — για καλούντα με σταθερό,
  /// μικρό σύνολο σφραγίδων.
  void retainOnly(Set<String> keys) =>
      _seen.removeWhere((key, _) => !keys.contains(key));

  @visibleForTesting
  void reset() => _seen.clear();
}

/// Καθαρή αφετηρία για τεστ που κρίνουν ίχνη με ώρα στο μέλλον.
@visibleForTesting
void resetFutureStampReferenceForTests() =>
    FutureStampReference.instance.reset();
