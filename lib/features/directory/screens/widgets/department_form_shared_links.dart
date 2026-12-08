import 'package:flutter/material.dart';

import '../../../../core/services/lookup_service.dart';
import '../../models/catalog_validation_rules.dart';
import '../../models/department_kind.dart';
import '../../providers/catalog_validation_provider.dart';
import '../../services/bulk_user_actions.dart' show bulkUserDisplayName;
import '../../services/department_deletion_messages.dart';
import '../../services/phone_transfer_split.dart';
import 'department_form_dialog.dart';
import 'shared_asset_disconnect_dialog.dart';

enum _ConflictResolutionChoice { moveToDepartment, keepCurrentOwnership }

class _SharedConflictItem {
  _SharedConflictItem({
    required this.key,
    required this.value,
    required this.isPhone,
    required this.ownerDetails,
    required this.sourceForMoveText,
    required this.sourceIsPersonal,
  });

  final String key;
  final String value;
  final bool isPhone;
  final String ownerDetails;
  final String sourceForMoveText;

  /// True όταν το [sourceForMoveText] είναι κάτοχος (όνομα + τμήμα), όχι άλλο τμήμα.
  final bool sourceIsPersonal;
}

const TextStyle _kSharedConflictEmphasisStyle = TextStyle(
  fontWeight: FontWeight.bold,
);

Widget _sharedConflictMoveLabel(
  _SharedConflictItem item,
  String targetDepartmentName,
) {
  final removePronoun = item.isPhone ? 'το' : 'τον';
  return Text.rich(
    TextSpan(
      children: [
        TextSpan(text: 'Κάνε $removePronoun '),
        const TextSpan(
          text: 'κοινόχρηστο',
          style: _kSharedConflictEmphasisStyle,
        ),
        TextSpan(text: ' της «$targetDepartmentName» '),
        TextSpan(
          text: '(αφαίρεσέ $removePronoun από «${item.sourceForMoveText}»)',
        ),
      ],
    ),
  );
}

Widget _sharedConflictKeepLabel(_SharedConflictItem item) {
  if (item.sourceIsPersonal) {
    return Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: 'Κράτα το '),
          const TextSpan(
            text: 'προσωπικό',
            style: _kSharedConflictEmphasisStyle,
          ),
          TextSpan(
            text: ' του «${item.sourceForMoveText}» (μην το καταχωρήσεις ως ',
          ),
          const TextSpan(
            text: 'κοινόχρηστο',
            style: _kSharedConflictEmphasisStyle,
          ),
          const TextSpan(text: ' τμήματος)'),
        ],
      ),
    );
  }
  return Text.rich(
    TextSpan(
      children: [
        const TextSpan(text: 'Μην το καταχωρήσεις ως '),
        const TextSpan(
          text: 'κοινόχρηστο',
          style: _kSharedConflictEmphasisStyle,
        ),
        TextSpan(text: ' τμήματος (παραμονή στο «${item.sourceForMoveText}»)'),
      ],
    ),
  );
}

/// Κοινόχρηστα τηλέφωνα/εξοπλισμοί της φόρμας τμήματος: είσοδος με
/// διαχωριστικά, συγκρούσεις χρήσης και επιβεβαιώσεις αφαίρεσης.
///
/// Συνεργάτης του [DepartmentFormDialogState] (Σύνθεση).
class DepartmentFormSharedLinks {
  DepartmentFormSharedLinks(this.host);

  final DepartmentFormDialogState host;

  void onSharedPhoneFocusChanged() {
    if (!host.sharedPhoneInputFocus.hasFocus) {
      commitDelimitedInput(
        controller: host.sharedPhoneInputController,
        target: host.sharedPhones,
        keepLastIncomplete: false,
      );
    }
  }

  void onSharedEquipmentFocusChanged() {
    if (!host.sharedEquipmentInputFocus.hasFocus) {
      commitDelimitedInput(
        controller: host.sharedEquipmentInputController,
        target: host.sharedEquipmentCodes,
        keepLastIncomplete: false,
      );
    }
  }

  void commitDelimitedInput({
    required TextEditingController controller,
    required List<String> target,
    required bool keepLastIncomplete,
  }) {
    if (host.isNormalizingDelimitedInput) return;
    final raw = controller.text;
    if (raw.trim().isEmpty) return;
    final hasDelimiter = raw.contains(',') || raw.contains(RegExp(r'\s'));
    if (!hasDelimiter && keepLastIncomplete) return;

    final endsWithDelimiter = RegExp(r'[,\s]$').hasMatch(raw);
    final pieces = raw
        .split(RegExp(r'[,\s]+'))
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toList();
    if (pieces.isEmpty) return;

    final commitCount = (!keepLastIncomplete || endsWithDelimiter)
        ? pieces.length
        : pieces.length - 1;
    if (commitCount <= 0) return;
    final committed = pieces.take(commitCount);
    final toCommit = identical(target, host.sharedEquipmentCodes)
        ? committed.map(_catalogEquipmentCode)
        : committed;
    final remainder = (keepLastIncomplete && !endsWithDelimiter)
        ? pieces.last
        : '';

    host.isNormalizingDelimitedInput = true;
    final set = target.toSet()..addAll(toCommit);
    target
      ..clear()
      ..addAll(set.toList()..sort((a, b) => a.compareTo(b)));
    controller.text = remainder;
    controller.selection = TextSelection.collapsed(offset: remainder.length);
    host.notifyFormChanged();
    host.isNormalizingDelimitedInput = false;
  }

  List<String> _splitCommaSeparated(String raw) {
    return raw
        .split(',')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toList();
  }

  Future<
    ({
      List<String> acceptedPhones,
      List<String> acceptedEquipmentCodes,
      Set<String> phonesToMoveFromUsers,
      Set<String> equipmentToMoveFromUsers,
    })?
  >
  resolveCrossUsageConflicts(
    int? departmentId,
    String targetDepartmentName,
    List<String> sharedPhones,
    List<String> sharedEquipmentCodes,
  ) async {
    final lookup = LookupService.instance;
    final conflicts = <_SharedConflictItem>[];

    for (final phone in sharedPhones) {
      final usage = lookup.checkPhoneUsage(phone);
      final hasDeptConflict =
          usage.departmentId != null &&
          (departmentId == null || usage.departmentId != departmentId);
      if (usage.hasUserOwners || hasDeptConflict) {
        final owners = lookup.findUsersByPhone(phone);
        final ownerLabels =
            owners
                .map((u) {
                  final full = (u.name ?? '').trim();
                  if (full.isEmpty) return '';
                  final dep = (u.departmentName ?? '').trim();
                  if (dep.isEmpty) return full;
                  return '$full ($dep)';
                })
                .where((v) => v.isNotEmpty)
                .toSet()
                .toList()
              ..sort((a, b) => a.compareTo(b));
        final detailsParts = <String>[];
        if (ownerLabels.isNotEmpty) {
          detailsParts.add('Ονοματεπώνυμο: ${ownerLabels.join(', ')}');
        }
        if (hasDeptConflict) {
          detailsParts.add(
            'Τμήμα: ${usage.departmentName ?? usage.departmentId}',
          );
        }
        final source = hasDeptConflict
            ? (usage.departmentName ?? '${usage.departmentId}')
            : (ownerLabels.isNotEmpty
                  ? ownerLabels.join(', ')
                  : 'άλλη συσχέτιση');
        conflicts.add(
          _SharedConflictItem(
            key: 'phone::$phone',
            value: phone,
            isPhone: true,
            ownerDetails: detailsParts.join(' | '),
            sourceForMoveText: source,
            sourceIsPersonal: !hasDeptConflict && ownerLabels.isNotEmpty,
          ),
        );
      }
    }
    for (final code in sharedEquipmentCodes) {
      final usage = lookup.checkEquipmentUsage(code);
      final hasDeptConflict =
          usage.departmentId != null &&
          (departmentId == null || usage.departmentId != departmentId);
      if (usage.hasUserOwners || hasDeptConflict) {
        final ownerLabels = <String>{};
        final equipmentId = lookup.findEquipmentByCode(code)?.id;
        if (equipmentId != null) {
          for (final u in lookup.findUsersForEquipment(equipmentId)) {
            final full = (u.name ?? '').trim();
            if (full.isEmpty) continue;
            final dep = (u.departmentName ?? '').trim();
            ownerLabels.add(dep.isEmpty ? full : '$full ($dep)');
          }
        }
        final ownerList = ownerLabels.toList()..sort((a, b) => a.compareTo(b));
        final detailsParts = <String>[];
        if (ownerList.isNotEmpty) {
          detailsParts.add('Ονοματεπώνυμο: ${ownerList.join(', ')}');
        }
        if (hasDeptConflict) {
          detailsParts.add(
            'Τμήμα: ${usage.departmentName ?? usage.departmentId}',
          );
        }
        final source = hasDeptConflict
            ? (usage.departmentName ?? '${usage.departmentId}')
            : (ownerList.isNotEmpty ? ownerList.join(', ') : 'άλλη συσχέτιση');
        conflicts.add(
          _SharedConflictItem(
            key: 'equipment::$code',
            value: code,
            isPhone: false,
            ownerDetails: detailsParts.join(' | '),
            sourceForMoveText: source,
            sourceIsPersonal: !hasDeptConflict && ownerList.isNotEmpty,
          ),
        );
      }
    }
    if (conflicts.isEmpty) {
      return (
        acceptedPhones: sharedPhones,
        acceptedEquipmentCodes: sharedEquipmentCodes,
        phonesToMoveFromUsers: <String>{},
        equipmentToMoveFromUsers: <String>{},
      );
    }

    final decisions = <String, _ConflictResolutionChoice>{};
    final result = await showDialog<Map<String, _ConflictResolutionChoice>>(
      context: host.context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final allResolved = decisions.length == conflicts.length;
          final desiredHeight = (conflicts.length * 132.0)
              .clamp(220.0, 520.0)
              .toDouble();
          return AlertDialog(
            title: const Text('Εκκρεμή τηλέφωνα / εξοπλισμοί'),
            content: SizedBox(
              width: 680,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: desiredHeight),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Για κάθε στοιχείο επίλεξε αν θα μεταφερθεί στο τμήμα ή αν θα παραμείνει στην τωρινή του συσχέτιση.',
                      ),
                      const SizedBox(height: 10),
                      for (final item in conflicts) ...[
                        Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${item.isPhone ? 'Τηλέφωνο' : 'Εξοπλισμός'}: ${item.value}',
                                  style: Theme.of(host.context)
                                      .textTheme
                                      .titleSmall,
                                ),
                                const SizedBox(height: 4),
                                Text(item.ownerDetails),
                                RadioGroup<_ConflictResolutionChoice>(
                                  groupValue: decisions[item.key],
                                  onChanged: (v) {
                                    if (v == null) return;
                                    setDialogState(() {
                                      decisions[item.key] = v;
                                    });
                                  },
                                  child: Column(
                                    children: [
                                      RadioListTile<_ConflictResolutionChoice>(
                                        dense: true,
                                        value: _ConflictResolutionChoice
                                            .moveToDepartment,
                                        title: _sharedConflictMoveLabel(
                                          item,
                                          targetDepartmentName,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      RadioListTile<_ConflictResolutionChoice>(
                                        dense: true,
                                        value: _ConflictResolutionChoice
                                            .keepCurrentOwnership,
                                        title: _sharedConflictKeepLabel(item),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(null),
                child: const Text('Άκυρο'),
              ),
              FilledButton(
                onPressed: allResolved
                    ? () => Navigator.of(ctx).pop(
                        Map<String, _ConflictResolutionChoice>.from(decisions),
                      )
                    : null,
                child: const Text('Επιβεβαίωση'),
              ),
            ],
          );
        },
      ),
    );

    if (result == null) return null;
    final conflictKeys = {for (final item in conflicts) item.key};
    final acceptedPhones = <String>[];
    final acceptedEquipment = <String>[];
    final phonesToMoveFromUsers = <String>{};
    final equipmentToMoveFromUsers = <String>{};
    for (final phone in sharedPhones) {
      final key = 'phone::$phone';
      if (!conflictKeys.contains(key)) {
        acceptedPhones.add(phone);
        continue;
      }
      final decision = result[key];
      if (decision == _ConflictResolutionChoice.moveToDepartment) {
        acceptedPhones.add(phone);
        phonesToMoveFromUsers.add(phone);
      }
    }
    for (final code in sharedEquipmentCodes) {
      final key = 'equipment::$code';
      if (!conflictKeys.contains(key)) {
        acceptedEquipment.add(code);
        continue;
      }
      final decision = result[key];
      if (decision == _ConflictResolutionChoice.moveToDepartment) {
        acceptedEquipment.add(code);
        equipmentToMoveFromUsers.add(code);
      }
    }
    return (
      acceptedPhones: acceptedPhones,
      acceptedEquipmentCodes: acceptedEquipment,
      phonesToMoveFromUsers: phonesToMoveFromUsers,
      equipmentToMoveFromUsers: equipmentToMoveFromUsers,
    );
  }

  Future<
    ({
      List<String> sharedPhones,
      List<String> sharedEquipmentCodes,
      Map<String, SharedAssetTransferTarget> phoneTransfers,
      Map<String, SharedAssetTransferTarget> equipmentTransfers,
      List<String> phonesToDelete,
      List<String> equipmentToDelete,
    })?
  >
  applySharedOnlyRemovalConfirmations({
    required int departmentId,
    required String departmentName,
    required List<String> sharedPhones,
    required List<String> sharedEquipmentCodes,
  }) async {
    final lookup = LookupService.instance;
    var phones = List<String>.from(sharedPhones);
    var equipment = List<String>.from(sharedEquipmentCodes);

    final existingPhones = lookup
        .getDirectPhonesByDepartment(departmentId)
        .toSet();
    final existingEq = lookup
        .getSharedEquipmentCodesByDepartment(departmentId)
        .toSet();
    final sharedOnlyPhonesRemoved =
        existingPhones
            .difference(phones.toSet())
            .where((p) => !lookup.checkPhoneUsage(p).hasUserOwners)
            .toList()
          ..sort();
    final sharedOnlyEqRemoved =
        existingEq
            .difference(equipment.toSet())
            .where((c) => !lookup.checkEquipmentUsage(c).hasUserOwners)
            .toList()
          ..sort();

    if (sharedOnlyPhonesRemoved.isEmpty && sharedOnlyEqRemoved.isEmpty) {
      return (
        sharedPhones: phones,
        sharedEquipmentCodes: equipment,
        phoneTransfers: <String, SharedAssetTransferTarget>{},
        equipmentTransfers: <String, SharedAssetTransferTarget>{},
        phonesToDelete: <String>[],
        equipmentToDelete: <String>[],
      );
    }

    if (!host.mounted) return null;

    final otherDepartments = lookup.departments
        .where(
          (d) =>
              d.id != null &&
              d.id != departmentId &&
              !d.isDeleted &&
              d.name.trim().isNotEmpty,
        )
        .toList();

    var phonesToDelete = <String>[];
    var equipmentToDelete = <String>[];
    final phoneTransferTargets = <String, SharedAssetTransferTarget>{};
    final equipmentTransferTargets = <String, SharedAssetTransferTarget>{};

    // Τηλέφωνα και εξοπλισμός είναι γνωστά και τα δύο από τώρα, οπότε ο
    // μετρητής μετρά και τις δύο ερωτήσεις μαζί αντί για «1 από 1» δύο φορές.
    final disconnectSession = AssetDisconnectSession(
      items: <AssetDisconnectItem>[
        for (final phone in sharedOnlyPhonesRemoved)
          AssetDisconnectItem.phone(
            phone,
            departmentId: departmentId,
            departmentName: departmentName,
          ),
        // Ο εξοπλισμός που αφαιρείται δεν «μένει» ποτέ — βλ. τη ροή του πιο κάτω.
        for (final code in sharedOnlyEqRemoved)
          AssetDisconnectItem.equipment(
            code,
            departmentId: departmentId,
            departmentName: departmentName,
            canStay: false,
          ),
      ],
      cancelScopeDescription: departmentFormSaveCancelScopeDescription(
        departmentName,
        kind: host.selectedKind,
      ),
    );

    if (sharedOnlyPhonesRemoved.isNotEmpty) {
      final phoneBatch = await showSharedAssetDisconnectFlow(
        context: host.context,
        sourceDepartmentId: departmentId,
        sourceDepartmentName: departmentName,
        phones: sharedOnlyPhonesRemoved,
        availableDepartments: otherDepartments,
        mode: SharedAssetDisconnectMode.sharedAsset,
        allowKeepInDepartment: true,
        session: disconnectSession,
      );
      if (!host.mounted || phoneBatch == null) return null;
      phones = (phones.toSet()..addAll(phoneBatch.phonesToKeep)).toList()
        ..sort();
      phonesToDelete = phoneBatch.phonesToDelete;
      phoneTransferTargets.addAll(phoneBatch.phoneTransfers);
    }

    if (sharedOnlyEqRemoved.isNotEmpty) {
      // Εξοπλισμός χωρίς κάτοχο: ποτέ «κράτηση» — μόνο μεταφορά ή διαγραφή.
      final equipmentBatch = await showSharedAssetDisconnectFlow(
        context: host.context,
        sourceDepartmentId: departmentId,
        sourceDepartmentName: departmentName,
        equipmentCodes: sharedOnlyEqRemoved,
        availableDepartments: otherDepartments,
        mode: SharedAssetDisconnectMode.sharedAsset,
        allowKeepInDepartment: false,
        session: disconnectSession,
      );
      if (!host.mounted || equipmentBatch == null) return null;
      // Χωρίς keep: δεν επαναφέρουμε κωδικούς στη λίστα κοινόχρηστων.
      equipmentToDelete = equipmentBatch.equipmentToDelete;
      equipmentTransferTargets.addAll(equipmentBatch.equipmentTransfers);
    }

    // Καμία εγγραφή εδώ: τα νέα τμήματα επιστρέφουν ως ΟΝΟΜΑΤΑ και
    // δημιουργούνται μαζί με την αποθήκευση. Ακύρωση σε επόμενη ερώτηση ή
    // στη διένεξη δεν αφήνει άδειο τμήμα στον Κατάλογο.
    return (
      sharedPhones: phones,
      sharedEquipmentCodes: equipment,
      phoneTransfers: phoneTransferTargets,
      equipmentTransfers: equipmentTransferTargets,
      phonesToDelete: phonesToDelete,
      equipmentToDelete: equipmentToDelete,
    );
  }

  /// Ο εξοπλισμός που κρατούν οι **υπάλληλοι** του τμήματος, όταν το Είδος
  /// δεν επιτρέπει κατοχή εξοπλισμού.
  ///
  /// Το μηχάνημα δεν είναι κοινόχρηστο του τμήματος — είναι χρεωμένο σε
  /// πρόσωπο. Όταν το τμήμα γίνεται εταιρεία, το πρόσωπο γίνεται εξωτερικός
  /// συνεργάτης, και ο κατάλογος μηχανημάτων είναι του νοσοκομείου: κάθε
  /// μηχάνημα πρέπει να πάει κάπου αλλού ή να καταργηθεί. Καμία επιλογή
  /// «μένει εδώ» — ο εξοπλισμός δεν μένει ποτέ ορφανός.
  ///
  /// `null` σημαίνει ότι ο χρήστης διέκοψε: η αποθήκευση δεν προχωρά.
  Future<
    ({
      Map<String, SharedAssetTransferTarget> equipmentTransfers,
      List<String> equipmentToDelete,
      Map<String, Set<int>> equipmentOwnersToUnlink,
    })?
  >
  applyKindForbiddenEquipmentRemoval({
    required int departmentId,
    required String departmentName,
  }) async {
    final lookup = LookupService.instance;
    final ownersByCode = <String, Set<int>>{};
    for (final user in lookup.getUsersByDepartment(departmentId)) {
      final userId = user.id;
      if (userId == null) continue;
      for (final item in lookup.findEquipmentsForUser(userId)) {
        final code = item.code?.trim() ?? '';
        if (code.isEmpty) continue;
        ownersByCode.putIfAbsent(code, () => <int>{}).add(userId);
      }
    }
    if (ownersByCode.isEmpty) {
      return (
        equipmentTransfers: <String, SharedAssetTransferTarget>{},
        equipmentToDelete: <String>[],
        equipmentOwnersToUnlink: <String, Set<int>>{},
      );
    }
    if (!host.mounted) return null;

    final codes = ownersByCode.keys.toList()..sort((a, b) => a.compareTo(b));
    final otherDepartments = lookup.departments
        .where(
          (d) =>
              d.id != null &&
              d.id != departmentId &&
              !d.isDeleted &&
              d.name.trim().isNotEmpty,
        )
        .toList();

    final batch = await showSharedAssetDisconnectFlow(
      context: host.context,
      sourceDepartmentId: departmentId,
      sourceDepartmentName: departmentName,
      equipmentCodes: codes,
      availableDepartments: otherDepartments,
      mode: SharedAssetDisconnectMode.personalEquipment,
      allowKeepInDepartment: false,
    );
    if (!host.mounted || batch == null) return null;

    // Καμία εγγραφή εδώ: τα νέα τμήματα δημιουργούνται με την αποθήκευση.
    final transfers = <String, SharedAssetTransferTarget>{
      ...batch.equipmentTransfers,
    };

    // Αποδεσμεύονται μόνο όσα πήραν προορισμό: ό,τι έμεινε αναπάντητο δεν
    // ξεκρεμιέται από τον κάτοχό του.
    final decided = <String, Set<int>>{
      for (final code in codes)
        if (transfers.containsKey(code) ||
            batch.equipmentToDelete.contains(code))
          code: ownersByCode[code]!,
    };

    return (
      equipmentTransfers: transfers,
      equipmentToDelete: batch.equipmentToDelete,
      equipmentOwnersToUnlink: decided,
    );
  }

  /// Τα εσωτερικά του κέντρου μας όταν το τμήμα **φεύγει** από το νοσοκομείο
  /// (γίνεται εξωτερική μονάδα ή εταιρεία).
  ///
  /// Εκεί δεν χτυπά τετραψήφιο δικό μας, οπότε κάθε εσωτερικό — κοινόχρηστο
  /// του τμήματος ή των υπαλλήλων του — ρωτιέται ονομαστικά: μεταφορά σε άλλο
  /// τμήμα του νοσοκομείου, κατάργηση, ή «μένει όπως είναι», γιατί συχνά η
  /// αλλαγή Είδους διορθώνει λάθος χαρακτηρισμό (απόφαση Διευθυντή 03/12/2026).
  ///
  /// Καμία εγγραφή εδώ. `null` σημαίνει ότι ο χρήστης διέκοψε.
  Future<
    ({
      Map<String, SharedAssetTransferTarget> phoneTransfers,
      List<String> phonesToDelete,
      Map<String, Set<int>> phoneHoldersToUnlink,
    })?
  >
  applyKindLeavesHospitalInternalPhones({
    required int departmentId,
    required String departmentName,
    required List<String> departmentPhones,
  }) async {
    const nothing = (
      phoneTransfers: <String, SharedAssetTransferTarget>{},
      phonesToDelete: <String>[],
      phoneHoldersToUnlink: <String, Set<int>>{},
    );
    final lookup = LookupService.instance;
    final stranded = findInternalPhonesLeavingHospital(
      fromKind: host.widget.initialDepartment?.kind ?? DepartmentKind.hospital,
      toKind: host.selectedKind,
      departmentPhones: departmentPhones,
      departmentUsers: [
        for (final user in lookup.getUsersByDepartment(departmentId))
          if (user.id != null)
            (
              userId: user.id!,
              name: bulkUserDisplayName(user),
              phones: user.phones,
            ),
      ],
      rules:
          host.ref.read(catalogValidationRulesProvider).value ??
          const CatalogValidationRules(),
    );
    if (stranded.isEmpty) return nothing;
    if (!host.mounted) return null;

    // ΟΛΑ τα τμήματα: ο επιλογέας μεταφοράς κόβει μόνος του όσα δεν είναι
    // του νοσοκομείου, επειδή τα τηλέφωνα είναι εσωτερικά — και πρέπει να τα
    // ξέρει, ώστε να μην προσφέρει «δημιουργία νέου» για πληκτρολογημένη
    // εταιρεία που υπάρχει ήδη.
    final liveDepartments = lookup.departments
        .where(
          (d) =>
              d.id != null &&
              d.id != departmentId &&
              !d.isDeleted &&
              d.name.trim().isNotEmpty,
        )
        .toList();
    final session = AssetDisconnectSession(
      items: [
        for (final s in stranded)
          AssetDisconnectItem.phone(
            s.phone,
            ownerName: s.holders.isEmpty ? null : s.holders.values.join(', '),
            departmentId: departmentId,
            departmentName: departmentName,
          ),
      ],
    );

    final transfers = <String, SharedAssetTransferTarget>{};
    final deletes = <String>[];
    // Τα κοινόχρηστα με μία ροή· όσα έχουν υπάλληλοι, ένα-ένα, ώστε το
    // κείμενο να λέει ποιος τα έχει. Η συνεδρία κρατά κοινό μετρητή και τις
    // επιλογές «για όλα».
    final groups = <({List<String> phones, String? holders})>[
      (
        phones: [
          for (final s in stranded)
            if (s.sharedByDepartment) s.phone,
        ],
        holders: null,
      ),
      for (final s in stranded)
        if (!s.sharedByDepartment)
          (phones: [s.phone], holders: s.holders.values.join(', ')),
    ];
    for (final group in groups) {
      if (group.phones.isEmpty) continue;
      if (!host.mounted) return null;
      final batch = await showSharedAssetDisconnectFlow(
        context: host.context,
        sourceDepartmentId: departmentId,
        sourceDepartmentName: departmentName,
        phones: group.phones,
        availableDepartments: liveDepartments,
        mode: SharedAssetDisconnectMode.hospitalInternalPhone,
        personalPhoneUserDisplayName: group.holders,
        session: session,
      );
      if (!host.mounted || batch == null) return null;
      transfers.addAll(batch.phoneTransfers);
      deletes.addAll(batch.phonesToDelete);
    }

    // Η κατάργηση κόβει ούτως ή άλλως κάθε σύνδεση· η μεταφορά παίρνει τον
    // αριθμό μόνο από τους υπαλλήλους του τμήματος.
    return (
      phoneTransfers: transfers,
      phonesToDelete: deletes,
      phoneHoldersToUnlink: <String, Set<int>>{
        for (final s in stranded)
          if (transfers.containsKey(s.phone) && s.holders.isNotEmpty)
            s.phone: s.holders.keys.toSet(),
      },
    );
  }

  void addSharedPhonesFromInput(String raw) {
    final incoming = _splitCommaSeparated(raw);
    if (incoming.isEmpty) return;
    final set = host.sharedPhones.toSet();
    for (final v in incoming) {
      set.add(v);
    }
    host.sharedPhones = set.toList()..sort((a, b) => a.compareTo(b));
    host.sharedPhoneInputController.clear();
    host.notifyFormChanged();
  }

  /// Ο κωδικός όπως τον ξέρει ο Κατάλογος: με υπαρκτό «PC1», το «pc1» γίνεται
  /// «PC1» και δεν φαίνεται σαν δεύτερο μηχάνημα.
  static String _catalogEquipmentCode(String typed) =>
      LookupService.instance.findEquipmentByCode(typed)?.code?.trim() ?? typed;

  void addSharedEquipmentFromInput(String raw) {
    final incoming = _splitCommaSeparated(raw);
    if (incoming.isEmpty) return;
    final set = host.sharedEquipmentCodes.toSet();
    for (final v in incoming) {
      set.add(_catalogEquipmentCode(v));
    }
    host.sharedEquipmentCodes = set.toList()..sort((a, b) => a.compareTo(b));
    host.sharedEquipmentInputController.clear();
    host.notifyFormChanged();
  }
}
