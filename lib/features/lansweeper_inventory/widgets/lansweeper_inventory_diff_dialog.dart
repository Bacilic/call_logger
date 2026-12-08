import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/lansweeper_inventory_asset.dart';
import '../services/lansweeper_inventory_diff.dart';
import '../services/lansweeper_inventory_importer.dart';

final DateFormat _day = DateFormat('dd/MM/yyyy');

/// Η αναφορά διαφορών μιας αναφοράς από την προηγούμενη.
///
/// [comparison] `null` = πρώτη αναφορά, χωρίς προηγούμενη για σύγκριση.
Future<void> showLansweeperInventoryDiffDialog(
  BuildContext context, {
  required LansweeperInventoryReport report,
  required LansweeperReportComparison? comparison,
  int skippedRows = 0,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => LansweeperInventoryDiffDialog(
      report: report,
      comparison: comparison,
      skippedRows: skippedRows,
    ),
  );
}

class LansweeperInventoryDiffDialog extends StatelessWidget {
  const LansweeperInventoryDiffDialog({
    super.key,
    required this.report,
    required this.comparison,
    this.skippedRows = 0,
  });

  final LansweeperInventoryReport report;
  final LansweeperReportComparison? comparison;
  final int skippedRows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final comparison = this.comparison;
    final diff = comparison?.diff;
    return AlertDialog(
      title: Text('Αναφορά ${_day.format(report.exportedAt)}'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${report.assetCount} συσκευές στο Lansweeper.'),
              if (skippedRows > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Παραλείφθηκαν $skippedRows γραμμές του αρχείου χωρίς '
                    'αριθμό AssetID ή με αριθμό που επαναλαμβανόταν.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 12),
              if (comparison == null)
                const Text(
                  'Είναι η πρώτη αναφορά: δεν υπάρχει προηγούμενη για '
                  'σύγκριση. Από την επόμενη εισαγωγή θα βλέπεις εδώ τι '
                  'άλλαξε.',
                )
              else ...[
                Text(
                  'Σε σύγκριση με την αναφορά της '
                  '${_day.format(comparison.previous.exportedAt)} '
                  '(${comparison.previous.assetCount} συσκευές):',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                if (diff!.isEmpty)
                  const Text('Καμία διαφορά.')
                else ...[
                  _AssetSection(
                    title: 'Νέες συσκευές στο Lansweeper',
                    assets: diff.added,
                  ),
                  _AssetSection(
                    title: 'Συσκευές που δεν υπάρχουν πια',
                    assets: diff.removed,
                  ),
                  _ChangeSection(
                    title: 'Άλλαξε IP',
                    changes: diff.ipChanged,
                    value: (a) => a.ip,
                  ),
                  _ChangeSection(
                    title: 'Άλλαξε όνομα',
                    changes: diff.nameChanged,
                    value: (a) => a.name,
                  ),
                  _ChangeSection(
                    title: 'Άλλαξε κατάσταση',
                    changes: diff.statusChanged,
                    value: (a) => a.status,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Κλείσιμο'),
        ),
      ],
    );
  }
}

String _orDash(String value) => value.trim().isEmpty ? '—' : value.trim();

class _AssetSection extends StatelessWidget {
  const _AssetSection({required this.title, required this.assets});

  final String title;
  final List<LansweeperInventoryAsset> assets;

  @override
  Widget build(BuildContext context) {
    if (assets.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('$title (${assets.length})'),
      children: [
        for (final a in assets)
          ListTile(
            dense: true,
            title: Text(_orDash(a.name)),
            subtitle: Text(
              '${_orDash(a.type)} · IP ${_orDash(a.ip)} · '
              'AssetID ${a.assetId} · ${_orDash(a.status)}',
            ),
          ),
      ],
    );
  }
}

class _ChangeSection extends StatelessWidget {
  const _ChangeSection({
    required this.title,
    required this.changes,
    required this.value,
  });

  final String title;
  final List<LansweeperAssetChange> changes;
  final String Function(LansweeperInventoryAsset asset) value;

  @override
  Widget build(BuildContext context) {
    if (changes.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('$title (${changes.length})'),
      children: [
        for (final c in changes)
          ListTile(
            dense: true,
            title: Text(_orDash(c.after.name)),
            subtitle: Text(
              '${_orDash(value(c.before))} → ${_orDash(value(c.after))} · '
              'AssetID ${c.after.assetId}',
            ),
          ),
      ],
    );
  }
}
