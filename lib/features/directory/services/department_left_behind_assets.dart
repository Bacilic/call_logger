import '../../../core/database/department_repository.dart';
import '../../../core/database/equipment_repository.dart';
import '../../../core/database/phone_repository.dart';
import '../../../core/database/sqlite_types.dart';
import '../../../core/database/user_repository.dart';
import '../../../core/services/lookup_service.dart';
import '../models/catalog_validation_rules.dart';
import '../screens/widgets/shared_asset_disconnect_dialog.dart';
import 'user_deletion_undo_record.dart' show PhoneDeptAdd;

/// Ό,τι **δεν ακολουθεί** έναν υπάλληλο που μεταφέρεται, μαζί με τη διαγραφή
/// του τμήματός του, σε τμήμα άλλου Είδους.
///
/// Ο κανόνας είναι ο ίδιος με τη μετακίνηση από τη φόρμα και τη μαζική
/// μεταφορά: **ό,τι ανήκει στο νοσοκομείο δεν ακολουθεί άνθρωπο που φεύγει
/// από το νοσοκομείο.** Η εταιρεία δεν κρατά ούτε μηχανήματα ούτε εσωτερικά·
/// η εξωτερική μονάδα κρατά μηχανήματα, ποτέ εσωτερικό.
///
/// Η διαφορά από τις αδελφές ροές: εδώ το παλιό τμήμα **διαγράφεται**, άρα
/// δεν υπάρχει «μένει πίσω». Ό,τι δεν το κρατά κανείς άλλος ρωτιέται — πού
/// πάει ή αν διαγράφεται — με την ίδια ερώτηση που κάνει η διαγραφή
/// υπαλλήλου μαζί με το τμήμα του. Ό,τι το κρατά και άλλος απλώς φεύγει από
/// τον μεταφερόμενο.
class DepartmentEmployeeLeftBehind {
  const DepartmentEmployeeLeftBehind({
    required this.userId,
    this.phoneBatch = const SharedAssetDisconnectBatchResult(),
    this.equipmentBatch = const SharedAssetDisconnectBatchResult(),
    this.unlinkOnlyPhones = const [],
    this.unlinkOnlyEquipmentCodes = const [],
  });

  final int userId;

  /// Οι απαντήσεις για τα εσωτερικά που δεν κρατά κανείς άλλος.
  final SharedAssetDisconnectBatchResult phoneBatch;

  /// Οι απαντήσεις για τα μηχανήματα που δεν κρατά κανείς άλλος.
  final SharedAssetDisconnectBatchResult equipmentBatch;

  /// Εσωτερικά που τα κρατά και άλλος: φεύγουν μόνο από τον μεταφερόμενο.
  final List<String> unlinkOnlyPhones;

  /// Μηχανήματα που τα κρατά και άλλος: φεύγουν μόνο από τον μεταφερόμενο.
  final List<String> unlinkOnlyEquipmentCodes;

  /// Κάθε τηλέφωνο που φεύγει από τον μεταφερόμενο.
  Set<String> get phonesLeaving => {
    ...phoneBatch.phoneTransfers.keys,
    ...phoneBatch.phonesToDelete,
    ...unlinkOnlyPhones,
  };

  /// Κάθε μηχάνημα που φεύγει από τον μεταφερόμενο.
  Set<String> get equipmentLeaving => {
    ...equipmentBatch.equipmentTransfers.keys,
    ...equipmentBatch.equipmentToDelete,
    ...unlinkOnlyEquipmentCodes,
  };

  bool get isEmpty => phonesLeaving.isEmpty && equipmentLeaving.isEmpty;
}

/// Τι πρέπει να ρωτηθεί και τι απλώς αποσυνδέεται, για έναν μεταφερόμενο.
class LeftBehindCandidate {
  const LeftBehindCandidate({
    required this.userId,
    this.askPhones = const [],
    this.askEquipmentCodes = const [],
    this.unlinkOnlyPhones = const [],
    this.unlinkOnlyEquipmentCodes = const [],
  });

  final int userId;
  final List<String> askPhones;
  final List<String> askEquipmentCodes;
  final List<String> unlinkOnlyPhones;
  final List<String> unlinkOnlyEquipmentCodes;

  bool get asksAnything => askPhones.isNotEmpty || askEquipmentCodes.isNotEmpty;

  bool get isEmpty =>
      !asksAnything &&
      unlinkOnlyPhones.isEmpty &&
      unlinkOnlyEquipmentCodes.isEmpty;
}

/// Βρίσκει, για κάθε μεταφερόμενο, ό,τι δεν μπορεί να τον ακολουθήσει.
///
/// Καθαρή κρίση πάνω στον κατάλογο της μνήμης· καμία εγγραφή.
///
/// - [transfers]: υπάλληλος → προορισμός, όπως τον διάλεξε ο χρήστης. Νέο
///   τμήμα (χωρίς id) είναι τμήμα του νοσοκομείου: κρατά τα πάντα.
/// - [deletedUserIds]: όσοι διαγράφονται — δεν μετρούν ως «άλλος κάτοχος».
/// - [deletingDepartmentIds]: τμήματα που διαγράφονται — ένα εσωτερικό που
///   ανήκει σε αυτά δεν «μένει» πουθενά.
List<LeftBehindCandidate> findLeftBehindAssets({
  required Map<int, SharedAssetTransferTarget> transfers,
  required Set<int> deletedUserIds,
  required Set<int> deletingDepartmentIds,
  required LookupService lookup,
  required CatalogValidationRules rules,
}) {
  final kindByUser = {
    for (final entry in transfers.entries)
      entry.key: lookup.departmentKindById(entry.value.departmentId),
  };

  // Ποιος ΔΕΝ μένει κάτοχος ενός πράγματος, για κάθε είδος πράγματος.
  bool leavesPhone(int userId) =>
      deletedUserIds.contains(userId) ||
      (kindByUser[userId] != null &&
          !kindByUser[userId]!.canHoldHospitalInternalPhone);
  bool leavesEquipment(int userId) =>
      deletedUserIds.contains(userId) ||
      (kindByUser[userId] != null && !kindByUser[userId]!.canOwnEquipment);

  final result = <LeftBehindCandidate>[];
  for (final entry in transfers.entries) {
    final userId = entry.key;
    final kind = kindByUser[userId]!;
    if (kind.canOwnEquipment && kind.canHoldHospitalInternalPhone) continue;

    final askPhones = <String>[];
    final unlinkPhones = <String>[];
    if (!kind.canHoldHospitalInternalPhone) {
      final user = lookup.findUserById(userId);
      for (final raw in user?.phones ?? const <String>[]) {
        final phone = raw.trim();
        if (phone.isEmpty || !rules.looksLikeHospitalInternalPhone(phone)) {
          continue;
        }
        final otherHolders = [
          for (final u in lookup.findUsersByPhone(phone))
            if (u.id != null && u.id != userId && !leavesPhone(u.id!)) u.id!,
        ];
        final department = lookup.getDepartmentByPhone(phone);
        final keptByDepartment =
            department?.id != null &&
            !deletingDepartmentIds.contains(department!.id);
        if (otherHolders.isEmpty && !keptByDepartment) {
          askPhones.add(phone);
        } else {
          unlinkPhones.add(phone);
        }
      }
    }

    final askEquipment = <String>[];
    final unlinkEquipment = <String>[];
    if (!kind.canOwnEquipment) {
      for (final e in lookup.findEquipmentsForUser(userId)) {
        final code = e.code?.trim() ?? '';
        if (code.isEmpty || e.id == null) continue;
        final otherOwners = [
          for (final u in lookup.findUsersForEquipment(e.id!))
            if (u.id != null && u.id != userId && !leavesEquipment(u.id!))
              u.id!,
        ];
        // Μηχάνημα του τμήματος που διαγράφεται: την τύχη του τη ρωτά ήδη η
        // ερώτηση για τον εξοπλισμό του τμήματος — δεύτερη ερώτηση εδώ θα
        // ζητούσε το ίδιο μηχάνημα δύο φορές. Αρκεί να φύγει από τον άνθρωπο.
        final askedWithDepartment =
            e.departmentId != null &&
            deletingDepartmentIds.contains(e.departmentId);
        if (otherOwners.isEmpty && !askedWithDepartment) {
          askEquipment.add(code);
        } else {
          unlinkEquipment.add(code);
        }
      }
    }

    final candidate = LeftBehindCandidate(
      userId: userId,
      askPhones: askPhones,
      askEquipmentCodes: askEquipment,
      unlinkOnlyPhones: unlinkPhones,
      unlinkOnlyEquipmentCodes: unlinkEquipment,
    );
    if (!candidate.isEmpty) result.add(candidate);
  }
  return result;
}

/// Ό,τι χρειάζεται η αναίρεση για να φέρει πίσω τα πράγματα που άφησαν οι
/// μεταφερόμενοι — ακριβώς όπως ήταν.
class DepartmentLeftBehindUndo {
  const DepartmentLeftBehindUndo({
    this.originalUserPhones = const {},
    this.unlinkedEquipment = const [],
    this.phoneDeptAdds = const [],
    this.softDeletedPhoneIds = const [],
    this.equipmentDepartmentsBefore = const {},
    this.softDeletedEquipmentIds = const [],
  });

  static const empty = DepartmentLeftBehindUndo();

  /// Τα τηλέφωνα κάθε μεταφερόμενου πριν φύγουν τα εσωτερικά.
  final Map<int, List<String>> originalUserPhones;

  /// Σύνδεσμοι υπαλλήλου–μηχανήματος που κόπηκαν.
  final List<({int userId, int equipmentId})> unlinkedEquipment;

  /// Εσωτερικά που δόθηκαν σε τμήμα.
  final List<PhoneDeptAdd> phoneDeptAdds;

  final List<int> softDeletedPhoneIds;

  /// Κάθε μηχάνημα που μεταφέρθηκε: το τμήμα του **πριν** και εκείνο όπου
  /// πήγε.
  final Map<String, ({int? before, int to})> equipmentDepartmentsBefore;

  final List<int> softDeletedEquipmentIds;

  bool get isEmpty =>
      originalUserPhones.isEmpty &&
      unlinkedEquipment.isEmpty &&
      phoneDeptAdds.isEmpty &&
      softDeletedPhoneIds.isEmpty &&
      equipmentDepartmentsBefore.isEmpty &&
      softDeletedEquipmentIds.isEmpty;
}

/// Εφαρμόζει ό,τι αφήνουν πίσω οι μεταφερόμενοι, μέσα στο [txn] της
/// διαγραφής τμήματος, και επιστρέφει πώς αναιρείται.
Future<DepartmentLeftBehindUndo> applyDepartmentLeftBehindInTxn(
  DatabaseExecutor txn,
  Database db,
  List<DepartmentEmployeeLeftBehind> leftBehind,
) async {
  final work = [
    for (final l in leftBehind)
      if (!l.isEmpty) l,
  ];
  if (work.isEmpty) return DepartmentLeftBehindUndo.empty;

  final users = UserRepository(db);
  final phones = PhoneRepository(db);
  final equipment = EquipmentRepository(db);
  final departments = DepartmentRepository(db);

  Future<int?> resolveTarget(SharedAssetTransferTarget target) async {
    if (target.departmentId != null) return target.departmentId;
    final name = target.newDepartmentName?.trim();
    if (name == null || name.isEmpty) return null;
    return departments.getOrCreateDepartmentIdByName(name, executor: txn);
  }

  final originalUserPhones = <int, List<String>>{};
  final unlinkedEquipment = <({int userId, int equipmentId})>[];
  final phoneDeptAdds = <PhoneDeptAdd>[];
  final softDeletedPhoneIds = <int>[];
  final equipmentDepartmentsBefore = <String, ({int? before, int to})>{};
  final softDeletedEquipmentIds = <int>[];

  for (final item in work) {
    final phonesLeaving = item.phonesLeaving;
    if (phonesLeaving.isNotEmpty) {
      final before = await users.userPhoneNumbersOrdered(txn, item.userId);
      originalUserPhones[item.userId] = before;
      await users.replaceUserPhones(item.userId, [
        for (final p in before)
          if (!phonesLeaving.contains(p.trim())) p,
      ], executor: txn);
    }
    for (final code in item.equipmentLeaving) {
      final id = await equipment.getEquipmentIdByCode(code, executor: txn);
      if (id == null) continue;
      await equipment.unlinkUserFromEquipment(item.userId, id, executor: txn);
      unlinkedEquipment.add((userId: item.userId, equipmentId: id));
    }

    for (final entry in item.phoneBatch.phoneTransfers.entries) {
      final toId = await resolveTarget(entry.value);
      if (toId == null) continue;
      await phones.addDepartmentDirectPhone(toId, entry.key, executor: txn);
      phoneDeptAdds.add(
        PhoneDeptAdd(departmentId: toId, phoneNumber: entry.key),
      );
    }
    for (final number in item.phoneBatch.phonesToDelete) {
      final id = await phones.getPhoneIdByNumber(number, executor: txn);
      if (id == null) continue;
      await phones.softDeletePhones([id], executor: txn);
      softDeletedPhoneIds.add(id);
    }

    for (final entry in item.equipmentBatch.equipmentTransfers.entries) {
      final toId = await resolveTarget(entry.value);
      if (toId == null) continue;
      equipmentDepartmentsBefore[entry.key] = (
        before: await equipment.getEquipmentDepartmentIdByCode(
          entry.key,
          executor: txn,
        ),
        to: toId,
      );
      await equipment.updateEquipmentDepartment(entry.key, toId, executor: txn);
    }
    for (final code in item.equipmentBatch.equipmentToDelete) {
      final id = await equipment.getEquipmentIdByCode(code, executor: txn);
      if (id == null) continue;
      await equipment.deleteEquipments([id], executor: txn);
      softDeletedEquipmentIds.add(id);
    }
  }

  return DepartmentLeftBehindUndo(
    originalUserPhones: originalUserPhones,
    unlinkedEquipment: unlinkedEquipment,
    phoneDeptAdds: phoneDeptAdds,
    softDeletedPhoneIds: softDeletedPhoneIds,
    equipmentDepartmentsBefore: equipmentDepartmentsBefore,
    softDeletedEquipmentIds: softDeletedEquipmentIds,
  );
}

/// Φέρνει πίσω ό,τι άφησαν οι μεταφερόμενοι — με την αντίστροφη σειρά από
/// την εφαρμογή, μέσα στο [txn] της αναίρεσης τμήματος.
Future<void> undoDepartmentLeftBehindInTxn(
  DatabaseExecutor txn,
  Database db,
  DepartmentLeftBehindUndo undo,
) async {
  if (undo.isEmpty) return;
  final users = UserRepository(db);
  final phones = PhoneRepository(db);
  final equipment = EquipmentRepository(db);

  if (undo.softDeletedEquipmentIds.isNotEmpty) {
    await equipment.restoreEquipments(
      undo.softDeletedEquipmentIds,
      executor: txn,
    );
  }
  for (final entry in undo.equipmentDepartmentsBefore.entries) {
    final before = entry.value.before;
    if (before != null) {
      await equipment.updateEquipmentDepartment(
        entry.key,
        before,
        executor: txn,
      );
    } else {
      await equipment.clearEquipmentSharedDepartment(
        entry.key,
        entry.value.to,
        executor: txn,
      );
    }
  }
  for (final link in undo.unlinkedEquipment) {
    await equipment.linkUserToEquipment(
      link.userId,
      link.equipmentId,
      executor: txn,
    );
  }

  if (undo.softDeletedPhoneIds.isNotEmpty) {
    await phones.restorePhones(undo.softDeletedPhoneIds, executor: txn);
  }
  for (final add in undo.phoneDeptAdds) {
    await phones.removeDepartmentDirectPhone(
      add.departmentId,
      add.phoneNumber,
      executor: txn,
    );
  }
  for (final entry in undo.originalUserPhones.entries) {
    await users.replaceUserPhones(entry.key, entry.value, executor: txn);
  }
}
