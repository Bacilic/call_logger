import 'dart:async';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/app_config.dart';
import '../services/dictionary_service.dart';
import '../utils/lexicon_word_metrics.dart';
import 'sql_like.dart';

/// Εγγραφή προσωπικού λεξικού: κανονικοποιημένο κλειδί + μορφή εμφάνισης.
class UserLexiconEntry {
  const UserLexiconEntry({
    required this.normalizedKey,
    required this.displayWord,
  });

  final String normalizedKey;
  final String displayWord;
}

/// Πρόσβαση σε `user_dictionary` / `full_dictionary` και ενωμένα queries λεξικού.
class DictionaryRepository {
  DictionaryRepository(this.db);

  /// Άμεση πρόσβαση στη σύνδεση SQLite (π.χ. raw queries, χειροκίνητα transactions).
  final Database db;

  /// Heuristic γλώσσας λέξης για πίνακα λεξικού.
  static String detectDictionaryLanguage(String word) {
    final s = word.trim();
    if (s.isEmpty) return kLexiconLanguageMix;
    if (_reLexiconGreekOnly.hasMatch(s)) return 'el';
    if (_reLexiconLatinAsciiOnly.hasMatch(s)) return 'en';
    return kLexiconLanguageMix;
  }

  static final RegExp _reLexiconGreekOnly = RegExp(
    r'^['
    r'\u0391-\u03A9\u03B1-\u03C9'
    r'\u0386\u0388-\u038A\u038C\u038E-\u038F'
    r'\u0390\u03AA\u03AB\u03AC-\u03CE'
    r'\u03CA\u03CB'
    r'\u1F00-\u1FFC'
    r'\s'
    r']+$',
    unicode: true,
  );

  static final RegExp _reLexiconLatinAsciiOnly = RegExp(r'^[a-zA-Z\s]+$');

  static const String kLexiconSourceDraft = 'draft';
  static const String kLexiconPendingFilter = '__pending__';
  static const String kLexiconMixedScriptsFilter = '__mixed_scripts__';
  static const String kLexiconLanguageMix = 'mix';

  /// Δίγραμμα γλώσσας για όνομα αρχείου εξαγωγής (π.χ. GR, EN, GR_EN).
  static String languageDigramForExport(Set<String> languages) {
    final hasGreek =
        languages.contains('el') || languages.contains(kLexiconLanguageMix);
    final hasEnglish =
        languages.contains('en') || languages.contains(kLexiconLanguageMix);
    if (hasGreek && hasEnglish) return 'GR_EN';
    if (hasEnglish) return 'EN';
    return 'GR';
  }

  /// Δίγραμμα γλώσσας από τις εγγραφές `full_dictionary` και `user_dictionary`.
  Future<String> exportLanguageDigram() async {
    final langs = <String>{};
    for (final table in [
      AppConfig.fullDictionaryTable,
      AppConfig.userDictionaryTable,
    ]) {
      final rows = await db.rawQuery('SELECT DISTINCT language FROM $table');
      for (final r in rows) {
        final lang = (r['language'] as String?)?.trim() ?? '';
        if (lang.isNotEmpty) langs.add(lang);
      }
    }
    return languageDigramForExport(langs);
  }

  static String lexiconSourceUiLabel(String? src) {
    switch (src ?? '') {
      case kLexiconSourceDraft:
        return 'Πρόχειρο';
      case 'user':
        return 'Χρήστης';
      case 'imported':
      case 'system':
        return 'Εισαγωγή';
      default:
        final s = src ?? '';
        return s.isEmpty ? '—' : s;
    }
  }

  Future<void> insertUserWord(String word) async {
    final key = DictionaryService.canonicalLexiconKey(word);
    if (key.length < 2) return;
    final display = word.trim().isEmpty ? key : word.trim();
    final metricsWord = DictionaryService.hasGreekTonos(display)
        ? display
        : key;
    final m = LexiconWordMetrics.compute(metricsWord);
    final existing = await db.query(
      AppConfig.userDictionaryTable,
      columns: ['word', 'display_word'],
      where: 'word = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (existing.isEmpty) {
      await db.insert(AppConfig.userDictionaryTable, {
        'word': key,
        'display_word': display,
        'language': detectDictionaryLanguage(display),
        'letters_count': m.lettersCount,
        'diacritic_mark_count': m.diacriticMarkCount,
      });
      return;
    }
    final curDisplay =
        (existing.first['display_word'] as String?)?.trim() ?? key;
    final nextDisplay =
        DictionaryService.preferLexiconDisplay(display, curDisplay)
        ? display
        : curDisplay;
    final nextMetrics = DictionaryService.hasGreekTonos(nextDisplay)
        ? nextDisplay
        : key;
    final nm = LexiconWordMetrics.compute(nextMetrics);
    await db.update(
      AppConfig.userDictionaryTable,
      {
        'display_word': nextDisplay,
        'language': detectDictionaryLanguage(nextDisplay),
        'letters_count': nm.lettersCount,
        'diacritic_mark_count': nm.diacriticMarkCount,
      },
      where: 'word = ?',
      whereArgs: [key],
    );
  }

  Future<void> addUserWord(String word) => insertUserWord(word);

  Future<List<UserLexiconEntry>> getUserLexiconEntries() async {
    final rows = await db.query(
      AppConfig.userDictionaryTable,
      columns: ['word', 'display_word'],
      orderBy: 'word COLLATE NOCASE',
    );
    return rows
        .map((r) {
          final key = (r['word'] as String?)?.trim() ?? '';
          if (key.isEmpty) return null;
          final display =
              (r['display_word'] as String?)?.trim().isNotEmpty == true
              ? (r['display_word'] as String).trim()
              : key;
          return UserLexiconEntry(normalizedKey: key, displayWord: display);
        })
        .whereType<UserLexiconEntry>()
        .toList();
  }

  Future<List<String>> getUserWords() async {
    final entries = await getUserLexiconEntries();
    return entries.map((e) => e.displayWord).toList();
  }

  Future<void> deleteUserDictionaryWord(String normalizedKey) async {
    await db.delete(
      AppConfig.userDictionaryTable,
      where: 'word = ?',
      whereArgs: [normalizedKey],
    );
  }

  Future<void> updateUserDictionaryWordKey(
    String oldKey,
    String newKey, {
    String? displayWord,
  }) async {
    if (oldKey == newKey && displayWord == null) return;
    final display = (displayWord ?? newKey).trim();
    final metricsWord = DictionaryService.hasGreekTonos(display)
        ? display
        : newKey;
    final m = LexiconWordMetrics.compute(metricsWord);
    await db.transaction((txn) async {
      if (oldKey != newKey) {
        await txn.delete(
          AppConfig.userDictionaryTable,
          where: 'word = ?',
          whereArgs: [newKey],
        );
      }
      await txn.update(
        AppConfig.userDictionaryTable,
        {
          if (oldKey != newKey) 'word': newKey,
          'display_word': display,
          'language': detectDictionaryLanguage(display),
          'letters_count': m.lettersCount,
          'diacritic_mark_count': m.diacriticMarkCount,
        },
        where: 'word = ?',
        whereArgs: [oldKey],
      );
    });
  }

  Future<void> clearUserDictionary() async {
    await db.delete(AppConfig.userDictionaryTable);
  }

  Future<int> countFullDictionaryTotal() async {
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM ${AppConfig.fullDictionaryTable}',
    );
    if (r.isEmpty) return 0;
    return (r.first['c'] as int?) ?? 0;
  }

  Future<int> countFullDictionaryExactWord(String word) async {
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM ${AppConfig.fullDictionaryTable} WHERE word = ?',
      [word],
    );
    if (r.isEmpty) return 0;
    return (r.first['c'] as int?) ?? 0;
  }

  Future<void> hardDeleteFullDictionaryById(int id) async {
    await db.delete(
      AppConfig.fullDictionaryTable,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> clearFullDictionary() async {
    await db.delete(AppConfig.fullDictionaryTable);
  }

  Future<void> batchInsertFullDictionaryRows(
    List<Map<String, dynamic>> rows, {
    int chunkSize = 800,
  }) async {
    if (rows.isEmpty) return;
    for (var i = 0; i < rows.length; i += chunkSize) {
      final end = (i + chunkSize > rows.length) ? rows.length : i + chunkSize;
      final slice = rows.sublist(i, end);
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (final row in slice) {
          final copy = Map<String, dynamic>.from(row);
          final w = (copy['word'] as String?)?.trim() ?? '';
          final m = LexiconWordMetrics.compute(w);
          copy['letters_count'] = m.lettersCount;
          copy['diacritic_mark_count'] = m.diacriticMarkCount;
          batch.insert(
            AppConfig.fullDictionaryTable,
            copy,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        await batch.commit(noResult: true);
      });
    }
  }

  /// Η εγγραφή του πλήρους λεξικού με αυτό το κανονικοποιημένο κλειδί
  /// (id/source/language) — π.χ. για να βρεθεί πού κατέληξε μια προαγωγή
  /// πρόχειρης λέξης. `null` όταν δεν υπάρχει.
  Future<Map<String, dynamic>?> findFullDictionaryEntryByNormalizedWord(
    String normalizedWord,
  ) async {
    final rows = await db.query(
      AppConfig.fullDictionaryTable,
      columns: ['id', 'source', 'language'],
      where: 'normalized_word = ?',
      whereArgs: [normalizedWord],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Νέα κατηγορία και, προαιρετικά, νέα γραφή. Η διόρθωση της γραφής είναι
  /// έλεγχος από άνθρωπο: η λέξη γίνεται «Χρήστης», όποια κι αν ήταν η πηγή.
  Future<void> upsertFullDictionaryCategory({
    required int id,
    required String category,
    String? newDisplayWord,
  }) async {
    final row = <String, dynamic>{'category': category};
    if (newDisplayWord != null && newDisplayWord.trim().isNotEmpty) {
      final w = newDisplayWord.trim();
      row['word'] = w;
      row['source'] = 'user';
      row['normalized_word'] = DictionaryService.canonicalLexiconKey(w);
      final m = LexiconWordMetrics.compute(w);
      row['letters_count'] = m.lettersCount;
      row['diacritic_mark_count'] = m.diacriticMarkCount;
      await _ensureWordFree(w, exceptId: id);
    }
    await db.update(
      AppConfig.fullDictionaryTable,
      row,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Η λέξη ελέγχθηκε και είναι σωστή: γίνεται «Χρήστης» και φεύγει από την
  /// ουρά της Εισαγωγής.
  Future<void> markFullDictionaryEntryAsUser(int id) async {
    await db.update(
      AppConfig.fullDictionaryTable,
      {'source': 'user'},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Μια λέξη του Πλήρους Λεξικού δεν αντικαθιστά σιωπηλά άλλη: η στήλη
  /// `word` είναι μοναδική, και η αντικατάσταση θα έσβηνε κατηγορία και
  /// προέλευση της υπάρχουσας.
  Future<void> _ensureWordFree(String word, {int? exceptId}) async {
    final dupRows = await db.rawQuery(
      'SELECT id FROM ${AppConfig.fullDictionaryTable} '
      'WHERE word = ? AND id != ? LIMIT 1',
      [word, exceptId ?? -1],
    );
    if (dupRows.isNotEmpty) {
      throw Exception(
        'Η λέξη "$word" υπάρχει ήδη στο λεξικό. Χρησιμοποίησε διαφορετική μορφή ή διέγραψε πρώτα την υπάρχουσα εγγραφή.',
      );
    }
  }

  /// Προάγει πρόχειρη λέξη στο Πλήρες Λεξικό, με κλειδί από τη **νέα**
  /// ορθογραφία — όπως η μετονομασία λέξης που είναι ήδη εκεί.
  Future<void> upsertFullFromUserDraft({
    required String displayWord,
    required String category,
    required String language,
    String source = 'user',
  }) async {
    final w = displayWord.trim();
    await _ensureWordFree(w);
    final m = LexiconWordMetrics.compute(w);
    await db.insert(AppConfig.fullDictionaryTable, {
      'word': w,
      'normalized_word': DictionaryService.canonicalLexiconKey(w),
      'source': source,
      'language': language,
      'category': category,
      'letters_count': m.lettersCount,
      'diacritic_mark_count': m.diacriticMarkCount,
    });
  }

  Future<List<String>> getDictionaryExportDisplayLinesOrdered() async {
    final fullRows = await db.query(
      AppConfig.fullDictionaryTable,
      columns: ['word', 'normalized_word'],
      orderBy: 'normalized_word COLLATE NOCASE, word COLLATE NOCASE',
    );
    final userRows = await db.query(
      AppConfig.userDictionaryTable,
      columns: ['word', 'display_word'],
      orderBy: 'word COLLATE NOCASE',
    );
    final surfaces = <String>{};
    final sortKeys = <String, String>{};
    for (final r in fullRows) {
      final nw = (r['normalized_word'] as String?)?.trim() ?? '';
      final w = (r['word'] as String?)?.trim() ?? '';
      if (nw.isEmpty || w.isEmpty) continue;
      if (surfaces.add(w)) {
        sortKeys[w] = nw;
      }
    }
    for (final r in userRows) {
      final key = (r['word'] as String?)?.trim() ?? '';
      if (key.length < 2) continue;
      final display = (r['display_word'] as String?)?.trim().isNotEmpty == true
          ? (r['display_word'] as String).trim()
          : key;
      if (surfaces.add(display)) {
        sortKeys[display] = key;
      }
    }
    final out = surfaces.toList()
      ..sort((a, b) {
        final ka = sortKeys[a] ?? DictionaryService.canonicalLexiconKey(a);
        final kb = sortKeys[b] ?? DictionaryService.canonicalLexiconKey(b);
        final c = ka.compareTo(kb);
        if (c != 0) return c;
        return a.compareTo(b);
      });
    return out;
  }

  Future<void> mergeAllUserDictionaryIntoFullWithinTransaction(
    Transaction txn,
  ) async {
    final userRows = await txn.query(
      AppConfig.userDictionaryTable,
      columns: ['word', 'display_word'],
    );
    for (final r in userRows) {
      final key = (r['word'] as String?)?.trim() ?? '';
      if (key.length < 2) continue;
      final display = (r['display_word'] as String?)?.trim().isNotEmpty == true
          ? (r['display_word'] as String).trim()
          : key;
      final norm = DictionaryService.canonicalLexiconKey(key);
      final lang = detectDictionaryLanguage(display);
      final m = LexiconWordMetrics.compute(display);
      await txn.insert(AppConfig.fullDictionaryTable, {
        'word': display,
        'normalized_word': norm,
        'source': 'user',
        'language': lang,
        'category': AppConfig.lexiconCategoryUnspecified,
        'letters_count': m.lettersCount,
        'diacritic_mark_count': m.diacriticMarkCount,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await txn.delete(AppConfig.userDictionaryTable);
  }

  /// Βολέ: ένα transaction merge user_dictionary → full_dictionary.
  Future<void> mergeUserToFullDictionary() async {
    await db.transaction((txn) async {
      await mergeAllUserDictionaryIntoFullWithinTransaction(txn);
    });
  }

  Future<int> countCombinedLexiconRows({
    String? language,
    String? source,
    String? category,
    String? search,
    bool pendingOnly = false,
    String? lettersCountOp,
    int? lettersCountValue,
    String? diacriticMarksFilter,
  }) async {
    final (sql, args) = _buildCombinedLexiconSql(
      language: language,
      source: source,
      category: category,
      search: search,
      pendingOnly: pendingOnly,
      lettersCountOp: lettersCountOp,
      lettersCountValue: lettersCountValue,
      diacriticMarksFilter: diacriticMarksFilter,
      limit: null,
      offset: null,
      countOnly: true,
    );
    final rows = await db.rawQuery(sql, args);
    if (rows.isEmpty) return 0;
    return (rows.first['c'] as int?) ?? 0;
  }

  Future<List<Map<String, dynamic>>> queryCombinedLexiconPage({
    String? language,
    String? source,
    String? category,
    String? search,
    bool pendingOnly = false,
    String? lettersCountOp,
    int? lettersCountValue,
    String? diacriticMarksFilter,
    required int limit,
    required int offset,
  }) async {
    final (sql, args) = _buildCombinedLexiconSql(
      language: language,
      source: source,
      category: category,
      search: search,
      pendingOnly: pendingOnly,
      lettersCountOp: lettersCountOp,
      lettersCountValue: lettersCountValue,
      diacriticMarksFilter: diacriticMarksFilter,
      limit: limit,
      offset: offset,
      countOnly: false,
    );
    return db.rawQuery(sql, args);
  }

  /// Τα γράμματα της πιο πολυγράμματης λέξης του λεξικού· 0 όταν είναι άδειο.
  Future<int> maxLexiconLettersCount() async {
    final rows = await db.rawQuery(
      'SELECT MAX('
      'COALESCE((SELECT MAX(letters_count) '
      'FROM ${AppConfig.fullDictionaryTable}), 0), '
      'COALESCE((SELECT MAX(letters_count) '
      'FROM ${AppConfig.userDictionaryTable}), 0)'
      ') AS m',
    );
    return (rows.first['m'] as int?) ?? 0;
  }

  (String, List<Object?>) _buildCombinedLexiconSql({
    String? language,
    String? source,
    String? category,
    String? search,
    required bool pendingOnly,
    String? lettersCountOp,
    int? lettersCountValue,
    String? diacriticMarksFilter,
    int? limit,
    int? offset,
    required bool countOnly,
  }) {
    final args = <Object?>[];
    // Και οι δύο πλευρές στη μορφή του [DictionaryService.lexiconSearchForm]:
    // το κείμενο του χρήστη εδώ, το αποθηκευμένο κλειδί (ήδη πεζά χωρίς
    // τόνους) μέσα στο ερώτημα, που του λείπει μόνο το ενιαίο σίγμα.
    final needle = DictionaryService.lexiconSearchForm(search ?? '');
    final fullWhere = StringBuffer('1=1');
    final draftWhere = StringBuffer('1=1');
    if (needle.isNotEmpty) {
      fullWhere.write(
        " AND REPLACE(f.normalized_word, 'ς', 'σ') ${SqlLike.op}",
      );
      args.add(SqlLike.contains(needle));
      draftWhere.write(" AND REPLACE(u.word, 'ς', 'σ') ${SqlLike.op}");
      args.add(SqlLike.contains(needle));
    }

    var innerSelect =
        '''
WITH full_part AS (
  SELECT
    f.id AS entry_id,
    f.word AS display_word,
    f.normalized_word AS norm_key,
    f.source AS src,
    f.language AS lang,
    f.category AS cat,
    f.created_at AS created_ts,
    CASE WHEN EXISTS (SELECT 1 FROM ${AppConfig.userDictionaryTable} u WHERE u.word = f.normalized_word)
      THEN 1 ELSE 0 END AS pending_user,
    f.letters_count AS letters_count,
    f.diacritic_mark_count AS diacritic_mark_count
  FROM ${AppConfig.fullDictionaryTable} f
  WHERE $fullWhere
),
draft_part AS (
  SELECT
    CAST(NULL AS INTEGER) AS entry_id,
    COALESCE(NULLIF(TRIM(u.display_word), ''), u.word) AS display_word,
    u.word AS norm_key,
    '$kLexiconSourceDraft' AS src,
    COALESCE(u.language, 'en') AS lang,
    '${AppConfig.lexiconCategoryUnspecified.replaceAll("'", "''")}' AS cat,
    CAST(NULL AS TEXT) AS created_ts,
    1 AS pending_user,
    COALESCE(u.letters_count, 0) AS letters_count,
    COALESCE(u.diacritic_mark_count, 0) AS diacritic_mark_count
  FROM ${AppConfig.userDictionaryTable} u
  WHERE NOT EXISTS (SELECT 1 FROM ${AppConfig.fullDictionaryTable} f WHERE f.normalized_word = u.word)
    AND $draftWhere
),
combined AS (
  SELECT * FROM full_part
  UNION ALL
  SELECT * FROM draft_part
)
SELECT * FROM combined WHERE 1=1
''';

    if (source == kLexiconSourceDraft) {
      innerSelect += ' AND src = ?';
      args.add(kLexiconSourceDraft);
    } else if (source != null &&
        source.isNotEmpty &&
        source != kLexiconPendingFilter) {
      innerSelect += ' AND src = ?';
      args.add(source);
    }
    if (pendingOnly || source == kLexiconPendingFilter) {
      innerSelect += ' AND pending_user = 1';
    }
    if (language == kLexiconMixedScriptsFilter) {
      innerSelect +=
          '''
 AND (
  (
   EXISTS (
    WITH RECURSIVE idx(i) AS (
      SELECT 1
      UNION ALL
      SELECT i + 1 FROM idx WHERE i < length(display_word)
    )
    SELECT 1 FROM idx
    WHERE (unicode(substr(display_word, i, 1)) BETWEEN 880 AND 1023)
       OR (unicode(substr(display_word, i, 1)) BETWEEN 7936 AND 8191)
    LIMIT 1
  )
  AND EXISTS (
    WITH RECURSIVE idx(i) AS (
      SELECT 1
      UNION ALL
      SELECT i + 1 FROM idx WHERE i < length(display_word)
    )
    SELECT 1 FROM idx
    WHERE (unicode(substr(display_word, i, 1)) BETWEEN 65 AND 90)
       OR (unicode(substr(display_word, i, 1)) BETWEEN 97 AND 122)
    LIMIT 1
  )
  )
  OR lang = '$kLexiconLanguageMix'
)''';
    } else if (language != null && language.isNotEmpty) {
      innerSelect += ' AND lang = ?';
      args.add(language);
    }
    if (category != null && category.isNotEmpty) {
      innerSelect += ' AND cat = ?';
      args.add(category);
    }

    final lcOp = lettersCountOp;
    final lcVal = lettersCountValue;
    if (lcOp != null &&
        (lcOp == '>=' || lcOp == '<=' || lcOp == '=') &&
        lcVal != null) {
      innerSelect += ' AND letters_count $lcOp ?';
      args.add(lcVal);
    }

    switch (diacriticMarksFilter) {
      case 'none':
        innerSelect += ' AND diacritic_mark_count = 0';
        break;
      case '1':
        innerSelect += ' AND diacritic_mark_count = 1';
        break;
      case '2':
        innerSelect += ' AND diacritic_mark_count = 2';
        break;
      case '3':
        innerSelect += ' AND diacritic_mark_count = 3';
        break;
      case 'gt3':
        innerSelect += ' AND diacritic_mark_count > 3';
        break;
      default:
        break;
    }

    if (countOnly) {
      return ('SELECT COUNT(*) AS c FROM ($innerSelect) AS cnt', args);
    }

    final limArgs = <Object?>[...args, limit, offset];
    final dataSql =
        '$innerSelect ORDER BY norm_key COLLATE NOCASE LIMIT ? OFFSET ?';
    return (dataSql, limArgs);
  }
}
