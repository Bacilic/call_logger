import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/directory/equipment_department_policy.dart';
import '../../../core/directory/phone_department_policy.dart';
import '../../../core/services/lookup_service.dart';
import '../../directory/models/catalog_validation_rules.dart';
import '../../directory/models/department_kind.dart';
import '../../directory/services/phone_transfer_split.dart';
import '../../directory/screens/widgets/asset_fate_on_department_change.dart';
import '../../directory/screens/widgets/user_phone_department_conflict_dialog.dart';
import '../../directory/services/bulk_user_actions.dart';
import '../../directory/providers/catalog_validation_provider.dart';
import '../models/equipment_model.dart';
import '../models/user_model.dart';
import '../screens/widgets/equipment_owner_move_dialog.dart';
import 'lookup_provider.dart';

/// Η απάντηση στην ερώτηση σύγκρουσης τηλεφώνου του «+».
///
/// Δύο διαφορετικές απαντήσεις «χωρίς τηλέφωνο», που δεν επιτρέπεται να
/// μπερδευτούν:
/// - `phone == null` — ο χρήστης διάλεξε ρητά να μείνει το τηλέφωνο εκεί που
///   είναι· η υπόλοιπη καταχώρηση συνεχίζει.
/// - `cancelled` — «Ακύρωση» ή καμία οθόνη για να ρωτηθεί· ο καλών δεν
///   γράφει **τίποτα**.
///
/// `keptOffInternalPhone`: εσωτερικό του νοσοκομείου που δεν συνδέθηκε επειδή
/// ο καλών είναι σε εταιρεία ή εξωτερική μονάδα — για να αναγγελθεί.
typedef PhoneAssociationAnswer = ({
  bool cancelled,
  String? phone,
  UserPhoneConflictBatchResult? resolutions,
  String? keptOffInternalPhone,
});

/// Η απάντηση στην ερώτηση «Εξοπλισμός άλλου τμήματος — να μεταφερθεί;».
typedef EquipmentMoveAnswer = ({
  bool cancelled,
  int? equipmentId,
  List<UserModel> ownersToRelease,
});

/// Τι απογίνονται όσα κουβαλά ο καλών όταν αλλάζει τμήμα: τι μένει πίσω, και
/// ποια κοινά τηλέφωνα και μηχανήματα τον ακολουθούν φεύγοντας από τους
/// άλλους κατόχους.
typedef AssetsOnDepartmentChange = ({
  Set<String> phones,
  Set<String> phonesLeftWithCoOwners,
  Set<String> phonesTakenFromCoOwners,
  List<EquipmentModel> equipment,
  List<EquipmentModel> takenFromCoOwners,
});

/// Οι ερωτήσεις του «+» — **καμία εγγραφή**.
///
/// Κάθε ερώτηση επιστρέφει μόνο την απάντηση· την εφαρμόζουν οι ροές του
/// καλούντα, αφού έχουν απαντηθεί όλες. Έτσι η «Ακύρωση» σε οποιαδήποτε
/// αφήνει τη βάση ανέγγιχτη.
class AssociationQuestions {
  AssociationQuestions(this.ref);

  final Ref ref;

  /// Ρωτά για τη σύγκρουση τηλεφώνου, αν υπάρχει — **χωρίς να γράψει τίποτα**.
  /// Η απάντηση εφαρμόζεται από τον καλούντα, αφού έχουν γίνει όλες οι
  /// ερωτήσεις του «+».
  ///
  /// [targetIsNewDepartment]: το τμήμα του υπαλλήλου θα δημιουργηθεί μετά την
  /// ερώτηση — η μεταφορά του τηλεφώνου εκεί προσφέρεται κανονικά.
  ///
  /// [destinationIsNewDepartment]: ο καλών μετακινείται σε τμήμα που δεν έχει
  /// ακόμη id, ενώ το [targetDepartmentId] δείχνει το σημερινό του. Το νέο
  /// τμήμα είναι του νοσοκομείου, άρα δέχεται εσωτερικά.
  ///
  /// **Πρώτα ο κανόνας του εσωτερικού** (απόφαση 12/12/2026): τετραψήφιο του
  /// κέντρου μας δεν συνδέεται με καλούντα εταιρείας ή εξωτερικής μονάδας —
  /// χωρίς ερώτηση, ούτε όταν ανήκει ήδη σε κλινική. Ζει εδώ, ώστε καμία από
  /// τις ροές του «+» να μην μπορεί να τον ξεχάσει.
  Future<PhoneAssociationAnswer> askPhoneAssociation({
    required BuildContext? context,
    required String phone,
    required int? targetDepartmentId,
    required int? editingUserId,
    required String userDisplayName,
    required String targetDepartmentName,
    bool targetIsNewDepartment = false,
    bool destinationIsNewDepartment = false,
  }) async {
    final trimmed = phone.trim();
    if (trimmed.isEmpty) {
      return _phoneAnswer(phone: null);
    }

    if (!_destinationAcceptsPhone(
      phone: trimmed,
      targetDepartmentId: targetDepartmentId,
      destinationIsNew: targetIsNewDepartment || destinationIsNewDepartment,
    )) {
      return _phoneAnswer(phone: null, keptOffInternalPhone: trimmed);
    }

    final conflicts = PhoneDepartmentPolicy.findConflictsForUserAssignment(
      phones: [trimmed],
      targetDepartmentId: targetDepartmentId,
      editingUserId: editingUserId,
    );
    if (conflicts.isEmpty) {
      return _phoneAnswer(phone: trimmed);
    }

    if (context == null || !context.mounted) {
      return (
        cancelled: true,
        phone: null,
        resolutions: null,
        keptOffInternalPhone: null,
      );
    }

    final result = await showUserPhoneDepartmentConflictDialog(
      context,
      conflicts: conflicts,
      userDisplayName: userDisplayName,
      targetDepartmentName: targetDepartmentName,
      targetDepartmentId: targetDepartmentId,
      targetIsNewDepartment: targetIsNewDepartment,
    );
    if (result == null) {
      return (
        cancelled: true,
        phone: null,
        resolutions: null,
        keptOffInternalPhone: null,
      );
    }

    // «Μένει στο τμήμα του» σημαίνει ότι δεν συνδέεται με τον καλούντα — αλλιώς
    // η επιλογή θα ζητιόταν και θα αγνοούνταν.
    if (result.detaches(trimmed)) {
      return _phoneAnswer(phone: null);
    }
    return _phoneAnswer(phone: trimmed, resolutions: result);
  }

  /// Απάντηση που **δεν** ακυρώνει το «+».
  static PhoneAssociationAnswer _phoneAnswer({
    required String? phone,
    UserPhoneConflictBatchResult? resolutions,
    String? keptOffInternalPhone,
  }) => (
    cancelled: false,
    phone: phone,
    resolutions: resolutions,
    keptOffInternalPhone: keptOffInternalPhone,
  );

  /// Δέχεται το τμήμα όπου καταλήγει ο καλών αυτόν τον αριθμό; Άγνωστο ή
  /// νεοσύστατο τμήμα διαβάζεται ως νοσοκομείο — η ίδια παραδοχή με την
  /// αλλαγή τμήματος.
  bool _destinationAcceptsPhone({
    required String phone,
    required int? targetDepartmentId,
    required bool destinationIsNew,
  }) {
    if (destinationIsNew) return true;
    final lookup = ref.read(lookupServiceProvider).value?.service;
    final kind =
        lookup?.departmentKindById(targetDepartmentId) ??
        DepartmentKind.hospital;
    return departmentKindAcceptsPhones(
      kind: kind,
      phones: [phone],
      rules:
          ref.read(catalogValidationRulesProvider).value ??
          const CatalogValidationRules(),
    );
  }

  /// Εξοπλισμός που ανήκει σε υπάλληλο **άλλου** τμήματος: ρητή ερώτηση πριν
  /// γραφτεί οτιδήποτε — για υπάρχοντα **και** για νέο καλούντα.
  ///
  /// `cancelled` = δεν απαντήθηκε «Ναι, μεταφορά» (ή δεν υπάρχει οθόνη για να
  /// ρωτηθεί): ο καλών δεν γράφει **τίποτα**. Με «Ναι» επιστρέφονται οι
  /// κάτοχοι που θα αφαιρεθούν μετά τη σύνδεση με τον νέο κάτοχο.
  ///
  /// [newOwnerId] είναι `null` για νέο καλούντα· [targetDepartmentId] `null`
  /// για νέο ή κενό τμήμα (τότε κάθε κάτοχος με τμήμα είναι ξένος).
  Future<EquipmentMoveAnswer> askEquipmentMove({
    required BuildContext? context,
    required LookupService? lookup,
    required String equipmentCode,
    required int? newOwnerId,
    required int? targetDepartmentId,
    required String newOwnerName,
  }) async {
    const nothingToMove = (
      cancelled: false,
      equipmentId: null,
      ownersToRelease: <UserModel>[],
    );
    final code = equipmentCode.trim();
    if (lookup == null || code.isEmpty) return nothingToMove;
    final equipmentId = lookup.findEquipmentByCode(code)?.id;
    if (equipmentId == null) return nothingToMove;
    final foreignOwners = equipmentOwnersInOtherDepartments(
      owners: lookup.findUsersForEquipment(equipmentId),
      newOwnerId: newOwnerId,
      targetDepartmentId: targetDepartmentId,
    );
    if (foreignOwners.isEmpty) return nothingToMove;

    final approved = (context == null || !context.mounted)
        ? null
        : await showEquipmentOwnerMoveDialog(
            context: context,
            equipmentCode: code,
            currentOwnerLabels: [
              for (final owner in foreignOwners) _ownerLabel(owner, lookup),
            ],
            newOwnerName: newOwnerName,
          );
    if (approved != true) {
      return (
        cancelled: true,
        equipmentId: null,
        ownersToRelease: const <UserModel>[],
      );
    }
    return (
      cancelled: false,
      equipmentId: equipmentId,
      ownersToRelease: foreignOwners,
    );
  }

  /// Ρωτά τι απογίνονται τηλέφωνα και εξοπλισμός όταν ο καλών αλλάζει τμήμα.
  ///
  /// Επιστρέφει τι μένει πίσω, και ποια κοινά μηχανήματα ακολουθούν
  /// παίρνοντάς τα από τους υπόλοιπους κατόχους· `null` σημαίνει «ο χρήστης
  /// ακύρωσε» και τότε το τμήμα δεν αλλάζει καθόλου.
  ///
  /// Χωρίς παλιό τμήμα η πρώτη ανάθεση σε τμήμα του νοσοκομείου περνά
  /// αθόρυβα, όπως και πριν. Σε εταιρεία ή εξωτερική μονάδα όμως ρωτά όπως η
  /// καρτέλα υπαλλήλου: ένα εσωτερικό του κέντρου μας δεν ακολουθεί έξω από
  /// το νοσοκομείο, είτε υπήρχε παλιό τμήμα είτε όχι.
  Future<AssetsOnDepartmentChange?> confirmAssetsOnDepartmentChange({
    required BuildContext? context,
    required UserModel caller,

    /// Πού πάει ο υπάλληλος — το Είδος του προορισμού κρίνει αν ο εξοπλισμός
    /// επιτρέπεται να τον ακολουθήσει.
    required int? targetDepartmentId,

    /// Το όνομα του προορισμού όταν ο κατάλογος δεν τον ξέρει ακόμη: το
    /// κείμενο του πεδίου τμήματος της φόρμας.
    required String fallbackTargetDepartmentName,
  }) async {
    final userId = caller.id;
    final oldDepartmentId = caller.departmentId;
    const nothingStays = (
      phones: <String>{},
      phonesLeftWithCoOwners: <String>{},
      phonesTakenFromCoOwners: <String>{},
      equipment: <EquipmentModel>[],
      takenFromCoOwners: <EquipmentModel>[],
    );
    if (userId == null) return nothingStays;

    final lookup = ref.read(lookupServiceProvider).value?.service;
    // Άγνωστο ή νεοσύστατο τμήμα διαβάζεται ως νοσοκομείο — η ίδια παραδοχή
    // με τη μαζική μεταφορά και τη φόρμα υπαλλήλου.
    final targetKind =
        (targetDepartmentId == null
            ? null
            : lookup?.departmentKindById(targetDepartmentId)) ??
        DepartmentKind.hospital;
    if (oldDepartmentId == null && targetKind.canHoldHospitalInternalPhone) {
      return nothingStays;
    }

    final carriedPhones = caller.phones
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    final carriedEquipment =
        lookup?.findEquipmentsForUser(userId) ?? const <EquipmentModel>[];
    if (carriedPhones.isEmpty && carriedEquipment.isEmpty) return nothingStays;
    final userName = bulkUserDisplayName(caller);
    // Τα εσωτερικά του κέντρου μας δεν ακολουθούν έξω από το νοσοκομείο — ό,τι
    // κι αν απαντηθεί, και ακόμη κι αν δεν υπάρχει οθόνη να ρωτήσει.
    final split = splitPhonesForDepartmentChange(
      phones: carriedPhones,
      targetKind: targetKind,
      rules:
          ref.read(catalogValidationRulesProvider).value ??
          const CatalogValidationRules(),
    );
    // Ο κανόνας του εξοπλισμού τρέχει πριν από κάθε ερώτηση: ξεχωρίζει τα
    // κοινά μηχανήματα, για τα οποία ρωτιέται η τύχη του ίδιου του μηχανήματος.
    final equipmentPlan = planEquipmentStayBehind(
      equipment: carriedEquipment,
      userName: userName,
      oldDepartmentId: oldDepartmentId,
      editingUserId: userId,
      lookup: LookupService.instance,
    );
    // Χωρίς οθόνη δεν υπάρχει ποιον να ρωτήσουμε. Συνειδητή επιλογή: η αλλαγή
    // τμήματος προχωρά με τις προεπιλογές αντί να χαθεί η πρόθεση του χρήστη
    // επειδή έκλεισε η κλήση στο ενδιάμεσο — όλα ακολουθούν, εκτός από τα
    // κοινά τηλέφωνα και μηχανήματα, που συνήθως μένουν στο τμήμα τους, και
    // τα εσωτερικά που δεν επιτρέπεται να ακολουθήσουν.
    if (context == null || !context.mounted) {
      final sharedPhones = planPhoneStayBehind(
        phones: split.negotiable,
        userName: userName,
        oldDepartmentId: oldDepartmentId,
        editingUserId: userId,
        lookup: LookupService.instance,
      ).shared;
      return (
        phones: {...split.forcedToStay},
        phonesLeftWithCoOwners: {for (final s in sharedPhones) s.phone},
        phonesTakenFromCoOwners: const <String>{},
        equipment: [for (final s in equipmentPlan.shared) s.equipment],
        takenFromCoOwners: const <EquipmentModel>[],
      );
    }

    final sourceDepartmentName = lookup?.departments
        .where((d) => d.id == oldDepartmentId)
        .firstOrNull
        ?.name
        .trim();

    final targetDepartmentName =
        (targetDepartmentId == null
            ? null
            : lookup?.departmentIdToName[targetDepartmentId]) ??
        fallbackTargetDepartmentName;

    PhoneDepartmentChangeAnswer phoneAnswer = (
      staying: const <String>{},
      leftWithCoOwners: const <String>{},
      takenFromCoOwners: const <String>{},
    );
    if (carriedPhones.isNotEmpty) {
      // Ο κανόνας τρέχει ΠΡΙΝ την ερώτηση, ώστε ο λόγος που ένας αριθμός δεν
      // μπορεί να μείνει πίσω να ειπωθεί όσο ο χρήστης ακόμη αποφασίζει.
      final plan = planPhoneStayBehind(
        phones: split.negotiable,
        userName: userName,
        oldDepartmentId: oldDepartmentId,
        editingUserId: userId,
        lookup: LookupService.instance,
      );
      // Ίδιες ερωτήσεις, ίδια σειρά με την καρτέλα υπαλλήλου.
      final answer = await askPhonesOnDepartmentChange(
        context,
        split: split,
        plan: plan,
        targetKind: targetKind,
        userDisplayName: userName,
        sourceDepartmentName: sourceDepartmentName,
        targetDepartmentName: targetDepartmentName,
      );
      if (answer == null) return null;
      phoneAnswer = answer;
    }

    // Ανάμεσα στις ερωτήσεις μεσολάβησε διάλογος: η οθόνη μπορεί να έχει
    // φύγει, οπότε ο φρουρός ξαναμπαίνει πριν από τις επόμενες.
    if (carriedEquipment.isEmpty || !context.mounted) {
      return (
        phones: phoneAnswer.staying,
        phonesLeftWithCoOwners: phoneAnswer.leftWithCoOwners,
        phonesTakenFromCoOwners: phoneAnswer.takenFromCoOwners,
        equipment: const <EquipmentModel>[],
        takenFromCoOwners: const <EquipmentModel>[],
      );
    }
    // Ίδιες ερωτήσεις, ίδια σειρά με την καρτέλα υπαλλήλου.
    final equipmentAnswer = await askEquipmentOnDepartmentChange(
      context,
      plan: equipmentPlan,
      targetKind: targetKind,
      userDisplayName: userName,
      sourceDepartmentName: sourceDepartmentName,
      targetDepartmentName: targetDepartmentName,
    );
    if (equipmentAnswer == null) return null;
    return (
      phones: phoneAnswer.staying,
      phonesLeftWithCoOwners: phoneAnswer.leftWithCoOwners,
      phonesTakenFromCoOwners: phoneAnswer.takenFromCoOwners,
      equipment: equipmentAnswer.staying,
      takenFromCoOwners: equipmentAnswer.takenFromCoOwners,
    );
  }
}

/// «Ελένη Πλακογιάννη (Βιοϊατρική)» — το τμήμα είναι ο λόγος της ερώτησης.
String _ownerLabel(UserModel owner, LookupService lookup) {
  final name = (owner.name ?? '').trim();
  final department =
      (owner.departmentName ??
              lookup.departmentIdToName[owner.departmentId] ??
              '')
          .trim();
  return department.isEmpty ? name : '$name ($department)';
}
