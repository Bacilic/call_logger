import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'audit_service.dart';
import 'building_map_repository.dart';
import 'database_helper.dart';
import 'directory_support.dart';
import 'user_repository.dart';

/// Orchestrator επιδιορθώσεων ακεραιότητας καταλόγου και εκκρεμοτήτων.
class IntegrityService {
  IntegrityService(this.db, {DirectorySupport? support, UserRepository? users})
    : _support = support ?? DirectorySupport(db) {
    _users = users ?? UserRepository(db, support: _support);
  }

  final Database db;
  final DirectorySupport _support;
  late final UserRepository _users;

  // Μικροί αναζητητές ονόματος για το `entity_name` του Ιστορικού.
  //
  // Κάθε επιδιόρθωση οφείλει να ονομάζει το αντικείμενό της όπως κάθε άλλη
  // ενέργεια: «Μαγειρεία», όχι «Τμήμα #5». Χωρίς όνομα, ο μορφοποιητής πέφτει
  // στο εφεδρικό «Τύπος #id» — που δεν λέει τίποτα σε ανθρώπινο μάτι.

  Future<String?> _departmentNameById(DatabaseExecutor e, int id) async {
    final rows = await e.query(
      'departments',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final name = (rows.first['name'] as String?)?.trim() ?? '';
    return name.isEmpty ? null : name;
  }

  Future<String?> _userNameById(DatabaseExecutor e, int id) async {
    final row = await _support.userRowById(e, id);
    final name = _support.userDisplayNameFromRow(row).trim();
    return name.isEmpty ? null : name;
  }

  Future<String?> _phoneNumberById(DatabaseExecutor e, int id) async {
    final rows = await e.query(
      'phones',
      columns: ['number'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final number = (rows.first['number'] as String?)?.trim() ?? '';
    return number.isEmpty ? null : number;
  }

  Future<String?> _equipmentCodeById(DatabaseExecutor e, int id) async {
    final rows = await e.query(
      'equipment',
      columns: ['code_equipment'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final code = (rows.first['code_equipment'] as String?)?.trim() ?? '';
    return code.isEmpty ? null : code;
  }

  Future<void> softDeleteTask(int id) async {
    await db.transaction((txn) => softDeleteTaskInTxn(txn, id));
  }

  /// Η διαγραφή μέσα σε συναλλαγή του καλούντα: ο έλεγχος «άλλαξε κάτι στο
  /// μεταξύ;» και η διαγραφή γίνονται έτσι ατομικά, χωρίς παράθυρο ανάμεσα.
  Future<void> softDeleteTaskInTxn(DatabaseExecutor txn, int id) async {
    final user = _support.auditPerformingUser();
    {
      final titleRows = await txn.query(
        'tasks',
        columns: ['title'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      final taskTitle = titleRows.isEmpty
          ? null
          : (titleRows.first['title'] as String?)?.trim();
      // Μόνο η πραγματική μετάβαση γράφεται: αν δύο σταθμοί διαγράψουν
      // σχεδόν ταυτόχρονα, ο δεύτερος δεν αφήνει δεύτερη «διαγραφή» στο
      // Ιστορικό για κάτι που είχε ήδη γίνει.
      final changed = await txn.update(
        'tasks',
        {'is_deleted': 1},
        where: 'id = ? AND COALESCE(is_deleted, 0) = 0',
        whereArgs: [id],
      );
      if (changed == 0) return;
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionDelete,
        userPerforming: user,
        details: 'tasks id=$id',
        entityType: AuditEntityTypes.task,
        entityId: id,
        entityName: taskTitle != null && taskTitle.isNotEmpty
            ? taskTitle
            : null,
      );
    }
  }

  Future<void> softDeletePhoneForIntegrity({
    required int phoneId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    final user = _support.auditPerformingUser();
    await db.transaction((txn) async {
      final rows = await txn.query(
        'phones',
        columns: ['number'],
        where: 'id = ?',
        whereArgs: [phoneId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final number = (rows.first['number'] as String?)?.trim() ?? '';
      await txn.delete(
        'department_phones',
        where: 'phone_id = ?',
        whereArgs: [phoneId],
      );
      await _support.deleteUserPhoneLinksInTxn(txn, phoneId: phoneId);
      await txn.update(
        'phones',
        {'department_id': null, 'is_deleted': 1},
        where: 'id = ?',
        whereArgs: [phoneId],
      );
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: user,
        details: details,
        entityType: AuditEntityTypes.phone,
        entityId: phoneId,
        entityName: number.isEmpty ? null : number,
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  Future<void> deleteCallExternalLinkForIntegrity({
    required int linkId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    await db.transaction((txn) async {
      // Το εισιτήριο διαβάζεται ΠΡΙΝ τη διαγραφή — μετά δεν υπάρχει πού.
      final linkRows = await txn.query(
        'call_external_links',
        columns: ['external_id'],
        where: 'id = ?',
        whereArgs: [linkId],
        limit: 1,
      );
      final externalId = linkRows.isEmpty
          ? ''
          : (linkRows.first['external_id'] as String?)?.trim() ?? '';
      await txn.delete(
        'call_external_links',
        where: 'id = ?',
        whereArgs: [linkId],
      );
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.call,
        entityId: linkId,
        entityName: externalId.isEmpty ? null : 'Εισιτήριο $externalId',
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  Future<void> deleteOrphanUserPhonesJunction({
    required int userId,
    required int phoneId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    await db.transaction((txn) async {
      await _support.deleteUserPhoneLinksInTxn(
        txn,
        phoneId: phoneId,
        userId: userId,
      );
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.phone,
        entityId: phoneId,
        entityName: await _phoneNumberById(txn, phoneId),
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  Future<void> deleteOrphanDepartmentPhonesJunction({
    required int departmentId,
    required int phoneId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    await db.transaction((txn) async {
      await txn.delete(
        'department_phones',
        where: 'department_id = ? AND phone_id = ?',
        whereArgs: [departmentId, phoneId],
      );
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.phone,
        entityId: phoneId,
        entityName: await _phoneNumberById(txn, phoneId),
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  Future<void> deleteOrphanUserEquipmentJunction({
    required int userId,
    required int equipmentId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    await db.transaction((txn) async {
      await txn.delete(
        'user_equipment',
        where: 'user_id = ? AND equipment_id = ?',
        whereArgs: [userId, equipmentId],
      );
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.equipment,
        entityId: equipmentId,
        entityName: await _equipmentCodeById(txn, equipmentId),
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  Future<void> linkOrphanPhoneToDepartmentForIntegrity({
    required int phoneId,
    required int departmentId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    await db.transaction((txn) async {
      await _support.ensurePhonesDepartmentColumn(txn);
      final rows = await txn.query(
        'phones',
        columns: ['number'],
        where: 'id = ?',
        whereArgs: [phoneId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final number = rows.first['number'] as String? ?? '';
      await txn.update(
        'phones',
        {'department_id': departmentId, 'is_deleted': 0},
        where: 'id = ?',
        whereArgs: [phoneId],
      );
      await txn.delete(
        'department_phones',
        where: 'phone_id = ?',
        whereArgs: [phoneId],
      );
      await txn.insert('department_phones', {
        'department_id': departmentId,
        'phone_id': phoneId,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.phone,
        entityId: phoneId,
        entityName: number.isEmpty ? null : number,
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  Future<void> linkOrphanPhoneToUserForIntegrity({
    required int phoneId,
    required int userId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    final rows = await db.query(
      'phones',
      columns: ['number'],
      where: 'id = ?',
      whereArgs: [phoneId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final number = (rows.first['number'] as String?)?.trim() ?? '';
    if (number.isEmpty) return;
    await db.transaction((txn) async {
      final existing = await _users.userPhoneNumbersOrdered(txn, userId);
      if (existing.contains(number)) return;
      await _users.updateUser(
        userId,
        {
          'phones': [...existing, number],
        },
        recordAudit: false,
        expected: null,
        executor: txn,
      );
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.phone,
        entityId: phoneId,
        entityName: number,
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  Future<void> fixDepartmentNameKeyForIntegrity({
    required int departmentId,
    required String nameKey,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    await db.transaction((txn) async {
      await txn.update(
        'departments',
        {'name_key': nameKey},
        where: 'id = ?',
        whereArgs: [departmentId],
      );
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.department,
        entityId: departmentId,
        entityName: await _departmentNameById(txn, departmentId),
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  Future<void> softDeleteUserForIntegrity({
    required int userId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    await db.transaction((txn) async {
      await _users.deleteUsers([userId], executor: txn);
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.user,
        entityId: userId,
        // Η διαγραφή είναι αναστρέψιμη — η γραμμή υπάρχει ακόμη και δίνει όνομα.
        entityName: await _userNameById(txn, userId),
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  Future<void> updateUserDepartmentForIntegrity({
    required int userId,
    required int? departmentId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,

    /// Ό,τι πρέπει να γραφτεί μαζί με την ανάθεση, στην **ίδια** συναλλαγή —
    /// π.χ. τα εσωτερικά που δεν ακολουθούν τον υπάλληλο σε εταιρεία. Αν
    /// αποτύχει, δεν γίνεται ούτε η ανάθεση.
    Future<void> Function(DatabaseExecutor txn)? alsoInTransaction,
  }) async {
    await db.transaction((txn) async {
      await alsoInTransaction?.call(txn);
      await _users.updateUser(
        userId,
        {'department_id': departmentId},
        recordAudit: false,
        expected: null,
        executor: txn,
      );
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.user,
        entityId: userId,
        entityName: await _userNameById(txn, userId),
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  Future<Map<String, dynamic>?> integrityUpdateTaskFk(
    DatabaseExecutor e,
    int taskId,
    String field,
    int? newValue,
  ) async {
    const allowed = {
      'call_id',
      'caller_id',
      'equipment_id',
      'department_id',
      'phone_id',
    };
    if (!allowed.contains(field)) {
      throw ArgumentError('Άκυρο πεδίο εκκρεμότητας: $field');
    }
    final rows = await e.query(
      'tasks',
      where: 'id = ?',
      whereArgs: [taskId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final oldRow = Map<String, dynamic>.from(rows.first);
    await e.update(
      'tasks',
      {field: newValue},
      where: 'id = ?',
      whereArgs: [taskId],
    );
    return oldRow;
  }

  Future<Map<String, dynamic>?> integritySyncTaskTimestamps(
    DatabaseExecutor e,
    int taskId,
  ) async {
    final rows = await e.query(
      'tasks',
      where: 'id = ?',
      whereArgs: [taskId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final oldRow = Map<String, dynamic>.from(rows.first);
    final created = oldRow['created_at'];
    if (created == null) return oldRow;
    await e.update(
      'tasks',
      {'updated_at': created},
      where: 'id = ?',
      whereArgs: [taskId],
    );
    return oldRow;
  }

  Future<String> integrityDepartmentLabel(
    DatabaseExecutor e,
    int? departmentId,
  ) async {
    if (departmentId == null) return '—';
    final rows = await e.query(
      'departments',
      columns: ['name', 'is_deleted'],
      where: 'id = ?',
      whereArgs: [departmentId],
      limit: 1,
    );
    if (rows.isEmpty) return 'Τμήμα ID $departmentId [Ανύπαρκτο]';
    final name = (rows.first['name'] as String?)?.trim() ?? '';
    final deleted = (rows.first['is_deleted'] as int?) == 1;
    final status = deleted ? '[Διαγραμμένο]' : '[Ενεργό]';
    if (name.isEmpty) return 'Τμήμα ID $departmentId $status';
    return 'Τμήμα $name $status (ID $departmentId)';
  }

  Future<String> integrityUserLabel(DatabaseExecutor e, int? userId) async {
    if (userId == null) return '—';
    final row = await _support.userRowById(e, userId);
    if (row == null) return 'Χρήστης ID $userId [Ανύπαρκτος]';
    final name = _support.userDisplayNameFromRow(row);
    final deleted = (row['is_deleted'] as int?) == 1;
    final status = deleted ? '[Διαγραμμένος]' : '[Ενεργός]';
    if (name.isEmpty) return 'Χρήστης ID $userId $status';
    return 'Χρήστης $name $status (ID $userId)';
  }

  Future<void> disconnectPhoneFromDepartmentForIntegrity({
    required int phoneId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    await db.transaction((txn) async {
      final rows = await txn.query(
        'phones',
        columns: ['number', 'department_id'],
        where: 'id = ?',
        whereArgs: [phoneId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final number = (rows.first['number'] as String?)?.trim() ?? '';
      await txn.update(
        'phones',
        {'department_id': null},
        where: 'id = ?',
        whereArgs: [phoneId],
      );
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.phone,
        entityId: phoneId,
        entityName: number.isEmpty ? null : number,
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  /// Ορίζει το τμήμα ενός μηχανήματος από τον Έλεγχο ακεραιότητας — νέο
  /// τμήμα, ή κενό για αποσύνδεση.
  Future<void> setEquipmentDepartmentForIntegrity({
    required int equipmentId,
    required int? departmentId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    await db.transaction((txn) async {
      final rows = await txn.query(
        'equipment',
        columns: ['code_equipment', 'department_id'],
        where: 'id = ?',
        whereArgs: [equipmentId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final code = (rows.first['code_equipment'] as String?)?.trim() ?? '';
      await txn.update(
        'equipment',
        {'department_id': departmentId},
        where: 'id = ?',
        whereArgs: [equipmentId],
      );
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.equipment,
        entityId: equipmentId,
        entityName: code.isEmpty ? null : code,
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }

  Future<void> clearDepartmentFloorForIntegrity({
    required int departmentId,
    required String details,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) async {
    final placementClear =
        BuildingMapRepository.clearedBuildingMapPlacementColumns(
          clearFloorId: true,
        );
    await db.transaction((txn) async {
      final rows = await txn.query(
        'departments',
        columns: ['name'],
        where: 'id = ?',
        whereArgs: [departmentId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final name = (rows.first['name'] as String?)?.trim();
      await txn.update(
        'departments',
        placementClear,
        where: 'id = ?',
        whereArgs: [departmentId],
      );
      final ap = _support.auditPerformingUser();
      await AuditService.log(
        txn,
        action: DatabaseHelper.auditActionIntegrityFix,
        userPerforming: ap,
        details: details,
        entityType: AuditEntityTypes.department,
        entityId: departmentId,
        entityName: (name == null || name.isEmpty) ? null : name,
        oldValues: oldValues,
        newValues: newValues,
      );
    });
  }
}
