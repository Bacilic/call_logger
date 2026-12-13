import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/lansweeper_inventory_repository.dart';
import '../../../core/services/crash_log_service.dart';
import '../../../core/services/current_operator.dart';
import '../../directory/building_map/plan/providers/floor_plan_providers.dart';
import '../../directory/providers/directory_cache_refresh.dart';
import '../models/lansweeper_inventory_asset.dart';
import '../models/lansweeper_inventory_finding.dart';
import '../services/lansweeper_inventory_browse.dart';
import '../services/lansweeper_inventory_crosscheck.dart';
import '../services/lansweeper_inventory_importer.dart';
import 'lansweeper_latest_inventory_provider.dart';

/// Ό,τι δείχνει η οθόνη «Εξοπλισμός LANSweeper».
class LansweeperInventoryState {
  const LansweeperInventoryState({
    this.loaded = false,
    this.loading = false,
    this.reports = const [],
    this.findings = const [],
    this.rows = const [],
    this.types = const [],
    this.reportUrl = LansweeperInventoryRepository.defaultReportUrl,
    this.loadError,
  });

  final bool loaded;
  final bool loading;

  /// Όλες οι αναφορές, η νεότερη πρώτη.
  final List<LansweeperInventoryReport> reports;

  /// Τα ευρήματα της σύγκρισης με την **πιο πρόσφατη** αναφορά.
  final List<LansweeperFinding> findings;

  /// Οι γραμμές της οθόνης: κάθε συσκευή της πιο πρόσφατης αναφοράς, και ό,τι
  /// δικό μας λείπει από αυτήν. Χτίζονται μία φορά ανά φόρτωση, ώστε η
  /// αναζήτηση να τρέχει στη μνήμη σε κάθε πλήκτρο.
  final List<LansweeperBrowseRow> rows;

  /// Οι τύποι συσκευών της αναφοράς· κενό = δεν υπάρχει φίλτρο τύπου.
  final List<String> types;
  final String reportUrl;
  final String? loadError;

  LansweeperInventoryReport? get latest =>
      reports.isEmpty ? null : reports.first;

  List<LansweeperFinding> inGroup(LansweeperFindingGroup group) => [
    for (final f in findings)
      if (f.group == group) f,
  ];

  LansweeperInventoryState copyWith({
    bool? loaded,
    bool? loading,
    List<LansweeperInventoryReport>? reports,
    List<LansweeperFinding>? findings,
    String? reportUrl,
    String? loadError,
    bool clearError = false,
  }) {
    return LansweeperInventoryState(
      loaded: loaded ?? this.loaded,
      loading: loading ?? this.loading,
      reports: reports ?? this.reports,
      findings: findings ?? this.findings,
      rows: rows,
      types: types,
      reportUrl: reportUrl ?? this.reportUrl,
      loadError: clearError ? null : (loadError ?? this.loadError),
    );
  }
}

/// Ο κάτοχος της διασταύρωσης: φόρτωση, εισαγωγή αναφοράς, εφαρμογή αλλαγών.
///
/// **Δεν** είναι `autoDispose`: μια εισαγωγή ή μια εφαρμογή που ξεκίνησε
/// πρέπει να τελειώσει ακόμη κι αν ο χρήστης φύγει από την οθόνη. Η οθόνη
/// ξαναφορτώνει κάθε φορά που ανοίγει, οπότε δεν δείχνει μπαγιάτικη εικόνα
/// άλλης βάσης.
class LansweeperInventoryNotifier extends Notifier<LansweeperInventoryState> {
  @override
  LansweeperInventoryState build() => const LansweeperInventoryState();

  Future<LansweeperInventoryRepository> _repository() async =>
      LansweeperInventoryRepository(await DatabaseHelper.instance.database);

  /// Ξαναδιαβάζει τις αναφορές και ξανατρέχει τη σύγκριση.
  Future<void> load() async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      final repo = await _repository();
      final reports = await repo.listReports();
      final url = await repo.reportUrl();
      var findings = const <LansweeperFinding>[];
      var rows = const <LansweeperBrowseRow>[];
      var types = const <String>[];
      if (reports.isNotEmpty) {
        final assets = await repo.assetsOf(reports.first.id);
        final subjects = lansweeperCheckSubjects(
          equipment: await repo.equipmentRows(),
          mapObjects: await repo.mapObjectRows(),
        );
        findings = crossCheckLansweeperInventory(
          subjects: subjects,
          index: LansweeperInventoryIndex(assets),
          kept: await repo.keptValues(),
        );
        rows = buildLansweeperBrowseRows(
          assets: assets,
          subjects: subjects,
          findings: findings,
        );
        types = lansweeperAssetTypes(assets);
      }
      if (!ref.mounted) return;
      state = LansweeperInventoryState(
        loaded: true,
        reports: reports,
        findings: findings,
        rows: rows,
        types: types,
        reportUrl: url,
      );
    } catch (error, stack) {
      CrashLogService.instanceOrNull?.logError(error, stack, fatal: false);
      if (!ref.mounted) return;
      state = state.copyWith(
        loaded: true,
        loading: false,
        loadError: 'Ο εξοπλισμός LANSweeper δεν φορτώθηκε: $error',
      );
    }
  }

  /// Εισάγει το CSV στο [path] και ξανατρέχει τη σύγκριση.
  Future<LansweeperImportOutcome> importFile(String path) async {
    final importer = LansweeperInventoryImporter(await _repository());
    final outcome = await importer.importFile(
      path,
      importedBy: CurrentOperator.auditName,
    );
    if (outcome is LansweeperImportDone && ref.mounted) {
      ref.invalidate(lansweeperLatestInventoryProvider);
      await load();
    }
    return outcome;
  }

  /// Η αναφορά [reportId] απέναντι στην αμέσως προηγούμενη.
  Future<LansweeperReportComparison?> comparisonFor(int reportId) async =>
      LansweeperInventoryImporter(await _repository())
          .compareWithPrevious(reportId);

  /// Οι συσκευές της αναφοράς [reportId].
  Future<List<LansweeperInventoryAsset>> assetsOf(int reportId) async =>
      (await _repository()).assetsOf(reportId);

  /// Γράφει τις [changes] και ανανεώνει Κατάλογο, χάρτη και διασταύρωση.
  Future<LansweeperApplyOutcome> apply(
    List<LansweeperFieldChange> changes,
  ) async {
    final outcome = await (await _repository()).applyChanges(changes);
    if (!ref.mounted) return outcome;
    if (outcome.applied > 0) {
      ref.read(floorPlanRevisionProvider.notifier).bump();
      try {
        await refreshDirectoryCaches(ref, equipment: true);
      } catch (error, stack) {
        // Η εγγραφή έγινε· η ανανέωση της λίστας θα γίνει στο επόμενο άνοιγμα.
        CrashLogService.instanceOrNull?.logError(error, stack, fatal: false);
      }
    }
    if (ref.mounted) await load();
    return outcome;
  }

  /// «Κράτα τη δική μου τιμή»: η διαφορά [finding] πάει στη λίστα όσων
  /// κράτησε ο χρήστης, ώσπου να αλλάξει μία από τις δύο τιμές.
  Future<void> keepMine(LansweeperFinding finding) async {
    final kept = lansweeperKeptValueFor(finding);
    if (kept == null) return;
    await (await _repository()).keepValue(
      kept,
      keptBy: CurrentOperator.auditName,
      keptAt: DateTime.now(),
    );
    if (ref.mounted) await load();
  }

  Future<void> saveReportUrl(String url) async {
    final repo = await _repository();
    await repo.saveReportUrl(url);
    final stored = await repo.reportUrl();
    if (!ref.mounted) return;
    state = state.copyWith(reportUrl: stored);
  }
}

final lansweeperInventoryProvider =
    NotifierProvider<LansweeperInventoryNotifier, LansweeperInventoryState>(
      LansweeperInventoryNotifier.new,
    );
