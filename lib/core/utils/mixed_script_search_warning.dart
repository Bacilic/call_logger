import 'mixed_script_detector.dart';

/// Η προειδοποίηση κάτω από ένα πεδίο αναζήτησης όταν κάποια λέξη αναμειγνύει
/// ελληνικά με λατινικά γράμματα — π.χ. «ΡC2500» με ελληνικό Ρ, που μοιάζει
/// ίδιο με το «PC2500» αλλά δεν το βρίσκει.
///
/// Κρίνεται ανά λέξη: το «εκτυπωτής PC2500» δεν προειδοποιεί. Η αναζήτηση δεν
/// εμποδίζεται· είναι μόνο ένδειξη. Επιστρέφει `null` όταν δεν υπάρχει τίποτα.
String? mixedScriptSearchWarning(String text) {
  final words = <String>{
    for (final finding in findMixedScriptWords(text))
      if (finding.kind == MixedScriptKind.mixedAlphabets) finding.word,
  };
  if (words.isEmpty) return null;
  final quoted = words.map((w) => '«$w»').join(', ');
  return words.length == 1
      ? 'Το $quoted αναμειγνύει ελληνικά και λατινικά γράμματα — ίσως δεν βρεθεί'
      : 'Τα $quoted αναμειγνύουν ελληνικά και λατινικά γράμματα — ίσως δεν βρεθούν';
}
