import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/compact_tooltip.dart';
import '../../directory/screens/widgets/lansweeper_asset_page_button.dart';
import '../models/lansweeper_inventory_asset.dart';
import '../models/lansweeper_inventory_finding.dart';
import '../services/lansweeper_inventory_browse.dart';
import '../services/lansweeper_inventory_crosscheck.dart';
import '../services/lansweeper_inventory_texts.dart';

/// Η καρτέλα λεπτομερειών μιας γραμμής της οθόνης «Εξοπλισμός LANSweeper»:
/// όλα τα πεδία της αναφοράς, οι σύνδεσμοι και οι αποφάσεις που εκκρεμούν.
class LansweeperAssetDetails extends StatelessWidget {
  const LansweeperAssetDetails({
    super.key,
    required this.row,
    required this.busy,
    required this.onApply,
    required this.onKeep,
    required this.onOpenSubject,
  });

  final LansweeperBrowseRow row;
  final bool busy;
  final void Function(LansweeperFieldChange change) onApply;
  final void Function(LansweeperFinding finding) onKeep;

  /// Ανοίγει τον εξοπλισμό στον Κατάλογο (ο χάρτης δεν ανοίγει από εδώ).
  final void Function(LansweeperCheckSubject subject) onOpenSubject;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final asset = row.asset;
    final subjects = row.related;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: SelectableText(
                row.title,
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (asset != null)
              LansweeperAssetPageButton(
                assetId: asset.assetId,
                withLabel: true,
              ),
          ],
        ),
        // Ό,τι περιμένει απόφαση μπαίνει πρώτο, πάνω από τα πεδία.
        for (final f in row.findings) ...[
          const SizedBox(height: 8),
          _FindingCard(
            finding: f,
            asset: asset,
            busy: busy,
            onApply: onApply,
            onKeep: onKeep,
          ),
        ],
        if (asset == null)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Υπάρχει στον Κατάλογο ή στον χάρτη, αλλά δεν βρέθηκε στην πιο '
              'πρόσφατη αναφορά του Lansweeper (ίσως είναι νεότερο από αυτήν).',
            ),
          )
        else ...[
          const SizedBox(height: 8),
          _Field('Τύπος', asset.type),
          _Field('IP', asset.ip, copy: true),
          _Field('MAC', asset.mac, copy: true),
          _Field('Κατασκευαστής', asset.manufacturer),
          _Field('Μοντέλο', asset.model),
          _Field('Σειριακός αριθμός', asset.serial, copy: true),
          _Field('Λειτουργικό σύστημα', asset.os),
          _Field('Τομέας', asset.domain),
          _Field('Τοποθεσία IP', asset.ipLocation),
          _Field('Κατάσταση', asset.status),
          _Field('Περιγραφή', asset.description),
          _Field('Πρώτη καταγραφή', asset.firstSeen),
          _Field('Τελευταία σάρωση', asset.lastScan),
          _Field('AssetID', '${asset.assetId}', copy: true),
        ],
        const Divider(height: 24),
        Text('Στον Κατάλογο', style: theme.textTheme.titleSmall),
        if (subjects.isEmpty)
          Text(
            'Κανένα δικό μας αντικείμενο δεν δείχνει σε αυτή τη συσκευή.',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        for (final s in subjects)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              s.kind == LansweeperSubjectKind.equipment
                  ? Icons.computer_outlined
                  : Icons.map_outlined,
            ),
            title: Text('${s.kind.label} · ${s.label}'),
            trailing: s.kind == LansweeperSubjectKind.equipment
                ? TextButton(
                    onPressed: busy ? null : () => onOpenSubject(s),
                    child: const Text('Άνοιγμα'),
                  )
                : null,
          ),
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.value, {this.copy = false});

  final String label;
  final String value;
  final bool copy;

  @override
  Widget build(BuildContext context) {
    final text = value.trim();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(child: SelectableText(text.isEmpty ? '—' : text)),
          if (copy && text.isNotEmpty)
            IconButton(
              visualDensity: VisualDensity.compact,
              iconSize: 16,
              tooltip: 'Αντιγραφή',
              icon: const Icon(Icons.copy_outlined),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: text));
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text('Αντιγράφηκε: $text')));
              },
            ),
        ],
      ),
    );
  }
}

/// Ένα εύρημα με τις ενέργειές του.
class _FindingCard extends StatelessWidget {
  const _FindingCard({
    required this.finding,
    required this.asset,
    required this.busy,
    required this.onApply,
    required this.onKeep,
  });

  final LansweeperFinding finding;
  final LansweeperInventoryAsset? asset;
  final bool busy;
  final void Function(LansweeperFieldChange change) onApply;
  final void Function(LansweeperFinding finding) onKeep;

  @override
  Widget build(BuildContext context) {
    final subject = finding.subject;
    // Διπλό όνομα: από τη γραμμή κάθε υποψήφιας, «αυτή είναι».
    final LansweeperFieldChange? proposal =
        finding.kind == LansweeperFindingKind.ambiguousName && asset != null
        ? LansweeperFieldChange(
            kind: subject.kind,
            subjectId: subject.id,
            field: LansweeperField.assetId,
            expected: subject.assetId,
            value: asset!.assetId,
          )
        : finding.proposal;
    final canKeep = !finding.kept && lansweeperKeepSignature(finding) != null;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${subject.kind.label} · ${subject.label}'),
            const SizedBox(height: 4),
            Text(lansweeperFindingMessage(finding)),
            if (proposal != null || canKeep)
              Wrap(
                spacing: 4,
                children: [
                  if (canKeep)
                    TextButton(
                      onPressed: busy ? null : () => onKeep(finding),
                      child: const Text('Κράτα τη δική μου'),
                    ),
                  if (proposal != null)
                    CompactTooltip(
                      message: '${proposal.field.label} στο «${subject.label}»',
                      child: TextButton(
                        onPressed: busy ? null : () => onApply(proposal),
                        child: Text(lansweeperProposalLabel(proposal)),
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
