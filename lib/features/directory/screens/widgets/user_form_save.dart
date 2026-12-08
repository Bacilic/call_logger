import 'package:flutter/material.dart';

import '../../../../core/database/audit_service.dart';
import '../../../../core/database/database_helper.dart';
import 'directory_conflict_dialog.dart';
import '../../../../core/database/department_repository.dart';
import '../../../../core/database/phone_repository.dart';
import '../../../../core/directory/department_change_assets.dart';
import '../../../../core/directory/phone_department_policy.dart';
import '../../../../core/services/lookup_service.dart';
import '../../../../core/services/save_confirmation_summary.dart';
import '../../../../core/utils/phone_list_parser.dart';
import '../../../../core/utils/search_text_normalizer.dart';
import '../../../../core/widgets/audit_summary_rich_text.dart';
import '../../../../core/widgets/database_persistence_error_snackbar.dart';
import '../../../calls/models/equipment_model.dart';
import '../../../calls/models/user_model.dart';
import '../../../calls/provider/lookup_provider.dart';
import '../../services/shared_asset_disconnect_apply.dart';
import '../../models/department_kind.dart';
import 'asset_fate_on_department_change.dart';
import 'department_transfer_confirm_dialog.dart';
import '../../providers/directory_provider.dart';
import 'shared_asset_disconnect_dialog.dart';
import 'similar_department_suggestion_dialog.dart';
import 'similar_users_dialog.dart';
import 'user_form_dialog.dart';
import 'user_name_change_confirm_dialog.dart';
import 'user_no_department_warning_dialog.dart';

const _kUserFormDuplicateSnack = SnackBar(
  content: Text(
    'Υπάρχει ήδη υπάλληλος με το ίδιο ονοματεπώνυμο (ισοδύναμη γραφή), το ίδιο τηλέφωνο και τους ίδιους κωδικούς εξοπλισμού. Διορθώστε τα δεδομένα.',
  ),
  backgroundColor: Colors.orange,
);

/// Ροή αποθήκευσης της φόρμας υπαλλήλου: επιβεβαιώσεις (παρόμοιοι χρήστες,
/// αλλαγή ονόματος, μεταφορά τμήματος, πολιτική τηλεφώνων) και εγγραφή.
///
/// Συνεργάτης του [UserFormDialogState] (Σύνθεση).
class UserFormSave {
  UserFormSave(this.host);

  final UserFormDialogState host;

  Future<({int? id, String name})> resolveTargetDepartmentForSave() async {
    final name = host.departmentController.text.trim();
    if (name.isEmpty) return (id: null, name: '');

    final id = await _resolveDepartmentIdForSave(
      DepartmentRepository(await DatabaseHelper.instance.database),
    );
    return (id: id, name: name);
  }

  /// Αν το πεδίο τμήματος δείχνει σε υπάρχον τμήμα (ίδιο name_key), επιστρέφει το id του·
  /// όταν αλλάζει μόνο η εμφάνιση (τόνοι/κεφαλαία), ενημερώνει και το `departments.name`.
  Future<int?> _resolveDepartmentIdForSave(DepartmentRepository dir) async {
    final typed = host.departmentController.text.trim();
    if (typed.isEmpty) return null;

    final matched = host.phonePolicy.resolveSourceDepartmentForDisconnect();
    if (matched.id != null) {
      final stored = (matched.name ?? '').trim();
      if (stored != typed) {
        await dir.updateDepartment(matched.id!, {
          'name': typed,
        }, expected: null);
      }
      return matched.id;
    }

    return dir.getOrCreateDepartmentIdByName(typed);
  }

  /// Η «Αποθήκευση» της φόρμας — μία τη φορά: πάτημα όσο τρέχει ήδη μια
  /// αποθήκευση δεν κάνει τίποτα.
  Future<void> save() => host.runSingleSave(_save);

  Future<void> _save() async {
    if (!(host.formKey.currentState?.validate() ?? false)) return;
    if (!host.dismissGuard.isDirty) return;

    // Ο έλεγχος ομοιότητας κοιτάζει αποκλειστικά το ονοματεπώνυμο, οπότε
    // αξίζει μόνο όταν το ονοματεπώνυμο είναι καινούριο ή άλλαξε. Σε
    // επεξεργασία που δεν το αγγίζει, ο κίνδυνος διπλοεγγραφής δεν γεννιέται
    // τώρα: το όνομα ήταν ήδη έτσι στη βάση και η ερώτηση «μήπως εννοείτε;»
    // απαντήθηκε όταν μπήκε. Χωρίς αυτόν τον φρουρό, δύο συνώνυμοι υπάλληλοι
    // ξαναρωτούσαν σε κάθε αποθήκευση, για οποιοδήποτε πεδίο.
    final isRename = host.isEdit && !host.widget.isClone;
    if (!isRename || host.nameIdentityChanged()) {
      final similar = host.findSimilarUsers();
      if (similar.isNotEmpty) {
        if (!host.mounted) return;
        final result = await showDialog<SimilarUsersDialogResult>(
          context: host.context,
          barrierDismissible: true,
          builder: (ctx) => SimilarUsersDialog(
            matches: similar,
            allowPickExisting: false,
            typedDisplayName: host.buildUserDisplayName(),
            typedDepartmentName: host.departmentController.text.trim(),
            purpose: isRename
                ? SimilarUsersDialogPurpose.directoryRename
                : SimilarUsersDialogPurpose.directoryEntry,
          ),
        );
        if (!host.mounted) return;
        if (result == null || !result.continuedAsNew) return;
      }
    }

    var cloneAsNewEmployee = false;

    if (host.isEdit && host.nameIdentityChanged()) {
      if (!host.mounted) return;
      final nameChoice = await showUserNameChangeConfirmDialog(
        context: host.context,
        oldDisplayName: host.snapDisplayName(),
        newDisplayName: host.buildUserDisplayName(),
      );
      if (!host.mounted) return;
      if (nameChoice == null) return;
      if (nameChoice == UserNameChangeDialogChoice.newEmployee) {
        cloneAsNewEmployee = true;
      }
    }

    try {
      final initialDeptNorm = SearchTextNormalizer.normalizeForSearch(
        host.initialDepartmentText,
      );
      final currentDeptNorm = SearchTextNormalizer.normalizeForSearch(
        host.departmentController.text,
      );
      if (initialDeptNorm != currentDeptNorm) {
        var existsInOrg = currentDeptNorm.isEmpty
            ? true
            : await DepartmentRepository(await DatabaseHelper.instance.database)
                  .departmentNameExists(host.departmentController.text);
        if (!host.mounted) return;

        if (!existsInOrg) {
          final suggestion = await showSimilarDepartmentSuggestionIfNeeded(
            context: host.context,
            departments: LookupService.instance.departments,
            typedName: host.departmentController.text,
          );
          if (!host.mounted) return;
          if (suggestion != null) {
            if (suggestion.isCancelled) {
              host.departmentController.text = host.initialDepartmentText;
              return;
            }
            final picked = suggestion.selectedDepartment;
            if (picked != null) {
              host.departmentController.text = picked.name;
              existsInOrg = true;
            }
          }
        }

        final useAddToDepartmentMessage =
            !host.isEdit ||
            host.widget.isClone ||
            host.initialDepartmentText.trim().isEmpty;
        final lookup = LookupService.instance;
        final result = await showDepartmentTransferConfirmDialog(
          context: host.context,
          userDisplayName: host.buildUserDisplayName(),
          oldDepartment: host.initialDepartmentText,
          newDepartment: host.departmentController.text,
          newDepartmentExistsInOrg: existsInOrg,
          // Το Είδος και των δύο άκρων: χωρίς αυτά ο διάλογος δεν ξεχωρίζει
          // τη μετακίνηση μέσα στο νοσοκομείο από την έξοδο από αυτό.
          previousKind: lookup.departmentKindById(
            host.widget.initialUser?.departmentId,
          ),
          targetKind:
              lookup
                  .findDepartmentByName(host.departmentController.text)
                  ?.kind ??
              DepartmentKind.hospital,
          useAddToDepartmentMessage: useAddToDepartmentMessage,
        );
        final effective =
            result ?? DepartmentTransferDialogResult.cancelTransfer;
        if (effective == DepartmentTransferDialogResult.cancelTransfer) {
          host.departmentController.text = host.initialDepartmentText;
          return;
        }
      }

      if (!await _confirmMissingDepartmentForNewUser(
        cloneAsNewEmployee: cloneAsNewEmployee,
      )) {
        return;
      }

      SharedAssetDisconnectBatchResult? phoneDisconnectBatch;
      if (host.isEdit && !cloneAsNewEmployee) {
        phoneDisconnectBatch = await host.phonePolicy
            .confirmExclusiveRemovedPhonesDisconnect();
        if (!host.mounted) return;
        if (phoneDisconnectBatch == null) return;
      }

      // Η αλλαγή τμήματος ρωτά ΠΡΩΤΗ: αν τα τηλέφωνα μένουν πίσω, δεν
      // υπάρχει σύγκρουση να λυθεί για αυτά.
      final phoneAnswer = cloneAsNewEmployee
          ? (
              staying: const <String>{},
              leftWithCoOwners: const <String>{},
              takenFromCoOwners: const <String>{},
            )
          : await host.phonePolicy.confirmPhoneFateOnDepartmentChange();
      if (!host.mounted) return;
      if (phoneAnswer == null) return;

      final equipmentAnswer = cloneAsNewEmployee
          ? (
              staying: const <EquipmentModel>[],
              takenFromCoOwners: const <EquipmentModel>[],
            )
          : await host.phonePolicy.confirmEquipmentFateOnDepartmentChange();
      if (!host.mounted) return;
      if (equipmentAnswer == null) return;

      final editingUserId =
          host.isEdit && !cloneAsNewEmployee && !host.widget.isClone
          ? host.widget.initialUser?.id
          : null;
      final phoneConflictBatch = await host.phonePolicy
          .confirmUserPhoneAssignmentConflicts(
            editingUserId: editingUserId,
            phonesAlreadyDecided: {
              ...phoneAnswer.staying,
              ...phoneAnswer.leftWithCoOwners,
              ...phoneAnswer.takenFromCoOwners,
            },
          );
      if (!host.mounted) return;
      if (phoneConflictBatch == null) return;

      await _persistUser(
        cloneAsNewEmployee: cloneAsNewEmployee,
        phoneDisconnectBatch: phoneDisconnectBatch,
        phoneConflictBatch: phoneConflictBatch,
        phoneAnswer: phoneAnswer,
        equipmentStayingBehind: equipmentAnswer.staying,
        equipmentTakenFromCoOwners: equipmentAnswer.takenFromCoOwners,
      );
    } on PhoneDepartmentPolicyException catch (e) {
      if (!host.mounted) return;
      ScaffoldMessenger.of(host.messageContext).showSnackBar(
        SnackBar(
          content: Text(
            'Απορρίφθηκε η αποθήκευση: το(α) τηλέφωνο(α) '
            '${e.conflicts.map((c) => c.phone).join(', ')} '
            'συγκρούεται με τμήμα άλλου καταλόγου.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
    } catch (e, st) {
      if (!host.mounted) return;
      showDatabasePersistenceErrorSnackBar(host.messageContext, e, st);
    }
  }

  /// Φρουρός νέας εγγραφής χωρίς τμήμα — ο τελευταίος έλεγχος πριν την
  /// αποθήκευση, γι' αυτό προσφέρει εκχώρηση επιτόπου αντί να στέλνει τον
  /// χρήστη να ξανακάνει όλα τα βήματα. `false` = ακύρωση αποθήκευσης.
  Future<bool> _confirmMissingDepartmentForNewUser({
    required bool cloneAsNewEmployee,
  }) async {
    final isNewRegistration =
        !host.isEdit || host.widget.isClone || cloneAsNewEmployee;
    if (!isNewRegistration) return true;
    if (host.departmentController.text.trim().isNotEmpty) return true;

    if (!host.mounted) return false;
    final choice = await showUserNoDepartmentWarningDialog(
      host.context,
      userDisplayName: host.buildUserDisplayName(),
    );
    if (!host.mounted || choice == null) return false;
    if (choice == UserNoDepartmentWarningChoice.continueWithoutDepartment) {
      return true;
    }

    final departments = LookupService.instance.departments
        .where((d) => !d.isDeleted && d.name.trim().isNotEmpty)
        .toList();
    final target = await showAssetTransferTargetPicker(
      context: host.context,
      headerLabel: 'Εκχώρηση του «${host.buildUserDisplayName()}» σε τμήμα',
      availableDepartments: departments,
      // Ο υπάλληλος, όχι ο εξοπλισμός του: η εταιρεία είναι θεμιτό τμήμα.
      involvesEquipment: false,
      travellingPhones: const [],
    );
    if (!host.mounted || target == null) return false;

    final newName = target.newDepartmentName?.trim() ?? '';
    var pickedName = newName;
    if (pickedName.isEmpty && target.departmentId != null) {
      for (final d in departments) {
        if (d.id == target.departmentId) {
          pickedName = d.name.trim();
          break;
        }
      }
    }
    if (pickedName.isEmpty) return false;

    // Ρητή επιλογή τμήματος: η αποθήκευση συνεχίζει με αυτό, χωρίς δεύτερη
    // επιβεβαίωση μεταφοράς — και οι έλεγχοι τηλεφώνων τρέχουν μετά από εδώ,
    // ώστε να δουν το σωστό τμήμα-στόχο.
    host.departmentController.text = pickedName;
    return true;
  }

  Future<void> _persistUser({
    bool cloneAsNewEmployee = false,
    SharedAssetDisconnectBatchResult? phoneDisconnectBatch,
    UserPhoneConflictBatchResult? phoneConflictBatch,
    PhoneDepartmentChangeAnswer phoneAnswer = (
      staying: const <String>{},
      leftWithCoOwners: const <String>{},
      takenFromCoOwners: const <String>{},
    ),
    List<EquipmentModel> equipmentStayingBehind = const [],
    List<EquipmentModel> equipmentTakenFromCoOwners = const [],
  }) async {
    // Δύο λόγοι για να μη φτάσει ένα τηλέφωνο στην καρτέλα: ο χρήστης το
    // άφησε στο τμήμα του λύνοντας σύγκρουση, ή το άφησε πίσω (ή στους
    // συναδέλφους) μετακινώντας τον υπάλληλο. Και στους δύο φεύγει από τη
    // λίστα ΠΡΙΝ γραφτεί — αλλιώς η επιλογή θα φαινόταν να γίνεται δεκτή και
    // το τηλέφωνο θα γραφόταν έτσι κι αλλιώς.
    final releasedPhones = {
      ...phoneAnswer.staying,
      ...phoneAnswer.leftWithCoOwners,
    };
    final phones = PhoneListParser.splitPhones(host.phoneController.text)
        .where(
          (p) =>
              !(phoneConflictBatch?.detaches(p) ?? false) &&
              !releasedPhones.contains(p.trim()),
        )
        .toList();

    // Κάθε απόρριψη γίνεται ΠΡΙΝ από την πρώτη εγγραφή — και πριν από την
    // ερώτηση διένεξης: δεν έχει νόημα να ρωτηθεί κάτι για αποθήκευση που
    // δεν θα γίνει. Το τμήμα δεν μετρά στο «ίδιος υπάλληλος», οπότε δεν
    // χρειάζεται να υπάρχει ακόμη.
    if (await _rejectedAsDuplicate(
      _userFromForm(
        phones: phones,
        departmentId: null,
        cloneAsNewEmployee: cloneAsNewEmployee,
      ),
      cloneAsNewEmployee: cloneAsNewEmployee,
      equipmentLeaving: equipmentStayingBehind,
    )) {
      return;
    }
    if (!host.mounted) return;

    // «Κάποιος πρόλαβε;» ρωτιέται ΠΡΙΝ από την πρώτη εγγραφή: από εδώ και κάτω
    // γράφονται νέο τμήμα, ό,τι μένει πίσω και οι συγκρούσεις τηλεφώνου, και
    // μια «ακύρωση» μετά από αυτά δεν θα ακύρωνε τίποτα.
    var keepMine = false;
    final initialUser = host.widget.initialUser;
    if (host.isEdit && !cloneAsNewEmployee && initialUser != null) {
      final answer = await askDirectoryConflictBeforeWrites(
        host.context,
        probe: () => host.widget.notifier.userStaleConflict(initialUser),
      );
      if (!host.mounted) return;
      if (answer == DirectoryConflictAnswer.keepTheirs) {
        showDirectorySaveCancelledSnackBar(host.messageContext);
        return;
      }
      keepMine = answer == DirectoryConflictAnswer.keepMine;
    }

    final db = await DatabaseHelper.instance.database;
    final dir = DepartmentRepository(db);
    final departmentId = await _resolveDepartmentIdForSave(dir);

    // Ό,τι μένει πίσω το χειρίζεται η κοινή εκτέλεση — την ίδια καλεί και η
    // γρήγορη προσθήκη της κλήσης.
    final oldDepartmentId = host.widget.initialUser?.departmentId;
    final editingId = host.widget.initialUser?.id;
    if (editingId != null) {
      await applyAssetsStayingBehind(
        db: db,
        userId: editingId,
        oldDepartmentId: oldDepartmentId,
        phones: phoneAnswer.staying,
        equipment: equipmentStayingBehind,
        currentPhones: host.widget.initialUser?.phones ?? const [],
        equipmentTakenFromCoOwners: equipmentTakenFromCoOwners,
        newDepartmentId: departmentId,
        phonesLeftWithCoOwners: phoneAnswer.leftWithCoOwners,
        phonesTakenFromCoOwners: phoneAnswer.takenFromCoOwners,
      );
    }

    if (phoneConflictBatch != null && !phoneConflictBatch.isEmpty) {
      await PhoneDepartmentPolicy.applyUserPhoneConflictResolutions(
        phones: PhoneRepository(db),
        resolutions: phoneConflictBatch,
        targetDepartmentId: departmentId,
      );
    }
    if ((phoneConflictBatch != null && !phoneConflictBatch.isEmpty) ||
        releasedPhones.isNotEmpty ||
        phoneAnswer.takenFromCoOwners.isNotEmpty ||
        equipmentStayingBehind.isNotEmpty ||
        equipmentTakenFromCoOwners.isNotEmpty) {
      LookupService.instance.resetForReload();
      await LookupService.instance.loadFromDatabase();
    }

    final user = _userFromForm(
      phones: phones,
      departmentId: departmentId,
      cloneAsNewEmployee: cloneAsNewEmployee,
    );

    if (host.isEdit && cloneAsNewEmployee) {
      final sourceId = host.widget.initialUser?.id;
      if (sourceId == null) return;
      await host.widget.notifier.addUserCloningEquipmentFrom(user, sourceId);
      host.ref.invalidate(lookupServiceProvider);
      await host.ref.read(lookupServiceProvider.future);
      if (!host.mounted) return;
      host.widget.onSaved?.call();
      host.closeForm(true);
      ScaffoldMessenger.of(host.context).showSnackBar(
        const SnackBar(
          content: Text(
            'Δημιουργήθηκε νέος υπάλληλος· αντιγράφηκαν οι συνδέσεις εξοπλισμού.',
          ),
        ),
      );
      return;
    }

    if (host.isEdit) {
      if (!host.mounted) return;
      // Η διένεξη ρωτήθηκε ήδη πριν από τις εγγραφές. Ο φρουρός εδώ πιάνει
      // μόνο όποιον πρόλαβε στο ελάχιστο διάστημα από τότε — εκτός αν ο
      // χρήστης απάντησε ήδη «Κράτα τη δική μου αλλαγή».
      // Η αφετηρία ακολουθεί τις ΔΙΚΕΣ ΜΑΣ εγγραφές: το `applyAssetsStayingBehind`
      // από πάνω αποδέσμευσε ήδη τα τηλέφωνα που μένουν πίσω, οπότε η εικόνα
      // της οθόνης δεν περιγράφει πια τη γραμμή. Χωρίς αυτό, ο φρουρός
      // ανακοίνωνε «Κάποιος πρόλαβε» για δουλειά του ίδιου του χρήστη.
      final baseline = host.widget.initialUser == null
          ? null
          : DirectoryNotifier.userBaselineAfterOwnPhoneWrites(
              host.widget.initialUser!,
              releasedPhones: releasedPhones,
            );
      final saved = await saveDirectoryRecordWithConflictPrompt(
        host.context,
        save: ({required force}) => host.widget.notifier.updateUser(
          user,
          expected: force || keepMine ? null : baseline,
          force: force || keepMine,
        ),
      );
      if (!host.mounted) return;
      if (!saved) {
        showDirectorySaveCancelledSnackBar(host.messageContext);
        return;
      }
      if (phoneDisconnectBatch != null) {
        final db = await DatabaseHelper.instance.database;
        await applyPersonalPhoneDisconnectBatch(
          db,
          phoneDisconnectBatch,
          sourceDepartmentId: departmentId,
        );
        await host.widget.notifier.loadUsers();
      }
      host.ref.invalidate(lookupServiceProvider);
      await host.ref.read(lookupServiceProvider.future);
      if (!host.mounted) return;
      final saveMessage = buildSaveConfirmationMessage(
        entityType: AuditEntityTypes.user,
        entityLabel: host.buildUserDisplayName(),
        oldMap: _userMapForSaveConfirmation(
          host.widget.initialUser!.toMap(),
          departmentDisplayName:
              host.widget.initialUser!.departmentName?.trim() ??
              host.initialDepartmentText.trim(),
        ),
        newMap: _userMapForSaveConfirmation(
          user.toMap(),
          departmentDisplayName: host.departmentController.text.trim(),
        ),
        isNew: false,
      );
      host.widget.onSaved?.call();
      host.closeForm(true);
      showSaveConfirmationSnackBar(host.context, saveMessage);
      return;
    }
    await host.widget.notifier.addUser(user);
    host.ref.invalidate(lookupServiceProvider);
    await host.ref.read(lookupServiceProvider.future);
    if (!host.mounted) return;
    final saveMessage = buildSaveConfirmationMessage(
      entityType: AuditEntityTypes.user,
      entityLabel: host.buildUserDisplayName(),
      oldMap: const {},
      newMap: user.toMap(),
      isNew: true,
    );
    host.widget.onSaved?.call();
    host.closeForm(true);
    showSaveConfirmationSnackBar(host.context, saveMessage);
  }

  /// Η καρτέλα όπως θα γραφτεί. Το [departmentId] είναι `null` για τον έλεγχο
  /// διπλότυπου, που γίνεται πριν δημιουργηθεί (αν χρειάζεται) το τμήμα.
  UserModel _userFromForm({
    required List<String> phones,
    required int? departmentId,
    required bool cloneAsNewEmployee,
  }) {
    final location = host.locationController.text.trim();
    final notes = host.notesController.text.trim();
    return UserModel(
      id: (host.isEdit && !cloneAsNewEmployee)
          ? host.widget.initialUser?.id
          : null,
      lastName: host.lastNameController.text.trim(),
      firstName: host.firstNameController.text.trim(),
      nickname: host.nicknameController.text.trim(),
      phones: phones,
      departmentId: departmentId,
      location: location.isEmpty ? null : location,
      notes: notes.isEmpty ? null : notes,
      // Πάντα string (και κενό): το toMap παραλείπει τα null, οπότε μόνο έτσι
      // καθαρίζει η αποθηκευμένη τιμή όταν σβηστεί το πεδίο.
      lansweeperUsername: host.lansweeperUsernameController.text.trim(),
    );
  }

  /// «Υπάρχει ήδη ο ίδιος υπάλληλος» — ένας έλεγχος για τις τρεις διαδρομές
  /// (επεξεργασία, νέος από αντίγραφο, νέος). Δείχνει το μήνυμα και επιστρέφει
  /// `true` όταν η αποθήκευση πρέπει να σταματήσει.
  ///
  /// [equipmentLeaving]: ό,τι η αποθήκευση θα αφήσει πίσω στο παλιό τμήμα —
  /// ο έλεγχος κρίνει την καρτέλα όπως θα είναι **μετά**.
  Future<bool> _rejectedAsDuplicate(
    UserModel candidate, {
    required bool cloneAsNewEmployee,
    required List<EquipmentModel> equipmentLeaving,
  }) async {
    final notifier = host.widget.notifier;
    final bool duplicate;
    if (host.isEdit && cloneAsNewEmployee) {
      final sourceId = host.widget.initialUser?.id;
      duplicate =
          sourceId != null &&
          await notifier.hasDuplicateUserFresh(
            candidate,
            mirrorEquipmentFromUserId: sourceId,
          );
    } else if (host.isEdit) {
      duplicate =
          candidate.id != null &&
          await notifier.hasDuplicateUserFresh(
            candidate,
            excludeId: candidate.id,
            equipmentLeaving: equipmentLeaving,
          );
    } else {
      duplicate = await notifier.hasDuplicateUserFresh(candidate);
    }
    if (!duplicate) return false;
    if (host.mounted) {
      ScaffoldMessenger.of(host.messageContext)
          .showSnackBar(_kUserFormDuplicateSnack);
    }
    return true;
  }

  Map<String, dynamic> _userMapForSaveConfirmation(
    Map<String, dynamic> source, {
    required String departmentDisplayName,
  }) {
    final map = Map<String, dynamic>.from(source);
    if (map.containsKey('department_id')) {
      final name = departmentDisplayName.trim();
      map['department_id'] = name.isEmpty ? null : name;
    }
    return map;
  }
}
