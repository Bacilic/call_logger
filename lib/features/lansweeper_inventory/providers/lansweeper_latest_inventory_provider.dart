import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/lansweeper_inventory_repository.dart';
import '../services/lansweeper_inventory_hints.dart';

/// Η πιο πρόσφατη αναφορά του Lansweeper για τις υποδείξεις των φορμών.
/// `null` = δεν έχει εισαχθεί ακόμη αναφορά, οπότε οι φόρμες δεν λένε τίποτα.
///
/// Διαβάζεται **μία φορά** όσο είναι ανοιχτή μια φόρμα που τη χρειάζεται, και
/// μετά οι υποδείξεις βγαίνουν από τη μνήμη σε κάθε πλήκτρο. Η εισαγωγή νέας
/// αναφοράς την ακυρώνει, ώστε η επόμενη φόρμα να δει τη νέα.
final lansweeperLatestInventoryProvider =
    FutureProvider.autoDispose<LansweeperInventorySnapshot?>((ref) async {
      final repo = LansweeperInventoryRepository(
        await DatabaseHelper.instance.database,
      );
      final reports = await repo.listReports();
      if (reports.isEmpty) return null;
      return LansweeperInventorySnapshot(
        report: reports.first,
        assets: await repo.assetsOf(reports.first.id),
      );
    });
