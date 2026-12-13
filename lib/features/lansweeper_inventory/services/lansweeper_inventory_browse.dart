import '../../../core/utils/search_text_normalizer.dart';
import '../models/lansweeper_inventory_asset.dart';
import '../models/lansweeper_inventory_finding.dart';

/// Τα φίλτρα κάτω από την αναζήτηση της οθόνης «Εξοπλισμός LANSweeper».
enum LansweeperBrowseFilter {
  all('Όλες'),
  decision('Χρειάζονται απόφαση'),
  fill('Έτοιμα για συμπλήρωση'),
  unlinked('Χωρίς αντιστοίχιση στον Κατάλογο'),
  unknown('Δεν υπάρχουν στο Lansweeper'),
  kept('Κράτησες τη δική σου τιμή');

  const LansweeperBrowseFilter(this.label);

  final String label;
}

/// Μία γραμμή της οθόνης.
///
/// Συνήθως μία **συσκευή της αναφοράς** ([asset]), με ό,τι δικό μας της
/// αντιστοιχεί ([linked]) και τα ευρήματα που την αφορούν ([findings]).
/// Χωρίς [asset] η γραμμή είναι **δικό μας** αντικείμενο ([orphan]) που δεν
/// βρέθηκε στην αναφορά.
class LansweeperBrowseRow {
  LansweeperBrowseRow._({
    required this.asset,
    required this.orphan,
    required this.linked,
    required this.findings,
  }) {
    final text = SearchTextNormalizer.normalizeForSearch(
      _searchParts().join(' '),
    );
    _text = text;
    _plain = SearchTextNormalizer.withoutIgnoredSymbols(text);
  }

  final LansweeperInventoryAsset? asset;
  final LansweeperCheckSubject? orphan;

  /// Τα δικά μας αντικείμενα που δείχνουν ήδη (με αποθηκευμένο AssetID) σε
  /// αυτή τη συσκευή.
  final List<LansweeperCheckSubject> linked;
  final List<LansweeperFinding> findings;

  late final String _text;
  late final String _plain;

  /// Σταθερή ταυτότητα της γραμμής ανάμεσα σε δύο φορτώσεις (για την
  /// επιλογή).
  String get key => asset != null
      ? 'asset:${asset!.assetId}'
      : '${orphan!.kind.name}:${orphan!.id}';

  /// Το όνομα με το οποίο φαίνεται η γραμμή.
  String get title => asset != null
      ? (asset!.name.trim().isEmpty ? 'AssetID ${asset!.assetId}' : asset!.name)
      : orphan!.label;

  /// Ό,τι δικό μας αφορά τη γραμμή: όσα δείχνουν ήδη στη συσκευή, και όσα
  /// ταιριάζουν μαζί της αλλά περιμένουν συμπλήρωση ή απόφαση. Χωρίς τα
  /// δεύτερα, το «PC1064» θα έδειχνε «κανένα» ενώ η καρτέλα προτείνει
  /// «Γράψε 329» στον εξοπλισμό 1064.
  List<LansweeperCheckSubject> get related {
    final seen = <String>{};
    return [
      for (final s in [...linked, ?orphan, for (final f in findings) f.subject])
        if (seen.add('${s.kind.name}:${s.id}')) s,
    ];
  }

  /// Σε ποιες λίστες ευρημάτων ανήκει.
  Set<LansweeperFindingGroup> get groups => {for (final f in findings) f.group};

  /// Συσκευή του Lansweeper που δεν τη γνωρίζει ο Κατάλογος ούτε ο χάρτης.
  bool get isUnlinked => asset != null && linked.isEmpty && findings.isEmpty;

  bool inFilter(LansweeperBrowseFilter filter) => switch (filter) {
    // Ό,τι λείπει από το Lansweeper φαίνεται μόνο στο δικό του φίλτρο.
    LansweeperBrowseFilter.all =>
      asset != null || groups.any((g) => g != LansweeperFindingGroup.unknown),
    LansweeperBrowseFilter.decision => groups.contains(
      LansweeperFindingGroup.decision,
    ),
    LansweeperBrowseFilter.fill => groups.contains(LansweeperFindingGroup.fill),
    LansweeperBrowseFilter.unknown => groups.contains(
      LansweeperFindingGroup.unknown,
    ),
    LansweeperBrowseFilter.kept => groups.contains(LansweeperFindingGroup.kept),
    LansweeperBrowseFilter.unlinked => isUnlinked,
  };

  /// Ταιριάζει με την ήδη κανονικοποιημένη αναζήτηση;
  bool matchesQuery(String normalizedQuery) =>
      normalizedQuery.isEmpty ||
      SearchTextNormalizer.containsAllWords(
        _text,
        normalizedQuery,
        plainText: _plain,
      );

  Iterable<String> _searchParts() sync* {
    final a = asset;
    if (a != null) {
      yield '${a.assetId}';
      yield* [
        a.name,
        a.type,
        a.ip,
        a.mac,
        // Η MAC βρίσκεται και χωρίς διαχωριστικά: «3c5282» όπως «3C:52:82».
        a.mac.replaceAll(RegExp('[:.-]'), ''),
        a.manufacturer,
        a.model,
        a.serial,
        a.os,
        a.domain,
        a.ipLocation,
        a.status,
        a.description,
      ];
    }
    if (orphan != null) yield orphan!.label;
    for (final s in linked) {
      yield s.label;
    }
    for (final f in findings) {
      yield f.subject.label;
    }
  }
}

/// Οι γραμμές της οθόνης από την αναφορά και τη σύγκριση.
///
/// Ένα εύρημα κάθεται στη συσκευή που αφορά (`reportAsset`)· το διπλό όνομα
/// σε **κάθε** υποψήφια, ώστε ο χρήστης να διαλέξει από τη σωστή γραμμή. Ό,τι
/// δεν έχει συσκευή γίνεται δική του γραμμή.
List<LansweeperBrowseRow> buildLansweeperBrowseRows({
  required List<LansweeperInventoryAsset> assets,
  required List<LansweeperCheckSubject> subjects,
  required List<LansweeperFinding> findings,
}) {
  final assetIds = {for (final a in assets) a.assetId};
  final linked = <int, List<LansweeperCheckSubject>>{};
  for (final s in subjects) {
    final id = s.assetId;
    if (id != null && assetIds.contains(id)) (linked[id] ??= []).add(s);
  }
  final onAsset = <int, List<LansweeperFinding>>{};
  final orphanFindings = <String, List<LansweeperFinding>>{};
  final orphanSubjects = <String, LansweeperCheckSubject>{};
  for (final f in findings) {
    final targets = f.reportAsset != null
        ? [f.reportAsset!.assetId]
        : [for (final c in f.candidates) c.assetId];
    final known = targets.where(assetIds.contains).toList();
    if (known.isEmpty) {
      final key = '${f.subject.kind.name}:${f.subject.id}';
      orphanSubjects[key] = f.subject;
      (orphanFindings[key] ??= []).add(f);
      continue;
    }
    for (final id in known) {
      (onAsset[id] ??= []).add(f);
    }
  }
  final rows = [
    for (final a in assets)
      LansweeperBrowseRow._(
        asset: a,
        orphan: null,
        linked: linked[a.assetId] ?? const [],
        findings: onAsset[a.assetId] ?? const [],
      ),
  ];
  // Τα ονόματα δεν είναι μοναδικά: ο αριθμός κρατά σταθερή τη σειρά.
  rows.sort((x, y) {
    final byName = x.title.toUpperCase().compareTo(y.title.toUpperCase());
    return byName != 0 ? byName : x.asset!.assetId - y.asset!.assetId;
  });
  final orphans = [
    for (final entry in orphanSubjects.entries)
      LansweeperBrowseRow._(
        asset: null,
        orphan: entry.value,
        linked: const [],
        findings: orphanFindings[entry.key]!,
      ),
  ]..sort((x, y) => x.title.toUpperCase().compareTo(y.title.toUpperCase()));
  return [...rows, ...orphans];
}

/// Οι τύποι συσκευών της αναφοράς, για το φίλτρο τύπου. Κενή λίστα = η
/// αναφορά δεν έχει τύπους, οπότε το φίλτρο δεν εμφανίζεται.
List<String> lansweeperAssetTypes(Iterable<LansweeperInventoryAsset> assets) {
  final byKey = <String, String>{};
  for (final a in assets) {
    final type = a.type.trim();
    if (type.isNotEmpty) byKey.putIfAbsent(type.toUpperCase(), () => type);
  }
  return byKey.values.toList()
    ..sort((a, b) => a.toUpperCase().compareTo(b.toUpperCase()));
}

/// Οι γραμμές που δείχνει η οθόνη για το [filter], τον τύπο [type] (`null` =
/// όλοι) και την αναζήτηση [query].
List<LansweeperBrowseRow> filterLansweeperBrowseRows(
  List<LansweeperBrowseRow> rows, {
  required LansweeperBrowseFilter filter,
  String? type,
  String query = '',
}) {
  final q = SearchTextNormalizer.normalizeForSearch(query);
  final t = type?.trim().toUpperCase();
  return [
    for (final r in rows)
      if (r.inFilter(filter) &&
          (t == null || r.asset?.type.trim().toUpperCase() == t) &&
          r.matchesQuery(q))
        r,
  ];
}
