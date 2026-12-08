import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/lansweeper_inventory_repository.dart';
import '../models/lansweeper_inventory_asset.dart';
import 'lansweeper_inventory_csv.dart';
import 'lansweeper_inventory_diff.dart';

/// Τι έγινε με μια εισαγωγή αρχείου.
sealed class LansweeperImportOutcome {
  const LansweeperImportOutcome();
}

/// Το αρχείο δεν είναι η αναφορά εξοπλισμού (ή δεν διαβάζεται).
class LansweeperImportInvalid extends LansweeperImportOutcome {
  const LansweeperImportInvalid(this.message);

  final String message;
}

/// Το ίδιο αρχείο έχει ήδη εισαχθεί.
class LansweeperImportDuplicate extends LansweeperImportOutcome {
  const LansweeperImportDuplicate(this.existing);

  final LansweeperInventoryReport existing;
}

/// Η αναφορά γράφτηκε στη βάση.
class LansweeperImportDone extends LansweeperImportOutcome {
  const LansweeperImportDone({
    required this.report,
    required this.comparison,
    required this.skippedRows,
  });

  final LansweeperInventoryReport report;

  /// `null` όταν είναι η πρώτη αναφορά και δεν υπάρχει προηγούμενη.
  final LansweeperReportComparison? comparison;

  /// Γραμμές του αρχείου χωρίς αριθμό ή με αριθμό που επαναλαμβανόταν.
  final int skippedRows;
}

/// Η σύγκριση μιας αναφοράς με την αμέσως προηγούμενη.
class LansweeperReportComparison {
  const LansweeperReportComparison({
    required this.previous,
    required this.diff,
  });

  final LansweeperInventoryReport previous;
  final LansweeperInventoryDiff diff;
}

/// Εισαγωγή αρχείων αναφοράς και σύγκριση αναφορών μεταξύ τους.
class LansweeperInventoryImporter {
  const LansweeperInventoryImporter(this.repository);

  final LansweeperInventoryRepository repository;

  /// Διαβάζει το CSV στο [path] και το γράφει στη βάση.
  ///
  /// Ημερομηνία της αναφοράς είναι η ώρα του αρχείου στον δίσκο — πότε
  /// κατέβηκε από το Lansweeper. Το ίδιο το αρχείο **δεν** αγγίζεται: τη
  /// διαγραφή του την προτείνει η οθόνη, μετά την επιτυχία.
  Future<LansweeperImportOutcome> importFile(
    String path, {
    required String? importedBy,
    DateTime Function() now = DateTime.now,
  }) async {
    final file = File(path);
    final List<int> bytes;
    final DateTime modified;
    try {
      bytes = await file.readAsBytes();
      modified = await file.lastModified();
    } on FileSystemException catch (e) {
      return LansweeperImportInvalid(
        'Το αρχείο δεν διαβάζεται (${e.osError?.message ?? e.message}).',
      );
    }
    final parsed = parseLansweeperInventoryCsv(
      utf8.decode(bytes, allowMalformed: true),
    );
    if (parsed.isFailure) return LansweeperImportInvalid(parsed.error!);

    final hash = sha256.convert(bytes).toString();
    final existing = await repository.reportWithHash(hash);
    if (existing != null) return LansweeperImportDuplicate(existing);

    final report = await repository.insertReport(
      LansweeperInventoryReportHeader(
        exportedAt: modified,
        importedAt: now(),
        importedBy: importedBy,
        fileName: p.basename(path),
        contentHash: hash,
      ),
      parsed.assets,
    );
    if (report == null) {
      // Άλλος σταθμός πρόλαβε το ίδιο αρχείο ανάμεσα στον έλεγχο και στην
      // εγγραφή.
      final winner = await repository.reportWithHash(hash);
      if (winner != null) return LansweeperImportDuplicate(winner);
      return const LansweeperImportInvalid('Η εισαγωγή δεν ολοκληρώθηκε.');
    }
    return LansweeperImportDone(
      report: report,
      comparison: await compareWithPrevious(report.id, current: parsed.assets),
      skippedRows: parsed.skippedRows,
    );
  }

  /// Η αναφορά [reportId] απέναντι στην αμέσως προηγούμενη (κατά ημερομηνία
  /// εξαγωγής). `null` όταν δεν υπάρχει προηγούμενη.
  Future<LansweeperReportComparison?> compareWithPrevious(
    int reportId, {
    List<LansweeperInventoryAsset>? current,
  }) async {
    final reports = await repository.listReports();
    final index = reports.indexWhere((r) => r.id == reportId);
    if (index < 0 || index + 1 >= reports.length) return null;
    final previous = reports[index + 1];
    return LansweeperReportComparison(
      previous: previous,
      diff: diffLansweeperInventories(
        previous: await repository.assetsOf(previous.id),
        current: current ?? await repository.assetsOf(reportId),
      ),
    );
  }
}
