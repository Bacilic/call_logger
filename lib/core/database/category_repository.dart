import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'audit_service.dart';
import 'directory_support.dart';
import '../utils/display_text_sort.dart';
import '../utils/search_text_normalizer.dart';
import 'audit_action_labels.dart';

/// Κανονικοποίηση ονόματος κατηγορίας για σύγκριση διπλοτύπων (τόνοι/κεφαλαία).
String normalizeCategoryNameForLookup(String value) =>
    SearchTextNormalizer.normalizeForSearch(value);

/// Callback από orchestrator: επαναδόμηση `search_index` στο ίδιο transaction.
typedef RebuildCallSearchIndexForCategoryInTxn = Future<void> Function(
  Transaction txn,
  int categoryId,
);

/// Persistence κατηγοριών προβλημάτων κλήσεων.
class CategoryRepository {
  CategoryRepository(this.db, {DirectorySupport? support})
    : _support = support ?? DirectorySupport(db);

  final Database db;
  final DirectorySupport _support;

  Future<List<String>> getCategoryNames() async {
    final rows = await db.query(
      'categories',
      columns: ['name'],
      where: 'COALESCE(is_deleted, 0) = ?',
      whereArgs: [0],
      orderBy: 'name',
    );
    return sortedForDisplay(
      rows.map((r) => r['name'] as String? ?? '').where((s) => s.isNotEmpty),
      (name) => [name],
    );
  }

  Future<List<Map<String, dynamic>>> getActiveCategoryRows({
    DatabaseExecutor? executor,
  }) async {
    final rows = await (executor ?? db).query(
      'categories',
      columns: ['id', 'name'],
      where: DirectorySupport.notDeletedClause,
    );
    return sortedForDisplay(rows, (r) => [r['name'] as String?]);
  }

  Future<({int id, String name})?> findActiveCategoryByNormalizedName(
    String input,
  ) async {
    final key = normalizeCategoryNameForLookup(input);
    if (key.isEmpty) return null;
    final rows = await getActiveCategoryRows();
    for (final r in rows) {
      final n = (r['name'] as String?)?.trim() ?? '';
      if (normalizeCategoryNameForLookup(n) == key) {
        return (id: r['id'] as int, name: n);
      }
    }
    return null;
  }

  Future<bool> categoryNormalizedNameTaken(
    String name, {
    int? excludeId,
    DatabaseExecutor? executor,
  }) async {
    final key = normalizeCategoryNameForLookup(name);
    if (key.isEmpty) return false;
    final rows = await getActiveCategoryRows(executor: executor);
    for (final r in rows) {
      if (excludeId != null && r['id'] == excludeId) continue;
      final n = (r['name'] as String?)?.trim() ?? '';
      if (normalizeCategoryNameForLookup(n) == key) return true;
    }
    return false;
  }

  Future<({int id, String name})?> _findSoftDeletedCategoryRowByNormalizedName(
    DatabaseExecutor executor,
    String input,
  ) async {
    final key = normalizeCategoryNameForLookup(input);
    if (key.isEmpty) return null;
    final rows = await executor.query(
      'categories',
      columns: ['id', 'name'],
      where: 'COALESCE(is_deleted, 0) = ?',
      whereArgs: [1],
      orderBy: 'id DESC',
    );
    for (final r in rows) {
      final n = (r['name'] as String?)?.trim() ?? '';
      if (normalizeCategoryNameForLookup(n) == key) {
        return (id: r['id'] as int, name: n);
      }
    }
    return null;
  }

  /// [rebuildSearchIndexInTxn]: από orchestrator — π.χ. [CallsRepository.rebuildSearchIndexForCallsByCategoryId].
  Future<({int id, bool restored})> insertCategoryAndGetId(
    String name, {
    required RebuildCallSearchIndexForCategoryInTxn rebuildSearchIndexInTxn,
  }) async {
    final t = name.trim();
    if (t.isEmpty) {
      throw StateError('Κενό όνομα κατηγορίας.');
    }
    final user = _support.auditPerformingUser();
    // Έλεγχος «υπάρχει ήδη;» και εγγραφή σε ΜΙΑ αποκλειστική συναλλαγή: δύο
    // αποθηκεύσεις μαζί (διπλό πάτημα, ή δύο σταθμοί στην κοινή βάση) δεν
    // βλέπουν πια και οι δύο «δεν υπάρχει» — η δεύτερη βρίσκει την πρώτη.
    return db.transaction((txn) async {
      if (await categoryNormalizedNameTaken(t, executor: txn)) {
        throw StateError('Υπάρχει ήδη κατηγορία με ισοδύναμο όνομα.');
      }
      final soft = await _findSoftDeletedCategoryRowByNormalizedName(txn, t);
      if (soft != null) {
        final id = soft.id;
        await txn.update(
          'categories',
          {'is_deleted': 0, 'name': t},
          where: 'id = ?',
          whereArgs: [id],
        );
        await txn.rawUpdate(
          'UPDATE calls SET category_text = ? WHERE category_id = ?',
          [t, id],
        );
        await AuditService.log(
          txn,
          action: kAuditActionRestore,
          userPerforming: user,
          details: 'categories id=$id (επαναφορά από διαγραμμένη)',
          entityType: AuditEntityTypes.category,
          entityId: id,
          entityName: t,
        );
        await rebuildSearchIndexInTxn(txn, id);
        return (id: id, restored: true);
      }
      final newId = await txn.insert('categories', {
        'name': t,
        'is_deleted': 0,
      });
      await AuditService.log(
        txn,
        action: AuditActions.createCategory,
        userPerforming: user,
        details: 'categories id=$newId',
        entityType: AuditEntityTypes.category,
        entityId: newId,
        entityName: t,
        newValues: {'name': t},
      );
      return (id: newId, restored: false);
    }, exclusive: true);
  }

  Future<void> updateCategoryNameAndSyncCalls({
    required int id,
    required String newCanonicalName,
    required RebuildCallSearchIndexForCategoryInTxn rebuildSearchIndexInTxn,
  }) async {
    final t = newCanonicalName.trim();
    if (t.isEmpty) throw ArgumentError('empty name');
    if (await categoryNormalizedNameTaken(t, excludeId: id)) {
      throw StateError('Υπάρχει ήδη κατηγορία με ισοδύναμο όνομα.');
    }
    final user = _support.auditPerformingUser();
    await db.transaction((txn) async {
      await txn.update(
        'categories',
        {'name': t},
        where: 'id = ?',
        whereArgs: [id],
      );
      await txn.rawUpdate(
        'UPDATE calls SET category_text = ? WHERE category_id = ?',
        [t, id],
      );
      await AuditService.log(
        txn,
        action: AuditActions.modifyCategory,
        userPerforming: user,
        details: 'categories id=$id',
        entityType: AuditEntityTypes.category,
        entityId: id,
        entityName: t,
        newValues: {'name': t},
      );
      await rebuildSearchIndexInTxn(txn, id);
    });
  }

  Future<void> softDeleteCategories(List<int> ids) async {
    if (ids.isEmpty) return;
    final user = _support.auditPerformingUser();
    await db.transaction((txn) async {
      for (final id in ids) {
        final catRows = await txn.query(
          'categories',
          columns: ['name'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        final catName = catRows.isEmpty
            ? null
            : (catRows.first['name'] as String?)?.trim();
        await txn.update(
          'categories',
          {'is_deleted': 1},
          where: 'id = ?',
          whereArgs: [id],
        );
        await AuditService.log(
          txn,
          action: kAuditActionDelete,
          userPerforming: user,
          details: 'categories id=$id',
          entityType: AuditEntityTypes.category,
          entityId: id,
          entityName: catName != null && catName.isNotEmpty ? catName : null,
        );
      }
    });
  }

  Future<void> restoreCategories(List<int> ids) async {
    if (ids.isEmpty) return;
    final user = _support.auditPerformingUser();
    await db.transaction((txn) async {
      for (final id in ids) {
        final catRows = await txn.query(
          'categories',
          columns: ['name'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        final catName = catRows.isEmpty
            ? null
            : (catRows.first['name'] as String?)?.trim();
        await txn.update(
          'categories',
          {'is_deleted': 0},
          where: 'id = ?',
          whereArgs: [id],
        );
        await AuditService.log(
          txn,
          action: kAuditActionRestore,
          userPerforming: user,
          details: 'categories id=$id',
          entityType: AuditEntityTypes.category,
          entityId: id,
          entityName: catName != null && catName.isNotEmpty ? catName : null,
        );
      }
    });
  }
}
