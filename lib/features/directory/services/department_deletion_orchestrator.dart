import '../../../core/database/sqlite_types.dart';
import '../../../core/database/department_repository.dart';
import '../../../core/services/lookup_service.dart';
import '../screens/widgets/department_employee_reassign_dialog.dart';
import '../screens/widgets/shared_asset_disconnect_dialog.dart';
import 'department_employee_deletion_apply.dart';
import 'department_employee_reassign_apply.dart';
import 'department_deletion_undo_record.dart';
import 'department_left_behind_assets.dart';
import 'shared_asset_disconnect_apply.dart';
import 'user_deletion_undo_record.dart';

/// Υπάλληλος του διαγραφόμενου τμήματος που επιλέχθηκε προς **διαγραφή** (όχι
/// μεταφορά), μαζί με τις αποφάσεις τύχης του προσωπικού τηλεφώνου/εξοπλισμού του.
class DepartmentEmployeeDeletion {
  const DepartmentEmployeeDeletion({
    required this.userId,
    this.phoneBatch = const SharedAssetDisconnectBatchResult(),
    this.equipmentBatch = const SharedAssetDisconnectBatchResult(),
  });

  final int userId;
  final SharedAssetDisconnectBatchResult phoneBatch;
  final SharedAssetDisconnectBatchResult equipmentBatch;
}

/// Συγκεντρωμένο σχέδιο διαγραφής ενός τμήματος (αποφάσεις διαλόγων).
class DepartmentDeletionPlan {
  const DepartmentDeletionPlan({
    required this.departmentId,
    required this.employeeBatch,
    required this.sharedBatch,
    this.deletedEmployees = const [],
    this.leftBehind = const [],
  });

  final int departmentId;
  final DepartmentEmployeeReassignBatch employeeBatch;
  final SharedAssetDisconnectBatchResult sharedBatch;
  final List<DepartmentEmployeeDeletion> deletedEmployees;

  /// Ό,τι δεν ακολουθεί τους μεταφερόμενους σε εταιρεία ή εξωτερική μονάδα.
  final List<DepartmentEmployeeLeftBehind> leftBehind;
}

/// Ό,τι χρειάζεται η αναίρεση από μια διαγραφή τμημάτων που εκτελέστηκε.
class DepartmentDeletionOutcome {
  const DepartmentDeletionOutcome({
    required this.employeesUndo,
    this.leftBehindUndo = DepartmentLeftBehindUndo.empty,
  });

  /// Οι υπάλληλοι που διαγράφηκαν μαζί με το τμήμα.
  final UserDeletionUndoRecord employeesUndo;

  /// Ό,τι άφησαν πίσω οι μεταφερόμενοι.
  final DepartmentLeftBehindUndo leftBehindUndo;
}

/// Εφαρμόζει όλα τα [plans] σε **ένα** transaction: μεταφορές υπαλλήλων,
/// διαγραφές υπαλλήλων (με την τύχη τηλεφώνων/εξοπλισμού τους), κοινόχρηστα,
/// και soft-delete των τμημάτων. Μετά το commit (και μόνο τότε) κάνει μία φορά
/// reload του [LookupService].
///
/// Επιστρέφει ό,τι χρειάζεται η αναίρεση (διαγραμμένοι υπάλληλοι και ό,τι
/// άφησαν πίσω οι μεταφερόμενοι), για το [buildDepartmentDeletionUndoRecord].
Future<DepartmentDeletionOutcome> applyDepartmentDeletionPlansAtomic(
  Database db,
  List<DepartmentDeletionPlan> plans,
) async {
  if (plans.isEmpty) {
    return const DepartmentDeletionOutcome(
      employeesUndo: UserDeletionUndoRecord(
        deletedUserIds: [],
        originalUserPhones: {},
        originalUserEquipmentIds: {},
        phoneDeptAdds: [],
        equipmentDeptSets: [],
        softDeletedPhoneNumbers: [],
        softDeletedEquipmentCodes: [],
      ),
    );
  }

  final allDeletions = <DepartmentEmployeeDeletion>[
    for (final plan in plans) ...plan.deletedEmployees,
  ];

  late UserDeletionUndoRecord employeesUndo;
  late DepartmentLeftBehindUndo leftBehindUndo;
  await db.transaction((txn) async {
    // Πρώτα ό,τι αφήνουν πίσω οι μεταφερόμενοι: κρίνεται όσο ο άνθρωπος
    // κρατά ακόμη τα πράγματά του.
    leftBehindUndo = await applyDepartmentLeftBehindInTxn(txn, db, [
      for (final plan in plans) ...plan.leftBehind,
    ]);
    for (final plan in plans) {
      await applyDepartmentEmployeeReassignBatch(
        db,
        plan.employeeBatch,
        executor: txn,
      );
      await applyDepartmentSharedAssetDisconnectBatch(
        db,
        plan.sharedBatch,
        sourceDepartmentId: plan.departmentId,
        executor: txn,
      );
    }
    employeesUndo = await applyDepartmentEmployeeDeletionsInTxn(
      txn,
      db,
      allDeletions,
    );
    await DepartmentRepository(db).softDeleteDepartments([
      for (final p in plans) p.departmentId,
    ], executor: txn);
  });

  LookupService.instance.resetForReload();
  await LookupService.instance.loadFromDatabase();
  return DepartmentDeletionOutcome(
    employeesUndo: employeesUndo,
    leftBehindUndo: leftBehindUndo,
  );
}

/// Το σημείωμα αναίρεσης μιας διαγραφής τμημάτων που **μόλις εκτελέστηκε**.
///
/// Ζει εδώ, δίπλα στην εκτέλεση, και όχι στην οθόνη: έτσι η οθόνη και τα
/// τεστ φτιάχνουν το ίδιο σημείωμα από τον ίδιο κώδικα — ένα λάθος στη
/// σύνθεσή του δεν μπορεί να κρυφτεί πίσω από ένα αντίγραφο στο τεστ.
///
/// Καλείται **μετά** το [applyDepartmentDeletionPlansAtomic]: τα τμήματα που
/// δημιουργήθηκαν ως προορισμοί μεταφοράς βρίσκονται πια στη βάση.
Future<DepartmentDeletionUndoRecord> buildDepartmentDeletionUndoRecord(
  Database db, {
  required List<DepartmentDeletionPlan> plans,
  required DepartmentDeletionOutcome outcome,
  required List<int> createdDepartmentIds,
}) async {
  final deletedEmployeesUndo = outcome.employeesUndo;
  final departmentsRepo = DepartmentRepository(db);

  Future<int?> resolveTransferDeptId(SharedAssetTransferTarget target) async {
    if (target.departmentId != null) return target.departmentId;
    return departmentsRepo.findActiveDepartmentIdByName(
      target.newDepartmentName,
    );
  }

  final reassignedEmployees = <DepartmentDeletionReassignedEmployee>[];
  final phoneTransfers = <DepartmentDeletionPhoneTransfer>[];
  final softDeletedPhones = <DepartmentDeletionSoftDeletedPhone>[];
  final equipmentTransfers = <DepartmentDeletionEquipmentTransfer>[];
  final softDeletedEquipment = <DepartmentDeletionSoftDeletedEquipment>[];

  for (final plan in plans) {
    final deletedDeptId = plan.departmentId;
    for (final entry in plan.employeeBatch.transfers.entries) {
      reassignedEmployees.add(
        DepartmentDeletionReassignedEmployee(
          userId: entry.key,
          originalDeletedDeptId: deletedDeptId,
        ),
      );
    }
    for (final entry in plan.sharedBatch.phoneTransfers.entries) {
      final toId = await resolveTransferDeptId(entry.value);
      if (toId == null) continue;
      phoneTransfers.add(
        DepartmentDeletionPhoneTransfer(
          phoneNumber: entry.key,
          fromDeletedDeptId: deletedDeptId,
          toTargetDeptId: toId,
        ),
      );
    }
    for (final phone in plan.sharedBatch.phonesToDelete) {
      softDeletedPhones.add(
        DepartmentDeletionSoftDeletedPhone(
          phoneNumber: phone,
          deletedDeptId: deletedDeptId,
        ),
      );
    }
    for (final entry in plan.sharedBatch.equipmentTransfers.entries) {
      final toId = await resolveTransferDeptId(entry.value);
      if (toId == null) continue;
      equipmentTransfers.add(
        DepartmentDeletionEquipmentTransfer(
          code: entry.key,
          deletedDeptId: deletedDeptId,
          toTargetDeptId: toId,
        ),
      );
    }
    for (final code in plan.sharedBatch.equipmentToDelete) {
      softDeletedEquipment.add(
        DepartmentDeletionSoftDeletedEquipment(
          code: code,
          deletedDeptId: deletedDeptId,
        ),
      );
    }
  }

  return DepartmentDeletionUndoRecord(
    deletedDepartmentIds: [for (final p in plans) p.departmentId],
    reassignedEmployees: reassignedEmployees,
    phoneTransfers: phoneTransfers,
    softDeletedPhones: softDeletedPhones,
    equipmentTransfers: equipmentTransfers,
    softDeletedEquipment: softDeletedEquipment,
    deletedEmployeesUndo: deletedEmployeesUndo.deletedUserIds.isEmpty
        ? null
        : deletedEmployeesUndo,
    createdDepartmentIds: createdDepartmentIds,
    leftBehindUndo: outcome.leftBehindUndo,
  );
}
