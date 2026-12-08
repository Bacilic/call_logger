import 'package:flutter/material.dart';

import '../../models/department_model.dart';
import '../../services/department_left_behind_assets.dart';
import 'shared_asset_disconnect_dialog.dart';

/// Ρωτά πού πηγαίνει ό,τι δεν ακολουθεί τους μεταφερόμενους σε εταιρεία ή
/// εξωτερική μονάδα, με την **ίδια** ερώτηση που κάνει η διαγραφή τμήματος
/// για τα πράγματα ενός υπαλλήλου που διαγράφεται: μεταφορά σε τμήμα ή
/// διαγραφή — το «μένει στο τμήμα» δεν υπάρχει, γιατί το τμήμα διαγράφεται.
///
/// Επιστρέφει `null` όταν ο χρήστης διέκοψε· κενή λίστα όταν δεν υπήρχε
/// τίποτα να ρωτηθεί. Ό,τι το κρατά και άλλος δεν ρωτιέται: περνά στο
/// αποτέλεσμα ως απλή αποσύνδεση.
///
/// Την κάνει και η «Ανάθεση σε τμήμα» του Ελέγχου ακεραιότητας, όπου τμήμα-
/// αφετηρία δεν υπάρχει (ή είναι άκυρο) — γι' αυτό η πηγή είναι προαιρετική.
/// Πού μπορεί να πάει ένα εσωτερικό το κρίνει ο ίδιος ο επιλογέας μεταφοράς.
/// [userNames]: υπάλληλος → όνομα, για το κείμενο.
Future<List<DepartmentEmployeeLeftBehind>?> askDepartmentLeftBehind(
  BuildContext context, {
  required List<LeftBehindCandidate> candidates,
  required int? sourceDepartmentId,
  required String? sourceDepartmentName,
  required List<DepartmentModel> availableDepartments,
  required List<String> blockedDepartmentNames,
  Map<int, String> userNames = const {},
  AssetDisconnectSession? session,
}) async {
  final result = <DepartmentEmployeeLeftBehind>[];
  for (final candidate in candidates) {
    var phoneBatch = const SharedAssetDisconnectBatchResult();
    if (candidate.askPhones.isNotEmpty) {
      if (!context.mounted) return null;
      final answer = await showSharedAssetDisconnectFlow(
        context: context,
        sourceDepartmentId: sourceDepartmentId,
        sourceDepartmentName: sourceDepartmentName,
        phones: candidate.askPhones,
        availableDepartments: availableDepartments,
        blockedDepartmentNames: blockedDepartmentNames,
        mode: SharedAssetDisconnectMode.personalPhone,
        personalPhoneUserDisplayName: userNames[candidate.userId],
        allowKeepInDepartment: false,
        session: session,
      );
      if (answer == null) return null;
      phoneBatch = answer;
    }

    var equipmentBatch = const SharedAssetDisconnectBatchResult();
    if (candidate.askEquipmentCodes.isNotEmpty) {
      if (!context.mounted) return null;
      final answer = await showSharedAssetDisconnectFlow(
        context: context,
        sourceDepartmentId: sourceDepartmentId,
        sourceDepartmentName: sourceDepartmentName,
        equipmentCodes: candidate.askEquipmentCodes,
        availableDepartments: availableDepartments,
        blockedDepartmentNames: blockedDepartmentNames,
        mode: SharedAssetDisconnectMode.personalEquipment,
        personalPhoneUserDisplayName: userNames[candidate.userId],
        allowKeepInDepartment: false,
        session: session,
      );
      if (answer == null) return null;
      equipmentBatch = answer;
    }

    result.add(
      DepartmentEmployeeLeftBehind(
        userId: candidate.userId,
        phoneBatch: phoneBatch,
        equipmentBatch: equipmentBatch,
        unlinkOnlyPhones: candidate.unlinkOnlyPhones,
        unlinkOnlyEquipmentCodes: candidate.unlinkOnlyEquipmentCodes,
      ),
    );
  }
  return result;
}
