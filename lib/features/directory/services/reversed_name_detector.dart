import '../../../core/utils/search_text_normalizer.dart';
import '../../calls/models/user_model.dart';

/// Πόσο σίγουρο είναι ότι όνομα και επώνυμο γράφτηκαν ανάποδα.
enum ReversedNameLevel {
  /// Δύο ενδείξεις συμφωνούν — σχεδόν βέβαιο.
  likely,

  /// Μία ένδειξη μόνο — αξίζει μια ματιά.
  possible,
}

/// Η κρίση για ένα ονοματεπώνυμο.
class ReversedNameVerdict {
  const ReversedNameVerdict(this.level, this.message);

  final ReversedNameLevel level;

  /// Το μήνυμα όπως το διαβάζει ο χρήστης, με τις ενδείξεις που το στηρίζουν.
  final String message;
}

/// Εντοπίζει ονοματεπώνυμα γραμμένα ανάποδα — «Όνομα: Ψαρρά, Επώνυμο: Ελένη».
///
/// **Χωρίς λεξικό ελληνικών ονομάτων.** Τα ονόματα τα μαθαίνει από τον ίδιο
/// τον Κατάλογο, και συνδυάζει δύο είδη ενδείξεων:
///
/// 1. **Το «επώνυμο» μοιάζει με όνομα:** περισσότεροι το έχουν ως όνομα
///    παρά ως επώνυμο.
/// 2. **Το «όνομα» μοιάζει με επώνυμο:** είναι επώνυμο άλλων, ή έχει κατάληξη
///    επωνύμου, ή δεν το έχει ως όνομα κανείς άλλος.
///
/// Η πρώτη ένδειξη μαζί με κάποια από τη δεύτερη ομάδα κάνει το εύρημα
/// «σχεδόν βέβαιο». Μόνη της η πρώτη, ή μόνη της η κατάληξη, κάνει το εύρημα
/// «ύποπτο». Επώνυμο με κατάληξη επωνύμου δεν ελέγχεται καθόλου: είναι η
/// σωστή θέση του.
///
/// Οι καταλήξεις διαλέχτηκαν πάνω σε πραγματικά δεδομένα (Κατάλογος σπιτιού
/// και 503 κάτοχοι της Λάμπας, 08/12/2026). Έμειναν έξω όσες έχουν και
/// συνηθισμένα ονόματα: «-ίδης» (Αριστείδης), «-ακή» (Κυριακή), «-ακος»
/// (Κυριάκος), «-άδης» (Μιλτιάδης).
class ReversedNameDetector {
  ReversedNameDetector._(
    this._firstNameOwners,
    this._lastNameOwners,
    this._pairOwners,
  );

  /// Ο Κατάλογος από τον οποίο μαθαίνει ποια είναι ονόματα και ποια επώνυμα.
  /// Οι διαγραμμένοι μετρούν κι αυτοί: ένα όνομα δεν παύει να είναι όνομα.
  ///
  /// **Μάρτυρες είναι μόνο οι αξιόπιστες καρτέλες.** Μια καρτέλα που μοιάζει
  /// η ίδια ανάποδη (το επώνυμό της το έχουν οι περισσότεροι ως όνομα, όπως
  /// η «Ψαρρά Ελένη») δεν διδάσκει τίποτα: αλλιώς θα έκανε το «Ψαρρά» όνομα
  /// και θα κατηγορούσε άδικα τη σωστή «Μαρία Ψαρρά».
  factory ReversedNameDetector.fromUsers(Iterable<UserModel> users) {
    final entries = <(int, List<String>, String)>[];
    final rawFirst = <String, int>{};
    final rawLast = <String, int>{};
    final pairOwners = <String, Set<int>>{};
    var anonymous = -1;
    for (final user in users) {
      final id = user.id ?? anonymous--;
      final firstWords = [
        for (final word in _norm(user.firstName).split(' '))
          if (word.isNotEmpty) word,
      ];
      final last = _norm(user.lastName);
      entries.add((id, firstWords, last));
      for (final word in firstWords) {
        rawFirst[word] = (rawFirst[word] ?? 0) + 1;
      }
      if (last.isNotEmpty) rawLast[last] = (rawLast[last] ?? 0) + 1;
      pairOwners
          .putIfAbsent('${_norm(user.firstName)}|$last', () => <int>{})
          .add(id);
    }

    final firstNameOwners = <String, Set<int>>{};
    final lastNameOwners = <String, Set<int>>{};
    for (final (id, firstWords, last) in entries) {
      final looksReversed = (rawFirst[last] ?? 0) > (rawLast[last] ?? 0);
      if (looksReversed) continue;
      for (final word in firstWords) {
        firstNameOwners.putIfAbsent(word, () => <int>{}).add(id);
      }
      if (last.isNotEmpty) {
        lastNameOwners.putIfAbsent(last, () => <int>{}).add(id);
      }
    }
    return ReversedNameDetector._(firstNameOwners, lastNameOwners, pairOwners);
  }

  final Map<String, Set<int>> _firstNameOwners;
  final Map<String, Set<int>> _lastNameOwners;

  /// «όνομα|επώνυμο» → ποιοι το έχουν ακριβώς έτσι.
  final Map<String, Set<int>> _pairOwners;

  /// Καταλήξεις που σχεδόν μόνο επώνυμα έχουν, χωρίς τόνους, με «σ» για «ς».
  static const List<String> _surnameEndings = [
    'οπουλοσ', 'ακησ', 'ογλου', 'ατοσ', 'ου', //
  ];

  /// Η κρίση για το ονοματεπώνυμο — `null` όταν δεν υπάρχει ένδειξη.
  ///
  /// Ο [selfId] είναι ο ίδιος ο υπάλληλος: η καρτέλα του δεν μετρά ως
  /// απόδειξη για τον εαυτό της.
  ReversedNameVerdict? judge({
    required String firstName,
    required String lastName,
    int? selfId,
  }) {
    final first = _norm(firstName);
    final last = _norm(lastName);
    // Μόνο μονολεκτικά: «Μαρία Ελένη» ή διπλό επώνυμο δεν είναι αντιστροφή.
    if (first.isEmpty || last.isEmpty) return null;
    if (first.contains(' ') || last.contains(' ')) return null;
    if (first == last) return null;
    if (_hasSurnameEnding(last)) return null;

    int others(Map<String, Set<int>> owners, String key) {
      final ids = owners[key];
      if (ids == null) return 0;
      return ids.length - (selfId != null && ids.contains(selfId) ? 1 : 0);
    }

    // Υπάρχει ήδη καρτέλα με το ίδιο ονοματεπώνυμο ανάποδα: είναι το «πιθανό
    // ίδιο πρόσωπο», που έχει δικό του κανόνα και δική του κάρτα.
    if (others(_pairOwners, '$last|$first') > 0) return null;

    final lastAsFirstName = others(_firstNameOwners, last);
    final lastAsLastName = others(_lastNameOwners, last);
    final firstAsLastName = others(_lastNameOwners, first);
    final firstAsFirstName = others(_firstNameOwners, first);
    final firstHasEnding = _hasSurnameEnding(first);

    final lastLooksLikeName = lastAsFirstName > lastAsLastName;
    final firstLooksLikeSurname =
        firstAsLastName > firstAsFirstName ||
        firstHasEnding ||
        firstAsFirstName == 0;

    final shownFirst = firstName.trim();
    final shownLast = lastName.trim();
    final lastIsNameReason = lastAsFirstName == 1
        ? 'το «$shownLast» είναι όνομα άλλου υπαλλήλου'
        : 'το «$shownLast» είναι όνομα $lastAsFirstName υπαλλήλων';
    final firstIsSurnameReason = firstAsLastName > firstAsFirstName
        ? 'το «$shownFirst» είναι επώνυμο άλλων'
        : firstHasEnding
        ? 'το «$shownFirst» έχει κατάληξη επωνύμου'
        : 'το «$shownFirst» δεν είναι όνομα κανενός άλλου';

    if (lastLooksLikeName && firstLooksLikeSurname) {
      return ReversedNameVerdict(
        ReversedNameLevel.likely,
        'Όνομα και επώνυμο μάλλον γράφτηκαν ανάποδα: $lastIsNameReason '
        'και $firstIsSurnameReason',
      );
    }
    if (lastLooksLikeName) {
      return ReversedNameVerdict(
        ReversedNameLevel.possible,
        'Ίσως όνομα και επώνυμο γράφτηκαν ανάποδα: $lastIsNameReason',
      );
    }
    if (firstHasEnding) {
      return ReversedNameVerdict(
        ReversedNameLevel.possible,
        'Ίσως όνομα και επώνυμο γράφτηκαν ανάποδα: $firstIsSurnameReason',
      );
    }
    return null;
  }

  static bool _hasSurnameEnding(String word) =>
      word.length >= 5 && _surnameEndings.any(word.endsWith);

  /// Πεζά, χωρίς τόνους, χωρίς ψευδώνυμο σε παρένθεση.
  static String _norm(String? value) => SearchTextNormalizer.normalizeForSearch(
    (value ?? '').replaceAll(RegExp(r'\([^)]*\)'), ' '),
  );
}
