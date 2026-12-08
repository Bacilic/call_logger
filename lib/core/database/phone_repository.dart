import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../utils/asset_history_labels.dart';
import 'audit_service.dart';
import 'database_helper.dart';
import 'directory_support.dart';
import '../utils/display_text_sort.dart';

/// Persistence τηλεφώνων (`phones`, `department_phones`, σχετικά junctions).
class PhoneRepository {
  PhoneRepository(this.db, {DirectorySupport? support})
    : _support = support ?? DirectorySupport(db);

  final Database db;
  final DirectorySupport _support;

  static int _readCount(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return 0;
    final raw = rows.first['c'];
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse('$raw') ?? 0;
  }

  Future<void> addDepartmentDirectPhone(
    int departmentId,
    String phoneNumber, {
    DatabaseExecutor? executor,
  }) async {
    if (executor != null) {
      return _support.addDepartmentDirectPhoneInTxn(
        executor,
        departmentId,
        phoneNumber,
      );
    }
    await db.transaction(
      (txn) => _support.addDepartmentDirectPhoneInTxn(
        txn,
        departmentId,
        phoneNumber,
      ),
    );
  }

  Future<void> _removeDepartmentDirectPhoneInTxn(
    DatabaseExecutor txn,
    int departmentId,
    String phoneNumber,
  ) async {
    final t = phoneNumber.trim();
    if (t.isEmpty) return;
    final r = await txn.query(
      'phones',
      columns: ['id', 'department_id'],
      where: 'number = ?',
      whereArgs: [t],
      limit: 1,
    );
    if (r.isEmpty) return;
    final pid = r.first['id'] as int?;
    if (pid == null) return;
    final phoneDeptIdBefore = r.first['department_id'] as int?;
    final pre = await txn.query(
      'department_phones',
      where: 'department_id = ? AND phone_id = ?',
      whereArgs: [departmentId, pid],
      limit: 1,
    );
    final hadDepartmentPhonesRow = pre.isNotEmpty;
    final hadPhonesDepartmentId = phoneDeptIdBefore == departmentId;
    if (!hadDepartmentPhonesRow && !hadPhonesDepartmentId) return;

    if (hadDepartmentPhonesRow) {
      await txn.delete(
        'department_phones',
        where: 'department_id = ? AND phone_id = ?',
        whereArgs: [departmentId, pid],
      );
    }
    if (hadPhonesDepartmentId) {
      await txn.update(
        'phones',
        {'department_id': null},
        where: 'id = ?',
        whereArgs: [pid],
      );
    }
    final ap = _support.auditPerformingUser();
    await AuditService.log(
      txn,
      action: AuditActions.modifyPhone,
      userPerforming: ap,
      details: 'phones id=$pid (αφαίρεση τμήματος $departmentId)',
      entityType: AuditEntityTypes.phone,
      entityId: pid,
      entityName: t,
      oldValues: await _support.departmentAuditSnapshot(txn, departmentId),
    );
  }

  Future<void> removeDepartmentDirectPhone(
    int departmentId,
    String phoneNumber, {
    DatabaseExecutor? executor,
  }) async {
    if (executor != null) {
      return _removeDepartmentDirectPhoneInTxn(
        executor,
        departmentId,
        phoneNumber,
      );
    }
    await db.transaction(
      (txn) =>
          _removeDepartmentDirectPhoneInTxn(txn, departmentId, phoneNumber),
    );
  }

  Future<int?> getPhoneIdByNumber(
    String phoneNumber, {
    DatabaseExecutor? executor,
  }) async {
    final e = executor ?? db;
    await _support.ensurePhonesIsDeletedColumn(e);
    final t = phoneNumber.trim();
    if (t.isEmpty) return null;
    final rows = await e.query(
      'phones',
      columns: ['id'],
      where: 'number = ? AND ${DirectorySupport.notDeletedClause}',
      whereArgs: [t],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['id'] as int?;
  }

  /// Ο αριθμός ενός τηλεφώνου από το id του — `null` αν δεν υπάρχει.
  Future<String?> getNumberById(int phoneId) async {
    final rows = await db.query(
      'phones',
      columns: ['number'],
      where: 'id = ?',
      whereArgs: [phoneId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final number = (rows.first['number'] as String?)?.trim();
    return number == null || number.isEmpty ? null : number;
  }

  Future<int> countPhoneReferencesExcludingAudit(
    int phoneId,
    String phoneNumber,
  ) async {
    await _support.ensurePhonesIsDeletedColumn(db);
    final digits = DirectorySupport.phoneDigitsOnly(phoneNumber.trim());
    final userLinks = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM user_phones WHERE phone_id = ?',
      [phoneId],
    );
    final deptLinks = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM department_phones WHERE phone_id = ?',
      [phoneId],
    );
    final taskLinks = await db.rawQuery(
      '''
      SELECT COUNT(*) AS c FROM tasks
      WHERE phone_id = ? AND ${DirectorySupport.notDeletedClause}
      ''',
      [phoneId],
    );
    final callLinks = await db.rawQuery(
      '''
      SELECT COUNT(*) AS c FROM calls
      WHERE ${DirectorySupport.notDeletedClause}
        AND (
          TRIM(phone_text) = ?
          OR (
            ? != ''
            AND REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(
              COALESCE(phone_text, ''), ' ', ''), '-', ''), '(', ''), ')', ''), '+', '')
              LIKE '%' || ? || '%'
          )
        )
      ''',
      [phoneNumber.trim(), digits, digits],
    );
    return _readCount(userLinks) +
        _readCount(deptLinks) +
        _readCount(taskLinks) +
        _readCount(callLinks);
  }

  /// Ονομαστική/συνοπτική λίστα συνδέσεων τηλεφώνου (ίδιες κατηγορίες με το count).
  ///
  /// Σειρά: κάτοχοι → τμήματα → εκκρεμότητες → κλήσεις ιστορικού.
  Future<List<String>> phoneReferenceDescriptions(
    int phoneId,
    String phoneNumber,
  ) async {
    await _support.ensurePhonesIsDeletedColumn(db);
    final out = <String>[];

    final ownerRows = await db.rawQuery(
      '''
      SELECT u.first_name AS first_name, u.last_name AS last_name
      FROM user_phones up
      JOIN users u ON u.id = up.user_id
      WHERE up.phone_id = ?
      ''',
      [phoneId],
    );
    for (final r in sortedForDisplay(
      ownerRows,
      (r) => [r['last_name'] as String?, r['first_name'] as String?],
    )) {
      final name = _personDisplayName(r);
      if (name != null) out.add(name);
    }

    final deptRows = await db.rawQuery(
      '''
      SELECT d.name AS name
      FROM department_phones dp
      JOIN departments d ON d.id = dp.department_id
      WHERE dp.phone_id = ?
      ''',
      [phoneId],
    );
    for (final r in sortedForDisplay(deptRows, (r) => [r['name'] as String?])) {
      final name = (r['name'] as String?)?.trim() ?? '';
      if (name.isNotEmpty) out.add(name);
    }

    final history = await phoneHistoryLinkCounts(phoneId, phoneNumber);
    if (history.tasks > 0) {
      out.add(taskHistoryLabel(history.tasks, lastUsedAt: history.lastTaskAt));
    }
    if (history.calls > 0) {
      out.add(callHistoryLabel(history.calls, lastUsedAt: history.lastCallAt));
    }

    return out;
  }

  /// Μόνο οι **ιστορικές** συνδέσεις ενός τηλεφώνου — εκκρεμότητες και κλήσεις.
  ///
  /// Ο κάτοχος και το τμήμα ΔΕΝ μετρώνται εδώ: τα έχει σχεδόν κάθε τηλέφωνο,
  /// οπότε μια προειδοποίηση που τα περιλαμβάνει ισχύει πάντα και δεν
  /// προειδοποιεί για τίποτα.
  Future<AssetHistoryLinkCounts> phoneHistoryLinkCounts(
    int phoneId,
    String phoneNumber,
  ) async {
    final taskLinks = await db.rawQuery(
      '''
      SELECT COUNT(*) AS c, MAX(COALESCE(updated_at, created_at)) AS last_at
      FROM tasks
      WHERE phone_id = ? AND ${DirectorySupport.notDeletedClause}
      ''',
      [phoneId],
    );

    final digits = DirectorySupport.phoneDigitsOnly(phoneNumber.trim());
    final callLinks = await db.rawQuery(
      '''
      SELECT COUNT(*) AS c, MAX(date) AS last_at FROM calls
      WHERE ${DirectorySupport.notDeletedClause}
        AND (
          TRIM(phone_text) = ?
          OR (
            ? != ''
            AND REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(
              COALESCE(phone_text, ''), ' ', ''), '-', ''), '(', ''), ')', ''), '+', '')
              LIKE '%' || ? || '%'
          )
        )
      ''',
      [phoneNumber.trim(), digits, digits],
    );

    return (
      tasks: _readCount(taskLinks),
      calls: _readCount(callLinks),
      lastTaskAt: DirectorySupport.readTimestamp(taskLinks, 'last_at'),
      lastCallAt: DirectorySupport.readTimestamp(callLinks, 'last_at'),
    );
  }

  static String? _personDisplayName(Map<String, dynamic> row) {
    final first = (row['first_name'] as String?)?.trim() ?? '';
    final last = (row['last_name'] as String?)?.trim() ?? '';
    final name = '$first $last'.trim();
    return name.isEmpty ? null : name;
  }

  Future<void> softDeletePhones(
    List<int> ids, {
    DatabaseExecutor? executor,
  }) async {
    if (ids.isEmpty) return;

    Future<void> run(DatabaseExecutor txn) async {
      final user = _support.auditPerformingUser();
      for (final id in ids) {
        final rows = await txn.query(
          'phones',
          columns: ['number'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) continue;
        final number = (rows.first['number'] as String?)?.trim() ?? '';
        final lostLinks = [
          ...await _support.describeLostUsersInTxn(
            txn,
            linkTable: 'user_phones',
            linkColumn: 'phone_id',
            id: id,
          ),
          ...await _support.describeLostDepartmentsOfPhoneInTxn(txn, id),
        ];
        await txn.delete(
          'department_phones',
          where: 'phone_id = ?',
          whereArgs: [id],
        );
        await _support.deleteUserPhoneLinksInTxn(txn, phoneId: id);
        await txn.update(
          'phones',
          {'department_id': null, 'is_deleted': 1},
          where: 'id = ?',
          whereArgs: [id],
        );
        await AuditService.log(
          txn,
          action: DatabaseHelper.auditActionDelete,
          userPerforming: user,
          details: DirectorySupport.mergeAuditDetailLines(
            'phones id=$id',
            lostLinks,
          ),
          entityType: AuditEntityTypes.phone,
          entityId: id,
          entityName: number.isEmpty ? null : number,
        );
      }
    }

    if (executor != null) return run(executor);
    return db.transaction(run);
  }

  /// Un-soft-delete τηλεφώνων (καθρέφτης του [softDeletePhones]· χωρίς επαναφορά συνδέσμων).
  Future<void> restorePhones(
    List<int> ids, {
    DatabaseExecutor? executor,
  }) async {
    if (ids.isEmpty) return;

    Future<void> run(DatabaseExecutor txn) async {
      final user = _support.auditPerformingUser();
      for (final id in ids) {
        final rows = await txn.query(
          'phones',
          columns: ['number'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) continue;
        final number = (rows.first['number'] as String?)?.trim() ?? '';
        await txn.update(
          'phones',
          {'is_deleted': 0},
          where: 'id = ?',
          whereArgs: [id],
        );
        await AuditService.log(
          txn,
          action: DatabaseHelper.auditActionRestore,
          userPerforming: user,
          details: 'phones id=$id',
          entityType: AuditEntityTypes.phone,
          entityId: id,
          entityName: number.isEmpty ? null : number,
        );
      }
    }

    if (executor != null) return run(executor);
    return db.transaction(run);
  }

  Future<Map<int, List<String>>> getDepartmentDirectPhonesMap() async {
    await _support.ensurePhonesDepartmentColumn(db);
    await _support.ensurePhonesIsDeletedColumn(db);
    final rows = await db.rawQuery('''
      SELECT src.department_id AS department_id, src.number AS number
      FROM (
        SELECT dp.department_id AS department_id, p.number AS number
        FROM department_phones dp
        JOIN phones p ON p.id = dp.phone_id
        WHERE COALESCE(p.is_deleted, 0) = 0
        UNION
        SELECT p.department_id AS department_id, p.number AS number
        FROM phones p
        WHERE p.department_id IS NOT NULL
          AND COALESCE(p.is_deleted, 0) = 0
      ) src
      ORDER BY src.department_id, src.number
    ''');
    final out = <int, List<String>>{};
    for (final row in rows) {
      final did = row['department_id'] as int?;
      final num = row['number'] as String?;
      if (did == null || num == null) continue;
      out.putIfAbsent(did, () => []).add(num);
    }
    return out;
  }

  /// Κατάλογος τηλεφώνων χωρίς συνδεδεμένο χρήστη (`user_phones`).
  Future<List<Map<String, dynamic>>> getNonUserPhonesCatalogRows() async {
    await _support.ensurePhonesDepartmentColumn(db);
    await _support.ensurePhonesIsDeletedColumn(db);
    return db.rawQuery('''
WITH phone_dept AS (
  SELECT p.id AS phone_id, p.department_id AS dept_id
  FROM phones p
  WHERE p.department_id IS NOT NULL
    AND COALESCE(p.is_deleted, 0) = 0
  UNION
  SELECT dp.phone_id AS phone_id, dp.department_id AS dept_id
  FROM department_phones dp
  JOIN phones p ON p.id = dp.phone_id
  WHERE COALESCE(p.is_deleted, 0) = 0
)
SELECT
  p.id AS phone_id,
  p.number AS number,
  GROUP_CONCAT(DISTINCT d.name) AS dept_names,
  MIN(d.id) AS primary_department_id
FROM phones p
LEFT JOIN phone_dept pd ON pd.phone_id = p.id
LEFT JOIN departments d ON d.id = pd.dept_id AND COALESCE(d.is_deleted, 0) = 0
WHERE COALESCE(p.is_deleted, 0) = 0
  AND NOT EXISTS (SELECT 1 FROM user_phones up WHERE up.phone_id = p.id)
GROUP BY p.id, p.number
ORDER BY p.number COLLATE NOCASE ASC
''');
  }

  Future<bool> phoneNumberExists(String phoneNumber) async {
    final t = phoneNumber.trim();
    if (t.isEmpty) return false;
    await _support.ensurePhonesIsDeletedColumn(db);
    final rows = await db.query(
      'phones',
      columns: ['id'],
      where: 'number = ? AND ${DirectorySupport.notDeletedClause}',
      whereArgs: [t],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> updatePhoneDepartment(
    String phoneNumber,
    int departmentId,
  ) async {
    final t = phoneNumber.trim();
    if (t.isEmpty) return;
    await db.transaction((txn) async {
      await _support.ensurePhonesDepartmentColumn(txn);
      final beforeRows = await txn.query(
        'phones',
        columns: ['id', 'department_id'],
        where: 'number = ?',
        whereArgs: [t],
        limit: 1,
      );
      final beforeDept = beforeRows.isEmpty
          ? null
          : beforeRows.first['department_id'] as int?;
      final beforeId = beforeRows.isEmpty
          ? null
          : beforeRows.first['id'] as int?;
      final pid = await _support.upsertPhoneIdByNumber(txn, t);
      if (pid == null) return;
      await txn.update(
        'phones',
        {'department_id': departmentId},
        where: 'id = ?',
        whereArgs: [pid],
      );
      await txn.delete(
        'department_phones',
        where: 'phone_id = ?',
        whereArgs: [pid],
      );
      await txn.insert('department_phones', {
        'department_id': departmentId,
        'phone_id': pid,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      final dp = await txn.query(
        'department_phones',
        where: 'department_id = ? AND phone_id = ?',
        whereArgs: [departmentId, pid],
      );
      if (beforeDept == departmentId && beforeId != null && dp.isNotEmpty) {
        return;
      }
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: AuditActions.modifyPhone,
        userPerforming: ap,
        details: 'phones id=$pid',
        entityType: AuditEntityTypes.phone,
        entityId: pid,
        entityName: t,
        oldValues: beforeDept == null
            ? null
            : await _support.departmentAuditSnapshot(txn, beforeDept),
        newValues: await _support.departmentAuditSnapshot(txn, departmentId),
      );
    });
  }

  /// Οι υπάλληλοι που κρατούν τον αριθμό.
  Future<List<int>> holderUserIds(
    String phoneNumber, {
    DatabaseExecutor? executor,
  }) async {
    final t = phoneNumber.trim();
    if (t.isEmpty) return const [];
    final rows = await (executor ?? db).rawQuery(
      'SELECT up.user_id FROM user_phones up '
      'JOIN phones p ON p.id = up.phone_id WHERE p.number = ?',
      [t],
    );
    return [
      for (final r in rows)
        if (r['user_id'] is int) r['user_id'] as int,
    ];
  }

  /// Τα τμήματα που έχουν τον αριθμό κοινόχρηστο.
  Future<Set<int>> sharedDepartmentIds(
    String phoneNumber, {
    DatabaseExecutor? executor,
  }) async {
    final t = phoneNumber.trim();
    if (t.isEmpty) return const {};
    final rows = await (executor ?? db).rawQuery(
      'SELECT dp.department_id AS d FROM department_phones dp '
      'JOIN phones p ON p.id = dp.phone_id WHERE p.number = ? '
      'UNION SELECT department_id AS d FROM phones '
      'WHERE number = ? AND department_id IS NOT NULL',
      [t, t],
    );
    return {
      for (final r in rows)
        if (r['d'] is int) r['d'] as int,
    };
  }

  /// Λύνει τον αριθμό από **έναν** υπάλληλο· οι υπόλοιποι κάτοχοι μένουν.
  Future<void> unlinkPhoneFromUser(
    int userId,
    String phoneNumber, {
    DatabaseExecutor? executor,
  }) async {
    Future<void> run(DatabaseExecutor txn) async {
      final t = phoneNumber.trim();
      if (t.isEmpty) return;
      final rows = await txn.query(
        'phones',
        columns: ['id'],
        where: 'number = ?',
        whereArgs: [t],
        limit: 1,
      );
      final pid = rows.isEmpty ? null : rows.first['id'] as int?;
      if (pid == null) return;
      final removed = await _support.deleteUserPhoneLinksInTxn(
        txn,
        phoneId: pid,
        userId: userId,
      );
      if (removed == 0) return;
      await AuditService.log(
        txn,
        action: AuditActions.modifyPhone,
        userPerforming: _support.auditPerformingUser(),
        details: 'phones id=$pid (αφαίρεση από υπάλληλο $userId)',
        entityType: AuditEntityTypes.phone,
        entityId: pid,
        entityName: t,
        oldValues: {'linked_user_id': userId},
        newValues: {'linked_user_id': null},
      );
    }

    if (executor != null) return run(executor);
    await db.transaction(run);
  }

  Future<void> removePhoneFromAllUsers(
    String phoneNumber, {
    DatabaseExecutor? executor,
  }) async {
    if (executor != null) {
      return _support.removePhoneFromAllUsersInTxn(executor, phoneNumber);
    }
    await db.transaction(
      (txn) => _support.removePhoneFromAllUsersInTxn(txn, phoneNumber),
    );
  }
}
