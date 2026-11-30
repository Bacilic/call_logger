/// Τι ζητά το πεδίο «αριθμός γραμμάτων» της λίστας του Λεξικού.
///
/// **Μοναδικό σημείο κρίσης**: το ίδιο αποτέλεσμα φιλτράρει τη λίστα, κρίνει
/// αν μια γραμμή μένει σε αυτήν μετά από επεξεργασία, και αποφασίζει αν θα
/// φανεί μήνυμα.
class LexiconLettersFilter {
  const LexiconLettersFilter._({this.value, this.isOutOfRange = false});

  /// [text] όπως πληκτρολογήθηκε· [maxLetters] η πιο πολυγράμματη λέξη του
  /// λεξικού, `null` όσο δεν έχει διαβαστεί ακόμη.
  factory LexiconLettersFilter.parse(String text, {required int? maxLetters}) {
    final number = int.tryParse(text.trim());
    if (number == null) return const LexiconLettersFilter._();
    final max = maxLetters;
    if (number < 1 || (max != null && number > max)) {
      return const LexiconLettersFilter._(isOutOfRange: true);
    }
    return LexiconLettersFilter._(value: number);
  }

  /// Ο αριθμός που φιλτράρει· `null` όταν το φίλτρο δεν εφαρμόζεται.
  final int? value;

  /// Γράφτηκε αριθμός που καμία λέξη δεν μπορεί να έχει: το φίλτρο δεν
  /// εφαρμόζεται, και ο χρήστης πρέπει να το ξέρει.
  final bool isOutOfRange;

  /// Το μήνυμα δίπλα στο πεδίο· `null` όταν δεν υπάρχει κάτι να ειπωθεί.
  static String? messageFor(String text, {required int? maxLetters}) {
    if (maxLetters == null || maxLetters < 1) return null;
    final filter = LexiconLettersFilter.parse(text, maxLetters: maxLetters);
    if (!filter.isOutOfRange) return null;
    return 'Γράψτε από 1 έως $maxLetters (η μεγαλύτερη λέξη). '
        'Το φίλτρο δεν εφαρμόζεται.';
  }
}
