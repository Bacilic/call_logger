import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/widgets/compact_tooltip.dart';
import '../../../core/widgets/mixed_script_warning_builder.dart';
import '../../directory/providers/equipment_directory_provider.dart';
import '../../directory/screens/widgets/equipment_form_dialog.dart';
import '../../directory/screens/widgets/lansweeper_asset_page_button.dart';
import '../models/lansweeper_inventory_finding.dart';
import '../providers/lansweeper_inventory_provider.dart';
import '../services/lansweeper_inventory_browse.dart';
import '../widgets/lansweeper_asset_details.dart';
import '../widgets/lansweeper_inventory_settings_dialog.dart';

final DateFormat _day = DateFormat('dd/MM/yyyy');

/// Υπο-οθόνη «Εξοπλισμός LANSweeper» του hub «Διάφορα».
///
/// Αναζήτηση σε **όλες** τις συσκευές της πιο πρόσφατης αναφοράς του
/// Lansweeper, με σύνδεσμο στη σελίδα της καθεμιάς, και οι διαφορές με τον
/// Κατάλογο και τον χάρτη ως φίλτρα. Τίποτα δεν γράφεται χωρίς να το πατήσει
/// ο χρήστης. Η αναζήτηση τρέχει στη μνήμη: οι γραμμές χτίζονται μία φορά ανά
/// φόρτωση από τον [lansweeperInventoryProvider].
class LansweeperInventoryView extends ConsumerStatefulWidget {
  const LansweeperInventoryView({super.key});

  @override
  ConsumerState<LansweeperInventoryView> createState() =>
      _LansweeperInventoryViewState();
}

class _LansweeperInventoryViewState
    extends ConsumerState<LansweeperInventoryView> {
  final TextEditingController _search = TextEditingController();
  LansweeperBrowseFilter _filter = LansweeperBrowseFilter.all;
  String? _type;
  String? _selectedKey;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(lansweeperInventoryProvider.notifier).load(),
    );
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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

  // ── Ενέργειες ──────────────────────────────────────────────────────────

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

  Future<void> _fillAll(List<LansweeperFieldChange> changes) async {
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

  Future<void> _openEquipment(LansweeperCheckSubject subject) async {
    final directory = ref.read(equipmentDirectoryProvider.notifier);
    if (ref.read(equipmentDirectoryProvider).allItems.isEmpty) {
      await directory.load();
    }
    if (!mounted) return;
    final row = ref
        .read(equipmentDirectoryProvider)
        .allItems
        .where((r) => r.$1.id == subject.id)
        .firstOrNull;
    if (row == null) {
      _snack('Ο εξοπλισμός «${subject.label}» δεν βρέθηκε στον Κατάλογο.');
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => EquipmentFormDialog(
        initialEquipment: row.$1,
        initialOwner: row.$2,
        notifier: directory,
      ),
    );
    // Μια αλλαγή στη φόρμα (π.χ. AssetID) αλλάζει και τα ευρήματα.
    if (mounted) await _notifier.load();
  }

  // ── Εμφάνιση ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(lansweeperInventoryProvider);
    final latest = state.latest;
    final type = state.types.contains(_type) ? _type : null;
    List<LansweeperBrowseRow> rowsFor(LansweeperBrowseFilter f) =>
        filterLansweeperBrowseRows(
          state.rows,
          filter: f,
          type: type,
          query: _search.text,
        );
    final visible = rowsFor(_filter);
    final selected = visible.where((r) => r.key == _selectedKey).firstOrNull;

    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(state),
            if (state.loadError != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  state.loadError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              )
            else if (state.loaded && latest == null)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Δεν έχει εισαχθεί ακόμη αναφορά. Η εισαγωγή γίνεται από τις '
                  '«Ρυθμίσεις αναφοράς».',
                ),
              )
            else if (latest != null) ...[
              _searchField(),
              _filters(state, type, rowsFor, visible),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _AssetTable(
                        rows: visible,
                        showType: state.types.isNotEmpty,
                        selectedKey: selected?.key,
                        onSelect: (r) => setState(() => _selectedKey = r.key),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    SizedBox(
                      width: 460,
                      child: selected == null
                          ? const Center(
                              child: Text(
                                'Διάλεξε μια συσκευή για τις λεπτομέρειες.',
                              ),
                            )
                          : LansweeperAssetDetails(
                              key: ValueKey(selected.key),
                              row: selected,
                              busy: _busy,
                              onApply: (change) => _apply([change]),
                              onKeep: _keepMine,
                              onOpenSubject: _openEquipment,
                            ),
                    ),
                  ],
                ),
              ),
            ],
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
  }

  Widget _header(LansweeperInventoryState state) {
    final theme = Theme.of(context);
    final report = state.latest;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              !state.loaded
                  ? 'Φόρτωση…'
                  : report == null
                  ? 'Εξοπλισμός LANSweeper'
                  : 'Αναφορά ${_day.format(report.exportedAt)} · '
                        '${report.assetCount} συσκευές'
                        '${report.importedBy == null ? '' : ' · εισαγωγή: ${report.importedBy}'}',
              style: theme.textTheme.titleSmall,
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => showLansweeperInventorySettingsDialog(context),
            icon: const Icon(Icons.settings_outlined),
            label: const Text('Ρυθμίσεις αναφοράς'),
          ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: MixedScriptWarningBuilder(
        controller: _search,
        builder: (context, mixedWarning) => TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            errorText: mixedWarning,
            errorMaxLines: 2,
            labelText: 'Αναζήτηση',
            hintText: 'Όνομα, IP, MAC, σειριακός, μοντέλο, κωδικός εξοπλισμού…',
            prefixIcon: const Icon(Icons.search),
            border: const OutlineInputBorder(),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Καθαρισμός',
                    onPressed: () => setState(_search.clear),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _filters(
    LansweeperInventoryState state,
    String? type,
    List<LansweeperBrowseRow> Function(LansweeperBrowseFilter) rowsFor,
    List<LansweeperBrowseRow> visible,
  ) {
    // «Συμπλήρωση όλων» γράφει ό,τι φαίνεται στη λίστα — όχι κρυμμένα από
    // την αναζήτηση ή τον τύπο.
    final fills = <LansweeperFieldChange>[];
    if (_filter == LansweeperBrowseFilter.fill) {
      final seen = <LansweeperFinding>{};
      for (final r in visible) {
        for (final f in r.findings) {
          if (f.group == LansweeperFindingGroup.fill &&
              f.proposal != null &&
              seen.add(f)) {
            fills.add(f.proposal!);
          }
        }
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final f in LansweeperBrowseFilter.values)
            ChoiceChip(
              label: Text('${f.label} (${rowsFor(f).length})'),
              selected: _filter == f,
              onSelected: (_) => setState(() => _filter = f),
            ),
          if (state.types.isNotEmpty)
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String?>(
                initialValue: type,
                isDense: true,
                // Χωρίς αυτό, τύπος με μακρύ όνομα ξεχειλίζει το πλάτος.
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Τύπος συσκευής',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Όλοι οι τύποι'),
                  ),
                  for (final t in state.types)
                    DropdownMenuItem<String?>(value: t, child: Text(t)),
                ],
                onChanged: (value) => setState(() => _type = value),
              ),
            ),
          if (fills.isNotEmpty)
            FilledButton.icon(
              onPressed: _busy ? null : () => _fillAll(fills),
              icon: const Icon(Icons.done_all),
              label: Text('Συμπλήρωση όλων (${fills.length})'),
            ),
        ],
      ),
    );
  }
}

/// Ο πίνακας των συσκευών.
class _AssetTable extends StatelessWidget {
  const _AssetTable({
    required this.rows,
    required this.showType,
    required this.selectedKey,
    required this.onSelect,
  });

  final List<LansweeperBrowseRow> rows;
  final bool showType;
  final String? selectedKey;
  final void Function(LansweeperBrowseRow row) onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final headerStyle = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: _cells(
            name: Text('Όνομα', style: headerStyle),
            type: Text('Τύπος', style: headerStyle),
            ip: Text('IP', style: headerStyle),
            model: Text('Μοντέλο', style: headerStyle),
            catalog: Text('Στον Κατάλογο', style: headerStyle),
            link: const SizedBox(width: 40),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('Καμία συσκευή δεν ταιριάζει.'))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final r = rows[i];
                    final a = r.asset;
                    final catalog = [for (final s in r.related) s.label]
                        .join(', ');
                    return Material(
                      color: r.key == selectedKey
                          ? theme.colorScheme.secondaryContainer
                          : Colors.transparent,
                      child: InkWell(
                        onTap: () => onSelect(r),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: SizedBox(
                            height: 40,
                            child: _cells(
                              name: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      r.title,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  for (final g in r.groups) _GroupMark(g),
                                ],
                              ),
                              type: _text(a?.type),
                              ip: _text(a?.ip),
                              model: _text(a?.model),
                              catalog: _text(catalog),
                              link: SizedBox(
                                width: 40,
                                child: a == null
                                    ? null
                                    : LansweeperAssetPageButton(
                                        assetId: a.assetId,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _cells({
    required Widget name,
    required Widget type,
    required Widget ip,
    required Widget model,
    required Widget catalog,
    required Widget link,
  }) {
    return Row(
      children: [
        Expanded(flex: 3, child: name),
        if (showType) Expanded(flex: 2, child: type),
        Expanded(flex: 2, child: ip),
        Expanded(flex: 3, child: model),
        Expanded(flex: 2, child: catalog),
        link,
      ],
    );
  }

  static Widget _text(String? value) {
    final t = value?.trim() ?? '';
    return Text(t.isEmpty ? '—' : t, overflow: TextOverflow.ellipsis);
  }
}

/// Σημάδι δίπλα στο όνομα: σε ποια λίστα ευρημάτων ανήκει η γραμμή.
class _GroupMark extends StatelessWidget {
  const _GroupMark(this.group);

  final LansweeperFindingGroup group;

  @override
  Widget build(BuildContext context) {
    final (icon, message) = switch (group) {
      LansweeperFindingGroup.decision => (
        Icons.help_outline,
        'Χρειάζεται απόφαση',
      ),
      LansweeperFindingGroup.fill => (Icons.edit_note, 'Έτοιμο για συμπλήρωση'),
      LansweeperFindingGroup.unknown => (
        Icons.search_off,
        'Δεν υπάρχει στο Lansweeper',
      ),
      LansweeperFindingGroup.kept => (
        Icons.push_pin_outlined,
        'Κράτησες τη δική σου τιμή',
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: CompactTooltip(message: message, child: Icon(icon, size: 16)),
    );
  }
}
