import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/permission_service.dart';
import '../../../core/utils/file_picker_session.dart';
import '../../../core/utils/picker_location_memory.dart';
import '../../../core/utils/recycle_bin.dart';
import '../../../core/widgets/compact_tooltip.dart';
import '../models/lansweeper_inventory_asset.dart';
import '../providers/lansweeper_inventory_provider.dart';
import '../services/lansweeper_inventory_importer.dart';
import 'lansweeper_inventory_diff_dialog.dart';

final DateFormat _day = DateFormat('dd/MM/yyyy');
final DateFormat _dayTime = DateFormat('dd/MM/yyyy HH:mm');

/// Ο φάκελος που θυμάται ο επιλογέας αρχείου της αναφοράς.
const PickerLocationMemory _pickerMemory = PickerLocationMemory(
  'lansweeper_inventory_csv',
);

/// «Ρυθμίσεις αναφοράς» της οθόνης «Εξοπλισμός LANSweeper»: η διεύθυνση της
/// αναφοράς, η εισαγωγή του CSV και όλες οι αναφορές που έχουν εισαχθεί.
///
/// Εισαγωγή και διεύθυνση μόνο για όποιον έχει το δικαίωμα· τη λίστα των
/// αναφορών και τις διαφορές τις βλέπουν όλοι.
Future<void> showLansweeperInventorySettingsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _SettingsDialog(),
  );
}

class _SettingsDialog extends ConsumerStatefulWidget {
  const _SettingsDialog();

  @override
  ConsumerState<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<_SettingsDialog> {
  // Ο controller ζει όσο ο διάλογος — όχι κλείσιμο μετά το showDialog, που
  // μπορεί να πέσει μέσα στο animation κλεισίματος.
  late final TextEditingController _urlController;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: ref.read(lansweeperInventoryProvider).reportUrl,
    );
  }

  LansweeperInventoryNotifier get _notifier =>
      ref.read(lansweeperInventoryProvider.notifier);

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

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

  Future<void> _openReport(String url) async {
    final uri = Uri.tryParse(url);
    final ok =
        uri != null &&
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) _snack('Η διεύθυνση της αναφοράς δεν άνοιξε: $url');
  }

  Future<void> _saveUrl() => _guarded(() async {
    await _notifier.saveReportUrl(_urlController.text);
    if (!mounted) return;
    // Κενό = η αρχική διεύθυνση· το πεδίο δείχνει αυτό που ισχύει τώρα.
    _urlController.text = ref.read(lansweeperInventoryProvider).reportUrl;
    _snack('Η διεύθυνση της αναφοράς αποθηκεύτηκε.');
  });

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

  Future<void> _showComparison(LansweeperInventoryReport report) =>
      _guarded(() async {
        final comparison = await _notifier.comparisonFor(report.id);
        if (!mounted) return;
        await showLansweeperInventoryDiffDialog(
          context,
          report: report,
          comparison: comparison,
        );
      });

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(lansweeperInventoryProvider);
    final canImport = PermissionService.instance.canImportLansweeperInventory();
    final theme = Theme.of(context);
    final importButton = FilledButton.icon(
      onPressed: canImport && !_busy ? _import : null,
      icon: const Icon(Icons.upload_file),
      label: const Text('Εισαγωγή αρχείου CSV'),
    );
    return AlertDialog(
      title: const Text('Ρυθμίσεις αναφοράς'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_busy) const LinearProgressIndicator(),
              const Text(
                'Άνοιξε την αναφορά εξοπλισμού στο Lansweeper, κάνε εξαγωγή '
                'σε CSV και φέρε το αρχείο εδώ.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _openReport(state.reportUrl),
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
                ],
              ),
              if (canImport) ...[
                const SizedBox(height: 20),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _urlController,
                        decoration: const InputDecoration(
                          labelText: 'Διεύθυνση αναφοράς',
                          helperText:
                              'Η σελίδα της αναφοράς στο Lansweeper. Κενό = '
                              'η αρχική διεύθυνση.',
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _saveUrl(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: TextButton(
                        onPressed: _busy ? null : _saveUrl,
                        child: const Text('Αποθήκευση'),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              Text(
                state.reports.isEmpty
                    ? 'Δεν έχει εισαχθεί ακόμη αναφορά.'
                    : 'Όλες οι αναφορές (${state.reports.length})',
                style: theme.textTheme.titleSmall,
              ),
              for (final (i, r) in state.reports.indexed)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${_day.format(r.exportedAt)} · ${r.assetCount} συσκευές',
                  ),
                  subtitle: Text(
                    'Εισαγωγή ${_dayTime.format(r.importedAt)}'
                    '${r.importedBy == null ? '' : ' από ${r.importedBy}'}'
                    ' · ${r.fileName}',
                  ),
                  trailing: TextButton(
                    onPressed: _busy ? null : () => _showComparison(r),
                    child: Text(
                      i == state.reports.length - 1
                          ? 'Λεπτομέρειες'
                          : 'Διαφορές',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Κλείσιμο'),
        ),
      ],
    );
  }
}
