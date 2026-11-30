/// Utility για ομοιόμορφη κανονικοποίηση κειμένου αναζήτησης.
///
/// Χρησιμοποιείται από Κατάλογο και φόρμα Κλήσεων ώστε να ισχύει ενιαία
/// συμπεριφορά χωρίς διάκριση τόνου/διαλυτικών (π.χ. ι=ί=ϊ=ΐ).
class SearchTextNormalizer {
  SearchTextNormalizer._();

  /// Επιστρέφει string σε πεζά, χωρίς ελληνικά διακριτικά και με συμπτυγμένα κενά.
  static String normalizeForSearch(String value) {
    return value
        .toLowerCase()
        .replaceAll('ς', 'σ')
        .replaceAll('_', ' ')
        .replaceAll('ά', 'α')
        .replaceAll('έ', 'ε')
        .replaceAll('ή', 'η')
        .replaceAll('ί', 'ι')
        .replaceAll('ϊ', 'ι')
        .replaceAll('ΐ', 'ι')
        .replaceAll('ό', 'ο')
        .replaceAll('ύ', 'υ')
        .replaceAll('ϋ', 'υ')
        .replaceAll('ΰ', 'υ')
        .replaceAll('ώ', 'ω')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Κανονικοποίηση λεξικής μορφής: πεζά, χωρίς ελληνικά διακριτικά, trim.
  ///
  /// Δεν μετατρέπει `underscore` σε κενό (σε αντίθεση με [normalizeForSearch])·
  /// για λεξικό / IT όρους όπως `snake_case`.
  static String normalizeDictionaryForm(String value) {
    return value
        .toLowerCase()
        .replaceAll('ά', 'α')
        .replaceAll('έ', 'ε')
        .replaceAll('ή', 'η')
        .replaceAll('ί', 'ι')
        .replaceAll('ϊ', 'ι')
        .replaceAll('ΐ', 'ι')
        .replaceAll('ό', 'ο')
        .replaceAll('ύ', 'υ')
        .replaceAll('ϋ', 'υ')
        .replaceAll('ΰ', 'υ')
        .replaceAll('ώ', 'ω')
        .trim();
  }

  /// Τα σύμβολα που αγνοεί η **αναζήτηση**: παύλες, τελείες, απόστροφοι.
  ///
  /// Δεν ανήκουν στο [normalizeForSearch], που απαντά και «είναι το ίδιο;»:
  /// εκεί το «PC-1» και το «PC1» μένουν δύο διαφορετικά μηχανήματα.
  static const List<String> searchIgnoredSymbols = [
    '-', '–', '—', '.', "'", '’', '΄', //
  ];

  static final RegExp _ignoredSymbolsPattern = RegExp(
    '[${searchIgnoredSymbols.map(RegExp.escape).join()}]',
  );
  static final RegExp _spaces = RegExp(r' {2,}');

  /// Ένα ήδη κανονικοποιημένο κείμενο χωρίς τα [searchIgnoredSymbols].
  static String withoutIgnoredSymbols(String normalized) {
    if (!normalized.contains(_ignoredSymbolsPattern)) return normalized;
    return normalized
        .replaceAll(_ignoredSymbolsPattern, '')
        .replaceAll(_spaces, ' ')
        .trim();
  }

  /// Περιέχει το κείμενο τη λέξη, αγνοώντας τα σύμβολα; Και τα δύο ήδη
  /// κανονικοποιημένα.
  ///
  /// Λέξη που είναι μόνο σύμβολα ψάχνεται όπως γράφτηκε: χωρίς αυτά θα έμενε
  /// κενή και θα ταίριαζε με τα πάντα.
  ///
  /// Το [plainText] είναι το κείμενο ήδη χωρίς σύμβολα, για όποιον ψάχνει
  /// συνεχώς στα ίδια κείμενα και το κρατά έτοιμο.
  static bool containsWord(
    String normalizedText,
    String normalizedWord, {
    String? plainText,
  }) {
    if (normalizedText.contains(normalizedWord)) return true;
    final word = withoutIgnoredSymbols(normalizedWord);
    if (word.isEmpty) return false;
    return (plainText ?? withoutIgnoredSymbols(normalizedText)).contains(word);
  }

  /// Περιέχει το κείμενο **όλες** τις λέξεις; Και τα δύο ήδη κανονικοποιημένα·
  /// το [plainText] όπως στο [containsWord].
  static bool containsAllWords(
    String normalizedText,
    String normalizedQuery, {
    String? plainText,
  }) {
    return normalizedQuery
        .split(' ')
        .where((word) => word.isNotEmpty)
        .every(
          (word) => containsWord(normalizedText, word, plainText: plainText),
        );
  }

  /// Ελέγχει αν ένα κείμενο ταιριάζει με ήδη κανονικοποιημένο query.
  ///
  /// Κανόνες:
  /// - άμεσο περιέχει (contains)
  /// - ή token-prefix match (π.χ. "βα δρο" -> "βασιλης δροσος")
  /// - τα [searchIgnoredSymbols] δεν μετρούν σε καμία πλευρά
  static bool matchesNormalizedQuery(String text, String normalizedQuery) {
    if (normalizedQuery.isEmpty) return true;
    final normalizedText = normalizeForSearch(text);
    if (normalizedText.contains(normalizedQuery)) return true;

    final plainQuery = withoutIgnoredSymbols(normalizedQuery);
    if (plainQuery.isEmpty) return false;
    final plainText = withoutIgnoredSymbols(normalizedText);
    if (plainText.contains(plainQuery)) return true;

    final queryTokens = plainQuery
        .split(' ')
        .where((token) => token.isNotEmpty)
        .toList();
    if (queryTokens.isEmpty) return true;

    final textTokens = plainText
        .split(' ')
        .where((token) => token.isNotEmpty)
        .toList();

    return queryTokens.every(
      (queryToken) =>
          textTokens.any((textToken) => textToken.startsWith(queryToken)),
    );
  }

  /// Κανονικοποιεί [text] και [query] και επιστρέφει true μόνο αν κάθε token
  /// του query (διαχωρισμός με κενά μετά την κανονικοποίηση) εμφανίζεται ως
  /// υποσύνολο στο κανονικοποιημένο [text] ([String.contains]).
  ///
  /// Κενό ή μόνο-κενά query θεωρείται «χωρίς φίλτρο» → true.
  static bool containsAllTokens(String text, String query) {
    final normalizedText = normalizeForSearch(text);
    final normalizedQuery = normalizeForSearch(query);
    return containsAllWords(normalizedText, normalizedQuery);
  }
}
