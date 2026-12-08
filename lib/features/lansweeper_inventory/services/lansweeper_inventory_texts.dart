import '../models/lansweeper_inventory_finding.dart';

/// Η εξήγηση ενός ευρήματος σε μία-δύο προτάσεις, όπως τη διαβάζει ο χρήστης.
String lansweeperFindingMessage(LansweeperFinding finding) {
  final subject = finding.subject;
  final name = subject.lansweeperName?.trim() ?? '';
  final asset = finding.reportAsset;
  final scan = asset == null || asset.lastScan.trim().isEmpty
      ? ''
      : ' (σάρωση ${asset.lastScan.trim().split(' ').first})';
  switch (finding.kind) {
    case LansweeperFindingKind.assetIdNotInReport:
      final tail = asset != null
          ? ' Το «$name» έχει στο Lansweeper τον αριθμό ${asset.assetId}.'
          : name.isEmpty
          ? ''
          : ' Ούτε το «$name» βρέθηκε μία φορά στην αναφορά.';
      return 'Ο αριθμός ${subject.assetId} δεν υπάρχει στο Lansweeper.$tail';
    case LansweeperFindingKind.assetIdOtherName:
      final owner = asset?.name.trim() ?? '';
      final proposal = finding.proposal;
      final tail = proposal != null
          ? ' Το «$name» έχει τον αριθμό ${proposal.value}.'
          : finding.candidates.length > 1
          ? ' Το «$name» υπάρχει ${finding.candidates.length} φορές στην '
                'αναφορά.'
          : ' Το «$name» δεν βρέθηκε στην αναφορά.';
      return 'Ο αριθμός ${subject.assetId} ανήκει στο «$owner» του '
          'Lansweeper, όχι στο «$name».$tail';
    case LansweeperFindingKind.ambiguousName:
      return 'Το «$name» υπάρχει ${finding.candidates.length} φορές στο '
          'Lansweeper. Διάλεξε ποιο είναι.';
    case LansweeperFindingKind.ipDiffers:
      return 'IP εδώ: ${subject.ip?.trim()} · στο Lansweeper: '
          '${asset?.ip.trim()}$scan';
    case LansweeperFindingKind.modelDiffers:
      return 'Μοντέλο εδώ: ${subject.model?.trim()} · στο Lansweeper: '
          '${asset?.model.trim()}';
    case LansweeperFindingKind.assetIdToFill:
      return 'Κενός αριθμός · στο Lansweeper: ${asset?.assetId} '
          '(«${asset?.name.trim()}»)';
    case LansweeperFindingKind.ipToFill:
      return 'Κενή IP · στο Lansweeper: ${asset?.ip.trim()}$scan';
    case LansweeperFindingKind.modelToFill:
      return 'Κενό μοντέλο · στο Lansweeper: ${asset?.model.trim()}';
    case LansweeperFindingKind.unknownName:
      return 'Το «$name» δεν υπάρχει στην αναφορά. Ίσως είναι νεότερο από '
          'αυτήν.';
  }
}

/// Η ετικέτα του κουμπιού που γράφει την πρόταση — λέει τι θα γραφτεί.
String lansweeperProposalLabel(LansweeperFieldChange change) =>
    'Γράψε ${change.value}';
