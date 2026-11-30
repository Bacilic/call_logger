import '../../../core/database/sqlite_types.dart';
import '../../../core/database/department_repository.dart';
import '../../../core/services/lookup_service.dart';
import '../screens/widgets/department_employee_reassign_dialog.dart';
import '../screens/widgets/shared_asset_disconnect_dialog.dart';
import 'department_employee_deletion_apply.dart';
import 'department_employee_reassign_apply.dart';
import 'department_deletion_messages.dart';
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

/// Τα ονόματα των **νέων** τμημάτων που ζήτησε ο χρήστης ως προορισμούς
/// μεταφοράς, σε όλες τις αποφάσεις του σχεδίου.
///
/// Κάποιο μπορεί να υπάρχει ήδη στη βάση· το ποια δημιουργήθηκαν πραγματικά το
/// κρίνει η [executeDepartmentDeletion], ώστε η αναίρεση να σβήσει μόνο αυτά.
Set<String> requestedNewDepartmentNames(List<DepartmentDeletionPlan> plans) {
  final names = <String>{};
  void collect(SharedAssetTransferTarget target) {
    final newName = target.newDepartmentName?.trim();
    if (newName == null || newName.isEmpty) return;
    names.add(newName);
  }

  for (final plan in plans) {
    plan.employeeBatch.transfers.values.forEach(collect);
    plan.sharedBatch.phoneTransfers.values.forEach(collect);
    plan.sharedBatch.equipmentTransfers.values.forEach(collect);
    for (final left in plan.leftBehind) {
      left.phoneBatch.phoneTransfers.values.forEach(collect);
      left.equipmentBatch.equipmentTransfers.values.forEach(collect);
    }
    for (final deleted in plan.deletedEmployees) {
      deleted.phoneBatch.phoneTransfers.values.forEach(collect);
      deleted.phoneBatch.equipmentTransfers.values.forEach(collect);
      deleted.equipmentBatch.phoneTransfers.values.forEach(collect);
      deleted.equipmentBatch.equipmentTransfers.values.forEach(collect);
    }
  }
  return names;
}

/// Η ίδια η εγγραφή απέτυχε, οπότε καμία αλλαγή δεν έγινε (μία συναλλαγή).
///
/// Ξεχωρίζει από τα υπόλοιπα σφάλματα της [executeDepartmentDeletion]: μόνο
/// γι' αυτό η οθόνη μπορεί να πει με βεβαιότητα «καμία αλλαγή δεν έγινε».
class DepartmentDeletionApplyFailure implements Exception {
  const DepartmentDeletionApplyFailure(this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;

  @override
  String toString() => '$error';
}

/// Εκτελεί τη διαγραφή τμημάτων και επιστρέφει το σημείωμα αναίρεσης.
///
/// Τα τρία βήματα ανήκουν μαζί: ποια από τα ζητούμενα νέα τμήματα δεν
/// υπήρχαν (κρίνεται **πριν** την εγγραφή), η ίδια η εγγραφή, και η αναίρεση
/// που σβήνει μόνο όσα πραγματικά δημιουργήθηκαν. Ίδιο σχήμα με τη διαγραφή
/// υπαλλήλων, που επιστρέφει κι αυτή την αναίρεση έτοιμη.
///
/// Αποτυχία της εγγραφής φτάνει ως [DepartmentDeletionApplyFailure].
Future<DepartmentDeletionUndoRecord> executeDepartmentDeletion(
  Database db,
  List<DepartmentDeletionPlan> plans,
) async {
  final departmentsRepo = DepartmentRepository(db);
  final namesTrulyCreated = <String>[];
  for (final name in requestedNewDepartmentNames(plans)) {
    final existingId = await departmentsRepo.findActiveDepartmentIdByName(name);
    if (existingId == null) namesTrulyCreated.add(name);
  }

  final DepartmentDeletionOutcome outcome;
  try {
    outcome = await applyDepartmentDeletionPlansAtomic(db, plans);
  } catch (error, stack) {
    throw DepartmentDeletionApplyFailure(error, stack);
  }

  final createdDepartmentIds = <int>[];
  for (final name in namesTrulyCreated) {
    final id = await departmentsRepo.findActiveDepartmentIdByName(name);
    if (id != null) createdDepartmentIds.add(id);
  }

  return buildDepartmentDeletionUndoRecord(
    db,
    plans: plans,
    outcome: outcome,
    createdDepartmentIds: createdDepartmentIds,
  );
}

/// Πού πήγαν τα στοιχεία των διαγραμμένων τμημάτων, για το μήνυμα.
///
/// Οι προορισμοί είναι μοναδικοί, με τη σειρά που πρωτοεμφανίζονται. Το
/// [departmentName] δίνει το όνομα ενός υπάρχοντος τμήματος· κενό ή άγνωστο
/// γράφεται «τμήμα».
({
  List<DepartmentTransferTarget> targets,
  bool transferredPhones,
  bool transferredEquipment,
})
summarizeDepartmentDeletionTransfers(
  List<DepartmentDeletionPlan> plans, {
  required String? Function(int departmentId) departmentName,
}) {
  final targets = <String, DepartmentTransferTarget>{};
  var transferredPhones = false;
  var transferredEquipment = false;
  void collect(SharedAssetTransferTarget target) {
    final newName = target.newDepartmentName?.trim();
    if (newName != null && newName.isNotEmpty) {
      targets['new:$newName'] = (name: newName, isNew: true);
    } else if (target.departmentId != null) {
      final name = departmentName(target.departmentId!)?.trim() ?? '';
      targets['id:${target.departmentId}'] = (
        name: name.isEmpty ? 'τμήμα' : name,
        isNew: false,
      );
    }
  }

  for (final plan in plans) {
    plan.employeeBatch.transfers.values.forEach(collect);
    if (plan.sharedBatch.phoneTransfers.isNotEmpty) {
      transferredPhones = true;
      plan.sharedBatch.phoneTransfers.values.forEach(collect);
    }
    if (plan.sharedBatch.equipmentTransfers.isNotEmpty) {
      transferredEquipment = true;
      plan.sharedBatch.equipmentTransfers.values.forEach(collect);
    }
  }
  return (
    targets: targets.values.toList(),
    transferredPhones: transferredPhones,
    transferredEquipment: transferredEquipment,
  );
}
