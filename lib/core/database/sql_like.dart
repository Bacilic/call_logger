import '../utils/search_text_normalizer.dart';

/// Αναζήτηση με `LIKE` που ψάχνει **κατά λέξη** ό,τι έγραψε ο χρήστης.
///
/// Στο `LIKE` της SQLite το `%` σημαίνει «οτιδήποτε» και το `_` «ένας
/// οποιοσδήποτε χαρακτήρας». Χωρίς διαφυγή, το «50%» ψάχνει «50 και ό,τι
/// ακολουθεί» — δηλαδή κάθε κλήση με «50» μέσα της (τηλέφωνο 2250, εξοπλισμός
/// 5062…) — και το σκέτο «%» φέρνει τα πάντα, χωρίς καμία ένδειξη.
///
/// Κάθε `LIKE` με τιμή από τον χρήστη γράφεται ως [op] με όρισμα από τα
/// [contains] / [startsWith] / [endsWith] / [exact]: τα δύο πάνε πάντα μαζί,
/// γιατί η διαφυγή χωρίς το `ESCAPE` της SQL δεν ισχύει.
abstract final class SqlLike {
  /// Ο τελεστής, με τη δήλωση του χαρακτήρα διαφυγής.
  static const String op = r"LIKE ? ESCAPE '\'";

  /// Εξουδετερώνει τους μπαλαντέρ του `LIKE` μέσα στο [text].
  static String escape(String text) => text
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');

  /// «περιέχει» το [text].
  static String contains(String text) => '%${escape(text)}%';

  /// «ξεκινά με» το [text].
  static String startsWith(String text) => '${escape(text)}%';

  /// «τελειώνει σε» το [text].
  static String endsWith(String text) => '%${escape(text)}';

  /// Ακριβώς το [text] — για συνδυασμούς όπως «λέξη ανάμεσα σε κενά».
  static String exact(String text) => escape(text);
}

/// «Περιέχει» πάνω σε **ωμό** κείμενο της βάσης, με την κοινή κανονικοποίηση
/// της εφαρμογής: πεζά, κεφαλαία και τόνοι δεν μετρούν, σε κανένα αλφάβητο.
///
/// Το `LIKE` της SQLite εξομοιώνει πεζά με κεφαλαία μόνο στα λατινικά: το
/// «pc2500» βρίσκει το «PC2500», το «εκτ-12» όμως όχι το «ΕΚΤ-12». Όπου η
/// στήλη δεν έχει κανονικοποιημένο αντίγραφο, κάθε γράμμα του χρήστη γίνεται
/// εδώ η ομάδα όλων των μορφών του — «ε» → `[ΕΈεέ]` — και το ερώτημα τρέχει με
/// `GLOB`, που τις καταλαβαίνει. Οι ομάδες βγαίνουν από τον
/// [SearchTextNormalizer], ώστε να μην υπάρχει δεύτερος ορισμός του «ίδιου
/// γράμματος».
abstract final class SqlTextContains {
  /// Ο τελεστής· το όρισμα από το [pattern].
  static const String op = 'GLOB ?';

  /// Το μοτίβο «περιέχει το [text]». Τα σύμβολα ψάχνονται κατά λέξη.
  static String pattern(String text) {
    final out = StringBuffer('*');
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      final forms = _formsOf[SearchTextNormalizer.normalizeForSearch(char)];
      if (forms != null) {
        out.write('[$forms]');
      } else if (char == '*' || char == '?' || char == '[') {
        out.write('[$char]');
      } else {
        out.write(char);
      }
    }
    out.write('*');
    return out.toString();
  }

  /// Κανονικοποιημένο γράμμα → όλες οι μορφές του (μόνο όπου είναι >1).
  static final Map<String, String> _formsOf = () {
    final groups = <String, Set<String>>{};
    void add(int from, int to) {
      for (var code = from; code <= to; code++) {
        final char = String.fromCharCode(code);
        final key = SearchTextNormalizer.normalizeForSearch(char);
        if (key.length != 1) continue;
        groups.putIfAbsent(key, () => {}).add(char);
      }
    }

    add(0x41, 0x5A); // A–Z
    add(0x61, 0x7A); // a–z
    add(0x0386, 0x03CE); // ελληνικά, με τα τονούμενα
    return {
      for (final e in groups.entries)
        if (e.value.length > 1) e.key: (e.value.toList()..sort()).join(),
    };
  }();
}

/// Αναζήτηση μιας λέξης σε στήλη ευρετηρίου, με τον ίδιο κανόνα που έχει και η
/// αναζήτηση στη μνήμη ([SearchTextNormalizer.containsWord]): παύλες, τελείες
/// και απόστροφοι δεν μετρούν σε καμία πλευρά.
///
/// Τα σύμβολα αφαιρούνται **την ώρα του ερωτήματος**: τα αποθηκευμένα ευρετήρια
/// μένουν ως έχουν, άρα ισχύει και για όσα γράφτηκαν πριν από τον κανόνα.
abstract final class SqlSearch {
  /// Το κριτήριο και το όρισμά του για τη [normalizedWord] στη στήλη [column].
  static ({String sql, String arg}) word(String column, String normalizedWord) {
    final plain = SearchTextNormalizer.withoutIgnoredSymbols(normalizedWord);
    return plain.isEmpty
        ? (sql: '$column ${SqlLike.op}', arg: SqlLike.contains(normalizedWord))
        : (
            sql: '${_withoutIgnoredSymbols(column)} ${SqlLike.op}',
            arg: SqlLike.contains(plain),
          );
  }

  /// Ένα κριτήριο για **κάθε** λέξη του [query]· κενό ερώτημα δεν προσθέτει
  /// τίποτα. Η κανονικοποίηση γίνεται εδώ, ώστε κανείς καλών να μην την ξεχάσει.
  static void appendAllWords(
    List<String> whereClauses,
    List<Object?> args, {
    required String column,
    required String? query,
  }) {
    final words = SearchTextNormalizer.normalizeForSearch(query ?? '')
        .split(' ')
        .where((word) => word.isNotEmpty);
    for (final w in words) {
      final criterion = word(column, w);
      whereClauses.add(criterion.sql);
      args.add(criterion.arg);
    }
  }

  static String _withoutIgnoredSymbols(String column) {
    var sql = column;
    for (final symbol in SearchTextNormalizer.searchIgnoredSymbols) {
      sql = "REPLACE($sql, '${symbol.replaceAll("'", "''")}', '')";
    }
    return sql;
  }
}
