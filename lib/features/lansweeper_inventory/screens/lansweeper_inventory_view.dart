import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/models/operator.dart';
import '../../../core/services/current_operator.dart';
import '../../../core/services/permission_service.dart';
import '../../../core/utils/file_picker_session.dart';
import '../../../core/utils/picker_location_memory.dart';
import '../../../core/utils/recycle_bin.dart';
import '../../../core/widgets/compact_tooltip.dart';
import '../models/lansweeper_inventory_asset.dart';
import '../models/lansweeper_inventory_finding.dart';
import '../providers/lansweeper_inventory_provider.dart';
import '../services/lansweeper_inventory_crosscheck.dart';
import '../services/lansweeper_inventory_importer.dart';
import '../services/lansweeper_inventory_texts.dart';
import '../widgets/lansweeper_inventory_diff_dialog.dart';

final DateFormat _day = DateFormat('dd/MM/yyyy');
final DateFormat _dayTime = DateFormat('dd/MM/yyyy HH:mm');

/// Ο φάκελος που θυμάται ο επιλογέας αρχείου της αναφοράς.
const PickerLocationMemory _pickerMemory = PickerLocationMemory(
  'lansweeper_inventory_csv',
);

/// Υπο-οθόνη «Διασταύρωση με Lansweeper» του hub «Διάφορα».
///
/// Εισαγωγή της τριμηνιαίας αναφοράς (μόνο ο διαχειριστής), αναφορά διαφορών
/// από την προηγούμενη, και σύγκριση εξοπλισμού και χάρτη με την πιο πρόσφατη
/// (όλοι). Τίποτα δεν γράφεται χωρίς να το πατήσει ο χρήστης.
class LansweeperInventoryView extends ConsumerStatefulWidget {
  const LansweeperInventoryView({super.key});

  @override
  ConsumerState<LansweeperInventoryView> createState() =>
      _LansweeperInventoryViewState();
}

class _LansweeperInventoryViewState
    extends ConsumerState<LansweeperInventoryView> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(lansweeperInventoryProvider.notifier).load(),
    );
  }

  LansweeperInventoryNotifier get _notifier =>
      ref.read(lansweeperInventoryProvider.notifier);

  Future<void> _guarded(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // ── Αναφορά ────────────────────────────────────────────────────────────

  Future<void> _openReport(String url) async {
    final uri = Uri.tryParse(url);
    final ok =
        uri != null &&
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) _snack('Η διεύθυνση της αναφοράς δεν άνοιξε: $url');
  }

  Future<void> _editReportUrl(String current) async {
    final controller = TextEditingController(text: current);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Διεύθυνση αναφοράς'),
        content: SizedBox(
          width: 560,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Η σελίδα της αναφοράς στο Lansweeper',
              helperText: 'Κενό = η αρχική διεύθυνση της αναφοράς.',
            ),
            onSubmitted: (value) => Navigator.of(context).pop(value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Ακύρωση'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Αποθήκευση'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null) return;
    await _notifier.saveReportUrl(result);
  }

  Future<void> _import() async {
    final initialDirectory = await _pickerMemory.initialDirectory();
    final session = await FilePickerSession.run(
      () => FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        dialogTitle: 'Επιλογή αρχείου αναφοράς Lansweeper (.csv)',
        initialDirectory: initialDirectory,
      ),
    );
    final path = session.value?.path?.trim() ?? '';
    if (session.refocusedExisting || path.isEmpty || !mounted) return;
    await _pickerMemory.remember(path);

    await _guarded(() async {
      final outcome = await _notifier.importFile(path);
      if (!mounted) return;
      switch (outcome) {
        case LansweeperImportInvalid(:final message):
          await _showMessage('Η αναφορά δεν εισήχθη', message);
        case LansweeperImportDuplicate(:final existing):
          await _showMessage(
            'Η αναφορά υπάρχει ήδη',
            'Το αρχείο αυτό έχει ήδη εισαχθεί '
                '(αναφορά ${_day.format(existing.exportedAt)}, εισαγωγή '
                '${_dayTime.format(existing.importedAt)}). Δεν γράφτηκε '
                'δεύτερη φορά.',
          );
          if (mounted) await _offerRecycle(path);
        case LansweeperImportDone():
          await showLansweeperInventoryDiffDialog(
            context,
            report: outcome.report,
            comparison: outcome.comparison,
            skippedRows: outcome.skippedRows,
          );
          if (mounted) await _offerRecycle(path);
      }
    });
  }

  Future<void> _offerRecycle(String path) async {
    final fileName = path.split(RegExp(r'[\\/]')).last;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Μεταφορά του αρχείου στον Κάδο;'),
        content: Text(
          'Η αναφορά είναι αποθηκευμένη στη βάση, οπότε το αρχείο «$fileName» '
          'δεν χρειάζεται πια. Αν το χρειαστείς, θα το βρεις στον Κάδο '
          'Ανακύκλωσης.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Όχι, κράτησέ το'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Μεταφορά στον Κάδο'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final moved = await moveFileToRecycleBin(path);
    _snack(
      moved
          ? 'Το αρχείο «$fileName» μεταφέρθηκε στον Κάδο Ανακύκλωσης.'
          : 'Το αρχείο «$fileName» δεν μεταφέρθηκε στον Κάδο· έμεινε στη '
                'θέση του.',
    );
  }

  Future<void> _showMessage(String title, String message) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(width: 520, child: Text(message)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Εντάξει'),
          ),
        ],
      ),
    );
  }

  Future<void> _showComparison(LansweeperInventoryReport report) async {
    await _guarded(() async {
      final comparison = await _notifier.comparisonFor(report.id);
      if (!mounted) return;
      await showLansweeperInventoryDiffDialog(
        context,
        report: report,
        comparison: comparison,
      );
    });
  }

  // ── Αλλαγές ────────────────────────────────────────────────────────────

  Future<void> _apply(List<LansweeperFieldChange> changes) async {
    if (changes.isEmpty) return;
    await _guarded(() async {
      final outcome = await _notifier.apply(changes);
      if (!mounted) return;
      final written = outcome.applied == 1
          ? 'Γράφτηκε 1 αλλαγή.'
          : 'Γράφτηκαν ${outcome.applied} αλλαγές.';
      final skipped = outcome.skipped == 0
          ? ''
          : ' ${outcome.skipped} δεν γράφτηκαν, γιατί το πεδίο άλλαξε στο '
                'μεταξύ — η λίστα ξαναδιαβάστηκε.';
      _snack('$written$skipped');
    });
  }

  Future<void> _keepMine(LansweeperFinding finding) async {
    await _guarded(() async {
      await _notifier.keepMine(finding);
      _snack(
        'Κρατήθηκε η δική σου τιμή. Η διαφορά φαίνεται στο «Κράτησες τη '
        'δική σου τιμή» και ξαναζητά απόφαση αν αλλάξει κάποια από τις δύο '
        'τιμές.',
      );
    });
  }

  Future<void> _fillAll(List<LansweeperFinding> fill) async {
    final changes = [
      for (final f in fill)
        if (f.proposal != null) f.proposal!,
    ];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Συμπλήρωση όλων'),
        content: Text(
          'Θα συμπληρωθούν ${changes.length} κενά πεδία με τις τιμές του '
          'Lansweeper, όπως φαίνονται στη λίστα. Οι αλλαγές του εξοπλισμού '
          'γράφονται στο Ιστορικό.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Ακύρωση'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Συμπλήρωση ${changes.length}'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _apply(changes);
  }

  // ── Εμφάνιση ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(lansweeperInventoryProvider);
    return ValueListenableBuilder<Operator?>(
      valueListenable: CurrentOperator.listenable,
      builder: (context, _, _) {
        final canImport = PermissionService.instance
            .canImportLansweeperInventory();
        return Stack(
          children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                _ReportCard(
                  state: state,
                  canImport: canImport,
                  busy: _busy,
                  onOpenReport: () => _openReport(state.reportUrl),
                  onEditUrl: () => _editReportUrl(state.reportUrl),
                  onImport: _import,
                  onCompare: _showComparison,
                ),
                const SizedBox(height: 12),
                if (state.loadError != null)
                  Text(
                    state.loadError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  )
                else if (state.loaded && state.latest != null)
                  ..._findingSections(state),
              ],
            ),
            if (_busy || state.loading)
              const Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: LinearProgressIndicator(),
              ),
          ],
        );
      },
    );
  }

  List<Widget> _findingSections(LansweeperInventoryState state) {
    final decision = state.inGroup(LansweeperFindingGroup.decision);
    final fill = state.inGroup(LansweeperFindingGroup.fill);
    final unknown = state.inGroup(LansweeperFindingGroup.unknown);
    final kept = state.inGroup(LansweeperFindingGroup.kept);
    if (decision.isEmpty && fill.isEmpty && unknown.isEmpty && kept.isEmpty) {
      return const [
        Card(
          child: ListTile(
            leading: Icon(Icons.check_circle_outline),
            title: Text('Όλα συμφωνούν με την πιο πρόσφατη αναφορά.'),
          ),
        ),
      ];
    }
    return [
      _FindingSection(
        key: const ValueKey('lansweeper-decision'),
        title: 'Χρειάζονται απόφαση',
        findings: decision,
        initiallyExpanded: true,
        busy: _busy,
        onApply: (change) => _apply([change]),
        onKeep: _keepMine,
      ),
      _FindingSection(
        key: const ValueKey('lansweeper-fill'),
        title: 'Έτοιμα για συμπλήρωση',
        findings: fill,
        initiallyExpanded: true,
        busy: _busy,
        onApply: (change) => _apply([change]),
        headerAction: fill.isEmpty
            ? null
            : FilledButton.icon(
                onPressed: _busy ? null : () => _fillAll(fill),
                icon: const Icon(Icons.done_all),
                label: Text('Συμπλήρωση όλων (${fill.length})'),
              ),
      ),
      _FindingSection(
        key: const ValueKey('lansweeper-unknown'),
        title: 'Δεν υπάρχουν στο Lansweeper',
        findings: unknown,
        initiallyExpanded: false,
        busy: _busy,
        onApply: (change) => _apply([change]),
      ),
      _FindingSection(
        key: const ValueKey('lansweeper-kept'),
        title: 'Κράτησες τη δική σου τιμή',
        findings: kept,
        initiallyExpanded: false,
        busy: _busy,
        onApply: (change) => _apply([change]),
      ),
    ];
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({
    required this.state,
    required this.canImport,
    required this.busy,
    required this.onOpenReport,
    required this.onEditUrl,
    required this.onImport,
    required this.onCompare,
  });

  final LansweeperInventoryState state;
  final bool canImport;
  final bool busy;
  final VoidCallback onOpenReport;
  final VoidCallback onEditUrl;
  final VoidCallback onImport;
  final void Function(LansweeperInventoryReport report) onCompare;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final latest = state.latest;
    final importButton = FilledButton.icon(
      onPressed: canImport && !busy ? onImport : null,
      icon: const Icon(Icons.upload_file),
      label: const Text('Εισαγωγή αρχείου CSV'),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Διασταύρωση με Lansweeper',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            const Text(
              'Συγκρίνει τον εξοπλισμό και τις συσκευές του χάρτη με την πιο '
              'πρόσφατη αναφορά εξοπλισμού του Lansweeper. Άνοιξε την αναφορά, '
              'κάνε εξαγωγή σε CSV και φέρε το αρχείο εδώ.',
            ),
            const SizedBox(height: 12),
            Text(
              !state.loaded
                  ? 'Φόρτωση…'
                  : latest == null
                  ? 'Δεν έχει εισαχθεί ακόμη αναφορά.'
                  : 'Πιο πρόσφατη αναφορά: '
                        '${_day.format(latest.exportedAt)} · '
                        '${latest.assetCount} συσκευές'
                        '${latest.importedBy == null ? '' : ' · εισαγωγή: ${latest.importedBy}'}',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: onOpenReport,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Άνοιγμα αναφοράς στο Lansweeper'),
                ),
                if (canImport)
                  importButton
                else
                  CompactTooltip(
                    message: 'Την αναφορά την εισάγει μόνο ο διαχειριστής.',
                    child: importButton,
                  ),
                if (canImport)
                  TextButton.icon(
                    onPressed: busy ? null : onEditUrl,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Διεύθυνση αναφοράς'),
                  ),
              ],
            ),
            if (state.reports.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Όλες οι αναφορές (${state.reports.length})'),
                children: [
                  for (final (i, r) in state.reports.indexed)
                    ListTile(
                      dense: true,
                      title: Text(
                        '${_day.format(r.exportedAt)} · '
                        '${r.assetCount} συσκευές',
                      ),
                      subtitle: Text(
                        'Εισαγωγή ${_dayTime.format(r.importedAt)}'
                        '${r.importedBy == null ? '' : ' από ${r.importedBy}'}'
                        ' · ${r.fileName}',
                      ),
                      trailing: TextButton(
                        onPressed: busy ? null : () => onCompare(r),
                        child: Text(
                          i == state.reports.length - 1
                              ? 'Λεπτομέρειες'
                              : 'Διαφορές',
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _FindingSection extends StatelessWidget {
  const _FindingSection({
    super.key,
    required this.title,
    required this.findings,
    required this.initiallyExpanded,
    required this.busy,
    required this.onApply,
    this.onKeep,
    this.headerAction,
  });

  final String title;
  final List<LansweeperFinding> findings;
  final bool initiallyExpanded;
  final bool busy;
  final void Function(LansweeperFieldChange change) onApply;

  /// «Κράτα τη δική μου» — μόνο στις διαφορές που περιμένουν απόφαση.
  final void Function(LansweeperFinding finding)? onKeep;
  final Widget? headerAction;

  @override
  Widget build(BuildContext context) {
    if (findings.isEmpty) return const SizedBox.shrink();
    return Card(
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        title: Text('$title (${findings.length})'),
        trailing: headerAction,
        children: [
          for (final f in findings)
            _FindingRow(
              finding: f,
              busy: busy,
              onApply: onApply,
              onKeep: onKeep,
            ),
        ],
      ),
    );
  }
}

class _FindingRow extends StatelessWidget {
  const _FindingRow({
    required this.finding,
    required this.busy,
    required this.onApply,
    this.onKeep,
  });

  final LansweeperFinding finding;
  final bool busy;
  final void Function(LansweeperFieldChange change) onApply;
  final void Function(LansweeperFinding finding)? onKeep;

  @override
  Widget build(BuildContext context) {
    final subject = finding.subject;
    final isEquipment = subject.kind == LansweeperSubjectKind.equipment;
    return ListTile(
      leading: CompactTooltip(
        message: subject.kind.label,
        child: Icon(isEquipment ? Icons.computer_outlined : Icons.map_outlined),
      ),
      title: Text('${subject.kind.label} · ${subject.label}'),
      subtitle: Text(lansweeperFindingMessage(finding)),
      trailing: finding.kind == LansweeperFindingKind.ambiguousName
          ? Wrap(
              spacing: 4,
              children: [
                for (final c in finding.candidates)
                  CompactTooltip(
                    message: _candidateHint(c),
                    child: OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => onApply(
                              LansweeperFieldChange(
                                kind: subject.kind,
                                subjectId: subject.id,
                                field: LansweeperField.assetId,
                                expected: subject.assetId,
                                value: c.assetId,
                              ),
                            ),
                      child: Text('${c.assetId}'),
                    ),
                  ),
              ],
            )
          : _actions(),
    );
  }

  Widget? _actions() {
    final proposal = finding.proposal;
    final keep = onKeep != null && lansweeperKeepSignature(finding) != null
        ? onKeep
        : null;
    if (proposal == null && keep == null) return null;
    return Wrap(
      spacing: 4,
      children: [
        if (keep != null)
          TextButton(
            onPressed: busy ? null : () => keep(finding),
            child: const Text('Κράτα τη δική μου'),
          ),
        if (proposal != null)
          TextButton(
            onPressed: busy ? null : () => onApply(proposal),
            child: Text(lansweeperProposalLabel(proposal)),
          ),
      ],
    );
  }

  static String _candidateHint(LansweeperInventoryAsset asset) {
    final parts = [
      if (asset.ip.trim().isNotEmpty) 'IP ${asset.ip.trim()}',
      if (asset.status.trim().isNotEmpty) asset.status.trim(),
      if (asset.lastScan.trim().isNotEmpty)
        'σάρωση ${asset.lastScan.trim().split(' ').first}',
    ];
    return parts.isEmpty ? 'AssetID ${asset.assetId}' : parts.join(' · ');
  }
}
