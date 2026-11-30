import '../../../core/database/dictionary_repository.dart';
import '../../../core/services/dictionary_service.dart';
import 'lexicon_letters_filter.dart';
import 'lexicon_list_filters_model.dart';

/// Ανήκει ακόμη αυτή η γραμμή στη λίστα που βλέπει ο χρήστης;
///
/// Ρωτιέται μετά από επεξεργασία μιας λέξης, για να αποφασιστεί αν η γραμμή
/// μένει στη θέση της ή φεύγει — χωρίς να ξαναφορτωθεί όλη η λίστα από τη
/// βάση. Γι' αυτό οφείλει να κρίνει με τα ίδια φίλτρα που χρησιμοποιεί το
/// ερώτημα της λίστας ([LexiconListQuery]).
///
/// [search] και [lettersText] είναι τα κείμενα των πεδίων της οθόνης, όπως
/// πληκτρολογήθηκαν· το [maxLetters] είναι το όριο του δεύτερου.
bool lexiconRowMatchesFilters(
  Map<String, dynamic> row, {
  required LexiconListFiltersModel filters,
  required String search,
  required String lettersText,
  required int? maxLetters,
}) {
  final needle = DictionaryService.lexiconSearchForm(search);
  final key = DictionaryService.lexiconSearchForm(
    row['norm_key'] as String? ?? '',
  );
  if (!key.contains(needle)) return false;

  final category = filters.categoryFilter;
  if (category != null && category.isNotEmpty) {
    if ((row['cat'] as String? ?? '') != category) return false;
  }

  final src = row['src'] as String? ?? '';
  final pending = (row['pending_user'] as int? ?? 0) == 1;
  final sourceFilter = filters.sourceFilter;
  if (sourceFilter == DictionaryRepository.kLexiconSourceDraft) {
    if (src != DictionaryRepository.kLexiconSourceDraft) return false;
  } else if (sourceFilter == DictionaryRepository.kLexiconPendingFilter) {
    if (!pending) return false;
  } else if (sourceFilter != null && sourceFilter.isNotEmpty) {
    if (src != sourceFilter) return false;
  }

  final langFilter = filters.langFilter;
  if (langFilter != null &&
      langFilter.isNotEmpty &&
      langFilter != DictionaryRepository.kLexiconMixedScriptsFilter) {
    if ((row['lang'] as String? ?? '') != langFilter) return false;
  }

  if (!_rowPassesLettersFilter(row, filters, lettersText, maxLetters) ||
      !_rowPassesDiacriticFilter(row, filters)) {
    return false;
  }
  return true;
}

bool _rowPassesLettersFilter(
  Map<String, dynamic> row,
  LexiconListFiltersModel filters,
  String lettersText,
  int? maxLetters,
) {
  final parsed = LexiconLettersFilter.parse(
    lettersText,
    maxLetters: maxLetters,
  ).value;
  if (parsed == null) return true;
  final lettersCount = row['letters_count'] as int? ?? 0;
  return switch (filters.lettersCompareOp) {
    '>=' => lettersCount >= parsed,
    '<=' => lettersCount <= parsed,
    '=' => lettersCount == parsed,
    _ => true,
  };
}

bool _rowPassesDiacriticFilter(
  Map<String, dynamic> row,
  LexiconListFiltersModel filters,
) {
  final filter = filters.diacriticMarksFilter;
  if (filter == null || filter.isEmpty) return true;
  final count = row['diacritic_mark_count'] as int? ?? 0;
  return switch (filter) {
    'none' => count == 0,
    '1' => count == 1,
    '2' => count == 2,
    '3' => count == 3,
    'gt3' => count > 3,
    _ => true,
  };
}
