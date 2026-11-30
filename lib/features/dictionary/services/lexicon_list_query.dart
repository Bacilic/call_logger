import '../../../core/database/dictionary_repository.dart';
import '../models/lexicon_letters_filter.dart';
import '../models/lexicon_list_filters_model.dart';

/// Τα κριτήρια της λίστας του λεξικού, φτιαγμένα **μία φορά** από τα φίλτρα
/// και τα πεδία της οθόνης.
///
/// Το πλήθος και οι σελίδες ρωτούν τη βάση με το ίδιο αντικείμενο, ώστε να μην
/// μπορούν να αποκλίνουν: ένα «Σύνολο» που μετρά με άλλα κριτήρια από τις
/// γραμμές που δείχνει θα έλεγε ψέματα.
class LexiconListQuery {
  const LexiconListQuery._({
    required this.language,
    required this.source,
    required this.category,
    required this.search,
    required this.pendingOnly,
    required this.lettersCountOp,
    required this.lettersCountValue,
    required this.diacriticMarksFilter,
  });

  /// [search] και [lettersText] είναι τα κείμενα των πεδίων της οθόνης· το
  /// [maxLetters] είναι το όριο του δεύτερου ([LexiconLettersFilter]).
  factory LexiconListQuery.from(
    LexiconListFiltersModel filters, {
    required String search,
    required String lettersText,
    required int? maxLetters,
  }) {
    final letters = LexiconLettersFilter.parse(
      lettersText,
      maxLetters: maxLetters,
    ).value;
    return LexiconListQuery._(
      language: filters.langFilter,
      source: filters.sourceFilter,
      category: filters.categoryFilter,
      search: search,
      pendingOnly:
          filters.sourceFilter == DictionaryRepository.kLexiconPendingFilter,
      lettersCountOp: letters == null ? null : filters.lettersCompareOp,
      lettersCountValue: letters,
      diacriticMarksFilter: filters.diacriticMarksFilter,
    );
  }

  final String? language;
  final String? source;
  final String? category;
  final String search;
  final bool pendingOnly;
  final String? lettersCountOp;
  final int? lettersCountValue;
  final String? diacriticMarksFilter;

  Future<int> count(DictionaryRepository repository) =>
      repository.countCombinedLexiconRows(
        language: language,
        source: source,
        category: category,
        search: search,
        pendingOnly: pendingOnly,
        lettersCountOp: lettersCountOp,
        lettersCountValue: lettersCountValue,
        diacriticMarksFilter: diacriticMarksFilter,
      );

  Future<List<Map<String, dynamic>>> page(
    DictionaryRepository repository, {
    required int limit,
    required int offset,
  }) => repository.queryCombinedLexiconPage(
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
  );
}
