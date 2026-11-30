import 'package:call_logger/core/utils/search_text_normalizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SearchTextNormalizer.normalizeForSearch', () {
    test('maps final sigma ς and Σ-derived σ to the same key', () {
      final typed = SearchTextNormalizer.normalizeForSearch('Πληροφορικής');
      final fromUppercase = SearchTextNormalizer.normalizeForSearch(
        'ΠΛΗΡΟΦΟΡΙΚΗΣ',
      );

      expect(typed, equals(fromUppercase));
    });

    test('maps full department labels that differ only by final sigma', () {
      final typed = SearchTextNormalizer.normalizeForSearch(
        'Τμήμα Πληροφορικής',
      );
      final fromLamp = SearchTextNormalizer.normalizeForSearch(
        'ΤΜΗΜΑ ΠΛΗΡΟΦΟΡΙΚΗΣ',
      );

      expect(typed, equals(fromLamp));
    });
  });

  group('η αναζήτηση αγνοεί παύλες, τελείες και αποστρόφους', () {
    bool matches(String text, String query) =>
        SearchTextNormalizer.matchesNormalizedQuery(
          text,
          SearchTextNormalizer.normalizeForSearch(query),
        );

    const pairs = [
      ('ΕΚΤ-12', 'ΕΚΤ12'),
      ('ΕΚΤ12', 'ΕΚΤ-12'),
      ('Π.Χ.', 'πχ'),
      ("Τ'ΑΥΤΑ", 'ταυτα'),
      ('Διοικητικό Κ.Υ. Κιάτου', 'κυ κιατου'),
      ('MX-B427W', 'mxb427w'),
      ('RIS—PACS', 'rispacs'),
    ];

    for (final (text, query) in pairs) {
      test('«$query» βρίσκει το «$text»', () {
        expect(matches(text, query), isTrue);
        expect(SearchTextNormalizer.containsAllTokens(text, query), isTrue);
      });
    }

    test('ό,τι βρισκόταν όπως γράφτηκε, βρίσκεται ακόμη', () {
      expect(matches('Πιστοποιητικών-Βεβαιώσεων', 'ών-Βεβ'), isTrue);
      expect(matches('192.168.13.82', '13.82'), isTrue);
      expect(matches('Βασίλης Δρόσος', 'βα δρο'), isTrue);
      expect(
        SearchTextNormalizer.containsAllTokens('α - β', 'β - α'),
        isTrue,
        reason: 'σκέτο σύμβολο ανάμεσα σε λέξεις',
      );
    });

    test('σκέτο σύμβολο ψάχνεται όπως γράφτηκε, δεν φέρνει τα πάντα', () {
      expect(matches('ΕΚΤ-12', '-'), isTrue);
      expect(matches('ΕΚΤ12', '-'), isFalse);
      expect(SearchTextNormalizer.containsAllTokens('ΕΚΤ12', '-'), isFalse);
    });

    test('άλλη λέξη δεν ταιριάζει', () {
      expect(matches('ΕΚΤ-12', 'ΕΚΤ13'), isFalse);
    });

    test('η ταυτότητα δεν αγνοεί τα σύμβολα', () {
      expect(
        SearchTextNormalizer.normalizeForSearch('PC-1'),
        isNot(SearchTextNormalizer.normalizeForSearch('PC1')),
      );
    });
  });
}
