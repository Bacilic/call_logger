import 'package:flutter/material.dart';

import '../../../core/services/lookup_service.dart';
import '../../../core/utils/phone_list_parser.dart';
import '../../../core/utils/search_text_normalizer.dart';
import '../../directory/models/catalog_validation_rules.dart';
import '../../directory/services/phone_transfer_split.dart';
import '../models/equipment_model.dart';
import '../models/user_model.dart';
import '../utils/remote_target_rules.dart';
import '../utils/vnc_remote_target.dart';

/// Τα τέσσερα πεδία του έξυπνου επιλογέα.
enum SelectorField { phone, caller, department, equipment }

/// Σοβαρότητα δείκτη σύγκρουσης.
/// - [mismatch] = κόκκινο: η βάση γνωρίζει διαφορετική τιμή.
/// - [unknown]  = κίτρινο: το πεδίο δεν αντιστοιχεί σε γνωστή οντότητα.
enum ConflictSeverity { mismatch, unknown }

/// Μία καταχώρηση σύγκρουσης πάνω σε ένα πεδίο.
///
/// Το [counterpart] είναι το **άλλο μέλος του ζεύγους** που γέννησε τη
/// σύγκρουση — καθορίζει τη σειρά των λόγων στο tooltip (§Α.7: πρώτος έρχεται
/// ο λόγος που αφορά την άγκυρα). Είναι `null` για δείκτες που δεν προκύπτουν
/// από ζεύγος (π.χ. το κίτρινο «άγνωστος καλούντας», §Α.6).
class FieldConflict {
  const FieldConflict({
    required this.severity,
    required this.message,
    this.counterpart,
    this.isTrailing = false,
  });

  final ConflictSeverity severity;
  final String message;
  final SelectorField? counterpart;

  /// True για τη μονομερή γραμμή «Δεν είναι καταχωρημένο στη βάση», που μπαίνει
  /// **πάντα τελευταία** στο tooltip.
  final bool isTrailing;
}

/// Ό,τι έγραψε μόνη της η εφαρμογή σε **κενά** πεδία επειδή το υπέδειξε
/// μια πηγή — τηλέφωνο, καλών ή εξοπλισμός. Μόλις αλλάξει η τιμή της πηγής,
/// φεύγει ό,τι είναι ακόμη ακριβώς όπως γράφτηκε· ό,τι άλλαξε ο χρήστης στο
/// μεταξύ μένει.
///
/// Ζει χωριστά από τους δεσμούς με οντότητες: ο δεσμός με τον καλούντα, π.χ.,
/// λύνεται στο πρώτο πλήκτρο του τηλεφώνου, πριν τρέξει ο έλεγχος που θα τον
/// χρειαζόταν.
class FieldAutofill {
  const FieldAutofill({
    required this.sourceText,
    this.phoneText,
    this.callerText,
    this.departmentText,
    this.equipmentText,
  });

  /// Η τιμή της πηγής τη στιγμή που υπέδειξε τα υπόλοιπα (για τηλέφωνο: μόνο
  /// τα ψηφία).
  final String sourceText;

  final String? phoneText;
  final String? callerText;
  final String? departmentText;
  final String? equipmentText;

  bool get isEmpty =>
      phoneText == null &&
      callerText == null &&
      departmentText == null &&
      equipmentText == null;
}

/// Κατάσταση έξυπνου επιλογέα οντοτήτων (τηλέφωνο, καλών, εξοπλισμός, τμήμα).
/// FocusNodes ΔΕΝ αποθηκεύονται εδώ — ζουν στο widget State.
class SmartEntitySelectorState {
  SmartEntitySelectorState({
    this.selectedPhone,
    this.selectedCaller,
    this.selectedEquipment,
    this.phoneError,
    List<String>? recentPhones,
    List<String>? phoneCandidates,
    List<UserModel>? callerCandidates,
    List<EquipmentModel>? equipmentCandidates,
    this.isPhoneAmbiguous = false,
    this.isEquipmentAmbiguous = false,
    this.callerNoMatch = false,
    this.equipmentNoMatch = false,
    this.hasAnyContent = false,
    this.equipmentText = '',
    this.callerDisplayText = '',
    this.departmentText = '',
    this.selectedDepartmentId,
    Map<SelectorField, List<FieldConflict>>? conflicts,
    List<SelectorField>? identificationOrder,
    Map<SelectorField, FieldAutofill>? autofills,
  }) : autofills = autofills ?? const {},
       recentPhones = recentPhones ?? [],
       phoneCandidates = phoneCandidates ?? [],
       callerCandidates = callerCandidates ?? [],
       equipmentCandidates = equipmentCandidates ?? [],
       conflicts = conflicts ?? const {},
       identificationOrder = identificationOrder ?? const [];

  final String? selectedPhone;

  /// Alias για persist (π.χ. `Task.phoneText`) — τιμή πεδίου τηλεφώνου.
  String? get phoneText => selectedPhone;

  final UserModel? selectedCaller;
  final EquipmentModel? selectedEquipment;
  final String? phoneError;
  final List<String> recentPhones;
  final List<String> phoneCandidates;
  final List<UserModel> callerCandidates;
  final List<EquipmentModel> equipmentCandidates;
  final bool isPhoneAmbiguous;
  final bool isEquipmentAmbiguous;

  /// True όταν έγινε phone lookup και βρέθηκαν 0 χρήστες (υπόδειξη "Καμία αντιστοιχία").
  final bool callerNoMatch;

  /// True όταν έγινε equipment lookup και βρέθηκαν 0 (υπόδειξη "Καμία αντιστοιχία").
  final bool equipmentNoMatch;

  /// Ενημερώνεται μετά από Enter ή focus out· χρησιμοποιείται για εμφάνιση κουμπιού "Καθαρισμός όλων".
  final bool hasAnyContent;

  /// Το κείμενο που έχει πληκτρολογήσει ο χρήστης στο πεδίο Κωδικός Εξοπλισμού (ανεξάρτητα από το αν το επέλεξε).
  final String equipmentText;

  /// Κείμενο εμφάνισης καλούντα (όνομα ή "Άγνωστος").
  final String callerDisplayText;

  /// Κείμενο πεδίου Τμήμα (από επιλογή ή ελεύθερο πληκτρολόγηση).
  final String departmentText;

  /// Επιλεγμένο τμήμα (department_id) όταν υπάρχει σαφής αντιστοίχιση.
  final int? selectedDepartmentId;

  /// Ενεργές συγκρούσεις ανά πεδίο. Επανυπολογίζονται εξ αρχής σε κάθε
  /// ολοκληρωμένο lookup (§Α.4, stateless) και είναι **συμμετρικές**: κάθε ζεύγος
  /// που διαφωνεί βάζει δείκτη και στα δύο μέλη του, χωρίς εξαίρεση (§Α.3).
  final Map<SelectorField, List<FieldConflict>> conflicts;

  /// Σειρά με την οποία **επικύρωσε** ο χρήστης τα πεδία. Πρώτο
  /// στοιχείο = η άγκυρα.
  ///
  /// Δεν απαιτείται το πεδίο να υπάρχει στη βάση — ένα ολοκαίνουργιο τηλέφωνο
  /// είναι εξίσου έγκυρη αφετηρία. Πεδία που γέμισαν με autofill, και φόρμες
  /// που φορτώθηκαν έτοιμες (Ιστορικό/Εκκρεμότητες), δεν καταχωρούνται εδώ.
  final List<SelectorField> identificationOrder;

  /// Ό,τι συμπλήρωσε κάθε πηγή — δες [FieldAutofill].
  final Map<SelectorField, FieldAutofill> autofills;

  /// Το πεδίο-αφετηρία της αναζήτησης — «εδώ ξεκίνησες».
  SelectorField? get anchorField => identificationOrder.firstOrNull;

  /// True όταν υπάρχει έστω ένας δείκτης οπουδήποτε στη φόρμα.
  bool get hasAnyConflict => conflicts.values.any((v) => v.isNotEmpty);

  /// Το πράσινο πλαίσιο της άγκυρας εμφανίζεται **μόνο** όταν υπάρχει δείκτης
  /// — και ανεξάρτητα από το αν η ίδια η άγκυρα έχει δείκτη.
  bool isAnchorHighlighted(SelectorField field) =>
      hasAnyConflict && anchorField == field;

  /// Λίστα συγκρούσεων για ένα πεδίο (κενή αν δεν υπάρχουν).
  List<FieldConflict> conflictsFor(SelectorField field) =>
      conflicts[field] ?? const [];

  /// Σοβαρότητα προς εμφάνιση: κόκκινο αν υπάρχει έστω μία [ConflictSeverity.mismatch],
  /// αλλιώς κίτρινο αν όλες είναι [ConflictSeverity.unknown].
  ConflictSeverity? conflictSeverityFor(SelectorField field) {
    final list = conflictsFor(field);
    if (list.isEmpty) return null;
    return list.any((c) => c.severity == ConflictSeverity.mismatch)
        ? ConflictSeverity.mismatch
        : ConflictSeverity.unknown;
  }

  /// Tooltip με όλες τις γραμμές σχέσεων για ένα πεδίο.
  ///
  /// Σειρά: (1) η σχέση με την **άγκυρα**, ώστε η αφήγηση να δένει με το
  /// πράσινα πλαισιωμένο πεδίο· (2) οι υπόλοιπες με σταθερή σειρά πεδίων·
  /// (3) η μονομερής «Δεν είναι καταχωρημένο στη βάση», πάντα τελευταία.
  String? conflictTooltipFor(SelectorField field) {
    final list = conflictsFor(field);
    if (list.isEmpty) return null;
    final anchor = anchorField;
    final ordered = [
      ...list,
    ]..sort((a, b) => _reasonRank(a, anchor).compareTo(_reasonRank(b, anchor)));
    return ordered.map((c) => c.message).join('\n');
  }

  static int _reasonRank(FieldConflict conflict, SelectorField? anchor) {
    if (conflict.isTrailing) return SelectorField.values.length + 1;
    final counterpart = conflict.counterpart;
    if (counterpart == null) return SelectorField.values.length;
    if (anchor != null && counterpart == anchor) return -1;
    return counterpart.index;
  }

  String get normalizedCallerDisplayText => callerDisplayText.trim();

  bool get isUnknownCaller => normalizedCallerDisplayText == 'Άγνωστος';

  bool get hasExplicitCallerText =>
      normalizedCallerDisplayText.isNotEmpty && !isUnknownCaller;

  bool get hasPhoneInput => selectedPhone?.trim().isNotEmpty == true;

  bool get hasEquipmentInput => equipmentText.trim().isNotEmpty;

  /// Στόχος AnyDesk: μόνο από regex στο ελεύθερο κείμενο εξοπλισμού (χωρίς κατάλογο εργαλείων εδώ).
  String? get resolvedAnyDeskTarget =>
      RemoteTargetRules.parseAnyDeskFromFreeText(equipmentText);

  bool get canConnectAnyDesk => resolvedAnyDeskTarget != null;

  /// Στόχος VNC από ελεύθερο κείμενο· με επιλεγμένο εξοπλισμό χρησιμοποιήστε [CallRemoteTargets].
  String get resolvedVncTarget =>
      VncRemoteTarget.hostForUnknownEquipmentText(equipmentText);

  bool get canConnectVnc => equipmentText.trim().isNotEmpty;

  String get anydeskTargetDisplay => resolvedAnyDeskTarget ?? '—';

  /// Ανήκει ήδη το τηλέφωνο στον καλούντα — προσωπικά **ή** ως κοινό
  /// τηλέφωνο του τμήματός του;
  ///
  /// Το κοινό τηλέφωνο του τμήματος δεν προτείνεται ποτέ για προσθήκη: θα
  /// γινόταν και προσωπικό του καλούντα, και κάθε επόμενη κλήση από εκεί θα
  /// συμπλήρωνε αυτόματα εκείνον αντί να δείχνει όλους τους συναδέλφους.
  bool hasPhoneAssociation(LookupService? lookup) {
    final callerPhone = selectedCaller?.phoneJoined ?? '';
    final selPhone = selectedPhone?.trim() ?? '';
    if (selPhone.isEmpty) return false;
    if (PhoneListParser.containsPhone(callerPhone, selPhone)) return true;
    final departmentId = selectedCaller?.departmentId;
    if (lookup == null || departmentId == null) return false;
    return lookup.isDepartmentSharedPhone(departmentId, selPhone);
  }

  /// [lookup]: για έλεγχο M2M (`user_equipment`) όταν υπάρχει επιλεγμένος εξοπλισμός με id.
  bool hasEquipmentAssociation(LookupService? lookup) {
    if (selectedCaller == null) return false;
    final text = equipmentText.trim();
    if (text.isEmpty) return false;
    final callerId = selectedCaller!.id;
    if (lookup != null && selectedEquipment?.id != null && callerId != null) {
      final owners = lookup.findUsersForEquipment(selectedEquipment!.id!);
      if (owners.any((u) => u.id == callerId)) return true;
    }
    // Κοινόχρηστος εξοπλισμός του τμήματος του καλούντα: η σύνδεση υπάρχει
    // ήδη μέσω του τμήματος, δεν προτείνεται να δεθεί σε πρόσωπο.
    final departmentId = selectedCaller!.departmentId;
    if (lookup != null && departmentId != null) {
      final code = selectedEquipment?.code;
      if (lookup.isDepartmentSharedEquipment(departmentId, text) ||
          (code != null &&
              lookup.isDepartmentSharedEquipment(departmentId, code))) {
        return true;
      }
    }

    return equipmentCandidates.any(
      (e) => e.code?.trim() == text || e.displayLabel == text,
    );
  }

  /// Δέχεται εξοπλισμό το τμήμα που παίζει αυτή τη στιγμή στη φόρμα;
  ///
  /// **Μοναδικό σημείο επιβολής** για την οθόνη κλήσεων: εταιρεία και εξωτερική
  /// μονάδα δεν γίνονται ποτέ κάτοχοι εξοπλισμού. Το πεδίο εξακολουθεί να
  /// δουλεύει — γράφετε τον κωδικό του μηχανήματος για το οποίο μιλάτε — αλλά
  /// καμία γρήγορη προσθήκη δεν προσφέρεται να το δέσει εκεί.
  ///
  /// Χωρίς κατάλογο δεν ξέρουμε είδος και δεν εμποδίζουμε τίποτα.
  bool departmentAcceptsEquipment(LookupService? lookup) {
    if (lookup == null) return true;
    final departmentId =
        selectedDepartmentId ??
        lookup.findDepartmentByName(departmentText.trim())?.id ??
        selectedCaller?.departmentId;
    return lookup.departmentKindById(departmentId).canOwnEquipment;
  }

  /// Δέχεται το τμήμα που παίζει αυτή τη στιγμή στη φόρμα τον αριθμό του
  /// πεδίου Τηλέφωνο;
  ///
  /// Ο αδελφός του [departmentAcceptsEquipment]: ένα εσωτερικό του κέντρου μας
  /// (2534) δεν προσφέρεται να δεθεί σε εταιρεία ή εξωτερική μονάδα από καμία
  /// γρήγορη καταχώρηση (απόφαση 12/12/2026). Το πεδίο δουλεύει κανονικά — η
  /// κλήση καταγράφεται με τον αριθμό. Οι [rules] δίνουν τη γνώση «τι είναι
  /// εσωτερικό»· πριν φορτωθούν ισχύουν οι προεπιλογές, όπως παντού.
  ///
  /// Χωρίς κατάλογο δεν ξέρουμε είδος και δεν εμποδίζουμε τίποτα.
  bool departmentAcceptsPhone(
    LookupService? lookup, {
    CatalogValidationRules rules = const CatalogValidationRules(),
  }) {
    final phone = selectedPhone?.trim() ?? '';
    if (lookup == null || phone.isEmpty) return true;
    final departmentId =
        selectedDepartmentId ??
        lookup.findDepartmentByName(departmentText.trim())?.id ??
        selectedCaller?.departmentId;
    return departmentKindAcceptsPhones(
      kind: lookup.departmentKindById(departmentId),
      phones: PhoneListParser.splitPhones(phone),
      rules: rules,
    );
  }

  /// True όταν υπάρχει ήδη γνωστός χρήστης και τουλάχιστον ένα από Τηλέφωνο/Εξοπλισμό έχει τιμή και δεν είναι συσχετισμένο.
  bool needsExistingCallerAssociation(
    LookupService? lookup, {
    CatalogValidationRules rules = const CatalogValidationRules(),
  }) {
    if (selectedCaller == null) return false;
    final phoneFilled = selectedPhone?.trim().isNotEmpty == true;
    final equipmentFilled = equipmentText.trim().isNotEmpty;
    if (!phoneFilled && !equipmentFilled) return false;

    final needsPhone =
        phoneFilled &&
        !hasPhoneAssociation(lookup) &&
        departmentAcceptsPhone(lookup, rules: rules);
    final needsEquipment =
        equipmentFilled &&
        !hasEquipmentAssociation(lookup) &&
        departmentAcceptsEquipment(lookup);

    return needsPhone || needsEquipment;
  }

  /// True όταν δεν υπάρχει επιλεγμένος χρήστης από τη βάση, υπάρχει ρητό όνομα καλούντα
  /// και υπάρχει τουλάχιστον ένα στοιχείο προς καταχώρηση (τηλέφωνο ή εξοπλισμός ή τμήμα).
  bool get needsNewCallerCreation =>
      selectedCaller == null &&
      hasExplicitCallerText &&
      (hasPhoneInput || hasEquipmentInput || departmentText.trim().isNotEmpty);

  bool get needsOrphanDepartmentQuickAdd =>
      selectedCaller == null &&
      !hasExplicitCallerText &&
      departmentText.trim().isNotEmpty &&
      (hasPhoneInput || hasEquipmentInput);

  /// True μόνο όταν υπάρχει πραγματική ανάγκη shared καταχώρησης orphan
  /// (όχι όταν τα στοιχεία υπάρχουν ήδη στο ίδιο τμήμα χωρίς σύγκρουση).
  bool needsOrphanDepartmentQuickAddResolved(
    LookupService? lookup, {
    CatalogValidationRules rules = const CatalogValidationRules(),
  }) {
    if (!needsOrphanDepartmentQuickAdd) return false;
    if (lookup == null) return true;
    final flags = orphanNeedsSharedFlags(lookup, rules: rules);
    return flags.phoneNeedsShared || flags.equipmentNeedsShared;
  }

  /// Τι ακριβώς θα γραφτεί από τη γρήγορη καταχώρηση ορφανών.
  ///
  /// **Μοναδικό σημείο κρίσης**: το ίδιο αποτέλεσμα αποφασίζει αν θα προσφερθεί
  /// η καταχώρηση, τι υπόσχεται το μήνυμα και τι εκτελείται στη βάση. Όποιος
  /// ξαναϋπολόγιζε την ίδια ερώτηση μόνος του έχανε τον φρουρό του Είδους: το
  /// τηλέφωνο δικαιολογούσε τη ροή και το μηχάνημα περνούσε μαζί σε εταιρεία.
  ({bool phoneNeedsShared, bool equipmentNeedsShared}) orphanNeedsSharedFlags(
    LookupService lookup, {
    CatalogValidationRules rules = const CatalogValidationRules(),
  }) {
    final deptText = departmentText.trim();
    final departmentId =
        selectedDepartmentId ?? lookup.findDepartmentByName(deptText)?.id;
    final phone = selectedPhone?.trim();
    final equipmentCode = equipmentText.trim().isEmpty
        ? null
        : equipmentText.trim();

    final phoneNeedsShared =
        phone != null &&
        phone.isNotEmpty &&
        departmentAcceptsPhone(lookup, rules: rules) &&
        (() {
          final usage = lookup.checkPhoneUsage(phone);
          if (usage.hasUserOwners) {
            return _ownedUsageNeedsSharedForDepartment(
              itemDepartmentId: usage.departmentId,
              ownerDepartmentIds: usage.ownerDepartmentIds,
              formDepartmentId: departmentId,
            );
          }
          if (departmentId == null) return true;
          return usage.departmentId != departmentId;
        })();

    final equipmentNeedsShared =
        equipmentCode != null &&
        departmentAcceptsEquipment(lookup) &&
        (() {
          final usage = lookup.checkEquipmentUsage(equipmentCode);
          if (usage.hasUserOwners) {
            return _ownedUsageNeedsSharedForDepartment(
              itemDepartmentId: usage.departmentId,
              ownerDepartmentIds: usage.ownerDepartmentIds,
              formDepartmentId: departmentId,
            );
          }
          if (departmentId == null) return true;
          return usage.departmentId != departmentId;
        })();

    return (
      phoneNeedsShared: phoneNeedsShared,
      equipmentNeedsShared: equipmentNeedsShared,
    );
  }

  static bool _ownedUsageNeedsSharedForDepartment({
    required int? itemDepartmentId,
    required List<int> ownerDepartmentIds,
    required int? formDepartmentId,
  }) {
    final known = <int>{};
    if (itemDepartmentId != null) known.add(itemDepartmentId);
    known.addAll(ownerDepartmentIds);
    if (formDepartmentId == null) return true;
    return !known.contains(formDepartmentId);
  }

  /// Το κουμπί `+` εμφανίζεται είτε για νέα συσχέτιση σε υπάρχοντα χρήστη είτε για δημιουργία νέου καλούντα.
  bool needsAssociation(
    LookupService? lookup, {
    CatalogValidationRules rules = const CatalogValidationRules(),
  }) =>
      needsExistingCallerAssociation(lookup, rules: rules) ||
      needsNewCallerCreation ||
      needsOrphanDepartmentQuickAddResolved(lookup, rules: rules) ||
      hasPendingDepartmentChange;

  bool get hasPendingDepartmentChange {
    final caller = selectedCaller;
    if (caller?.id == null) return false;
    final nextText = departmentText.trim();
    if (nextText.isEmpty) return false;

    final nextDepartmentId = selectedDepartmentId;
    if (nextDepartmentId != null) {
      return nextDepartmentId != caller!.departmentId;
    }

    // Επιτρέπει “νέο” τμήμα που δεν υπάρχει στη βάση (άρα δεν έχει id ακόμη).
    // Αποφεύγουμε false positives με κανονικοποίηση.
    final oldText = (caller!.departmentName ?? '').trim();
    final oldNorm = SearchTextNormalizer.normalizeForSearch(oldText);
    final nextNorm = SearchTextNormalizer.normalizeForSearch(nextText);
    if (nextNorm.isEmpty) return false;
    return nextNorm != oldNorm;
  }

  String? pendingDepartmentChangeTooltip(LookupService? lookup) {
    if (!hasPendingDepartmentChange) return null;
    final caller = selectedCaller;
    final nextDepartmentText = departmentText.trim();
    final oldDepartment = caller?.departmentName?.trim();
    final oldText = (oldDepartment == null || oldDepartment.isEmpty)
        ? 'Χωρίς τμήμα'
        : oldDepartment;
    final targetDeptExists =
        lookup?.findDepartmentByName(nextDepartmentText)?.id != null;
    final newDeptSuffix = targetDeptExists == true ? '' : ' (νέο τμήμα)';
    final callerName = caller?.name?.trim().isNotEmpty == true
        ? caller!.name!.trim()
        : normalizedCallerDisplayText;
    return 'Αλλαγή τμήματος για $callerName: '
        '$oldText → $nextDepartmentText$newDeptSuffix';
  }

  /// Πράσινο: νέος καλούντας ή orphans σε τμήμα που δεν υπάρχει ακόμη στη βάση (όλα νέα).
  /// Πορτοκαλί: υπάρχων καλούντας (ενημέρωση/συσχέτιση/αλλαγή τμήματος) ή νέα καταχώρηση που «δένει»
  /// σε υπάρχον τμήμα (εμπλουτισμός τμήματος με τηλέφωνο/εξοπλισμό).
  Color associationColor(LookupService? lookup) {
    if (selectedCaller != null) {
      return Colors.orange;
    }
    if (needsOrphanDepartmentQuickAdd || needsNewCallerCreation) {
      if (needsOrphanDepartmentQuickAdd && lookup != null) {
        final phone = selectedPhone?.trim();
        final equipmentCode = equipmentText.trim();
        var involvesOwnedElement = false;
        if (phone != null && phone.isNotEmpty) {
          if (lookup.checkPhoneUsage(phone).hasUserOwners) {
            involvesOwnedElement = true;
          }
        }
        if (!involvesOwnedElement && equipmentCode.isNotEmpty) {
          if (lookup.checkEquipmentUsage(equipmentCode).hasUserOwners) {
            involvesOwnedElement = true;
          }
        }
        if (involvesOwnedElement) return Colors.orange;
      }
      final d = departmentText.trim();
      final deptExists =
          d.isNotEmpty && lookup?.findDepartmentByName(d)?.id != null;
      return deptExists ? Colors.orange : Colors.green;
    }
    return Colors.green;
  }

  /// Η λέξη του «+»: «Προσθήκη» όταν δημιουργείται έστω και κάτι καινούριο,
  /// «Μεταβολή» όταν αλλάζουν **μόνο** σχέσεις ανάμεσα σε όσα υπάρχουν ήδη.
  ///
  /// Η μικτή περίπτωση (νέο στοιχείο μαζί με αλλαγή σχέσεων) είναι
  /// «Προσθήκη»: το σκέλος που αγγίζει ξένα δεδομένα ρωτιέται ούτως ή άλλως
  /// ρητά πριν γίνει. Το χρώμα μένει ξεχωριστή διάσταση ([associationColor]).
  String associationLabel(
    LookupService? lookup, {
    CatalogValidationRules rules = const CatalogValidationRules(),
  }) => _associationCreatesSomething(lookup, rules) ? 'Προσθήκη' : 'Μεταβολή';

  bool _associationCreatesSomething(
    LookupService? lookup,
    CatalogValidationRules rules,
  ) {
    // Χωρίς κατάλογο δεν ξέρουμε τι υπάρχει: η συνηθισμένη λέξη.
    if (lookup == null || needsNewCallerCreation) return true;
    final phone = selectedPhone?.trim() ?? '';
    final equipment = equipmentText.trim();
    final department = departmentText.trim();

    bool phoneIsNew() {
      final usage = lookup.checkPhoneUsage(phone);
      return !usage.hasUserOwners && !usage.hasDepartmentLocation;
    }

    bool equipmentIsNew() => lookup.findEquipmentByCode(equipment) == null;
    bool departmentIsNew() =>
        department.isNotEmpty &&
        lookup.findDepartmentByName(department) == null;

    final phoneAccepted = departmentAcceptsPhone(lookup, rules: rules);
    if (selectedCaller == null) {
      // Γρήγορη προσθήκη σε τμήμα χωρίς καλούντα.
      return (phone.isNotEmpty && phoneAccepted && phoneIsNew()) ||
          (equipment.isNotEmpty && equipmentIsNew()) ||
          departmentIsNew();
    }
    // Ίδια κριτήρια με τη συσχέτιση: μετρά μόνο ό,τι πρόκειται να γραφτεί.
    final linksPhone =
        phone.isNotEmpty && !hasPhoneAssociation(lookup) && phoneAccepted;
    final linksEquipment =
        equipment.isNotEmpty &&
        !hasEquipmentAssociation(lookup) &&
        departmentAcceptsEquipment(lookup);
    return (linksPhone && phoneIsNew()) ||
        (linksEquipment && equipmentIsNew()) ||
        (hasPendingDepartmentChange && departmentIsNew());
  }

  /// Τι ακριβώς θα συμβεί είτε για υπάρχοντα χρήστη είτε για νέο καλούντα.
  String? associationTooltip(
    LookupService? lookup, {
    CatalogValidationRules rules = const CatalogValidationRules(),
  }) {
    if (!needsAssociation(lookup, rules: rules)) return null;
    final phoneFilled =
        hasPhoneInput && departmentAcceptsPhone(lookup, rules: rules);
    // Ό,τι δεν πρόκειται να γραφτεί δεν υπόσχεται το μήνυμα του κουμπιού.
    final equipmentFilled =
        hasEquipmentInput && departmentAcceptsEquipment(lookup);

    if (needsNewCallerCreation) {
      // Για νέο καλούντα συσχετίζεται ό,τι υπάρχει στη φόρμα (η τιμή
      // του πεδίου είναι η αλήθεια, ανεξάρτητα από το πώς αποκτήθηκε).
      final parts = <String>[];
      if (phoneFilled) parts.add('τηλέφωνο ${selectedPhone!.trim()}');
      if (equipmentFilled) parts.add('εξοπλισμό ${equipmentText.trim()}');

      final base = parts.isEmpty
          ? 'Προσθήκη νέου καλούντος: $normalizedCallerDisplayText'
          : 'Προσθήκη νέου καλούντος: $normalizedCallerDisplayText με ${parts.join(' και ')}';

      final deptText = departmentText.trim();
      if (deptText.isEmpty) return base;

      final deptExists = lookup?.findDepartmentByName(deptText)?.id != null;
      final deptPart = deptExists
          ? 'στο τμήμα $deptText'
          : 'στο τμήμα $deptText (νέο τμήμα)';

      return '$base $deptPart';
    }

    if (needsOrphanDepartmentQuickAddResolved(lookup, rules: rules)) {
      final deptText = departmentText.trim();
      final deptExists = lookup?.findDepartmentByName(deptText)?.id != null;
      final deptPart = deptExists
          ? 'Καταχώριση ως κοινόχρηστων στο τμήμα $deptText'
          : 'Καταχώριση ως κοινόχρηστων στο τμήμα $deptText (νέο τμήμα)';

      final parts = <String>[];
      if (lookup != null) {
        final flags = orphanNeedsSharedFlags(lookup, rules: rules);
        if (flags.phoneNeedsShared) {
          parts.add('το τηλέφωνο ${selectedPhone!.trim()}');
        }
        if (flags.equipmentNeedsShared) {
          parts.add('ο εξοπλισμός ${equipmentText.trim()}');
        }
      } else {
        // Fallback όταν δεν υπάρχει lookup: δεν μπορούμε να ξέρουμε
        // με βεβαιότητα ποια πεδία θα ενημερωθούν στη βάση.
        if (phoneFilled) parts.add('το τηλέφωνο ${selectedPhone!.trim()}');
        if (equipmentFilled) parts.add('ο εξοπλισμός ${equipmentText.trim()}');
      }

      return '$deptPart: ${parts.join(' και ')}';
    }

    final name = selectedCaller?.name?.trim();
    final card = (name == null || name.isEmpty)
        ? 'στην καρτέλα του καλούντος'
        : 'στην καρτέλα του/της $name';
    final parts = <String>[];
    if (phoneFilled && !hasPhoneAssociation(lookup)) {
      parts.add('το τηλέφωνο ${selectedPhone!.trim()}');
    }
    if (equipmentFilled && !hasEquipmentAssociation(lookup)) {
      parts.add('ο εξοπλισμός ${equipmentText.trim()}');
    }
    final base = parts.isEmpty
        ? null
        : 'Προσθήκη $card: ${parts.join(' και ')}';
    final departmentPart = pendingDepartmentChangeTooltip(lookup);
    if (base == null) return departmentPart;
    if (departmentPart == null) return base;
    // Δεύτερη γραμμή για την αλλαγή τμήματος, ώστε το tooltip
    // να μην γίνεται υπερβολικά μακρύ σε μία μόνο σειρά.
    return '$base\n$departmentPart';
  }

  /// True όταν μπορεί να γίνει υποβολή κλήσης: εσωτερικό με τουλάχιστον ένα ψηφίο
  /// και χωρίς χαρακτήρες γράμματος (π.χ. `210-LAB` μένει ανενεργό).
  bool get canSubmitCall {
    final raw = selectedPhone?.trim() ?? '';
    if (raw.isEmpty) return false;
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return false;
    if (RegExp(r'[A-Za-zΑ-Ωα-ω]').hasMatch(raw)) return false;
    return true;
  }

  SmartEntitySelectorState copyWith({
    String? selectedPhone,
    bool clearSelectedPhone = false,
    UserModel? selectedCaller,
    bool clearSelectedCaller = false,
    EquipmentModel? selectedEquipment,
    bool clearSelectedEquipment = false,
    String? phoneError,
    bool clearPhoneError = false,
    List<String>? recentPhones,
    List<String>? phoneCandidates,
    bool clearPhoneCandidates = false,
    List<UserModel>? callerCandidates,
    bool clearCallerCandidates = false,
    List<EquipmentModel>? equipmentCandidates,
    bool clearEquipmentCandidates = false,
    bool? isPhoneAmbiguous,
    bool? isEquipmentAmbiguous,
    bool? callerNoMatch,
    bool? equipmentNoMatch,
    bool? hasAnyContent,
    String? equipmentText,
    String? callerDisplayText,
    String? departmentText,
    int? selectedDepartmentId,
    bool clearSelectedDepartmentId = false,
    Map<SelectorField, List<FieldConflict>>? conflicts,
    bool clearConflicts = false,
    List<SelectorField>? identificationOrder,
    bool clearIdentificationOrder = false,
    Map<SelectorField, FieldAutofill>? autofills,
  }) {
    return SmartEntitySelectorState(
      selectedPhone: clearSelectedPhone
          ? null
          : (selectedPhone ?? this.selectedPhone),
      selectedCaller: clearSelectedCaller
          ? null
          : (selectedCaller ?? this.selectedCaller),
      selectedEquipment: clearSelectedEquipment
          ? null
          : (selectedEquipment ?? this.selectedEquipment),
      phoneError: clearPhoneError ? null : (phoneError ?? this.phoneError),
      recentPhones: recentPhones ?? this.recentPhones,
      phoneCandidates: clearPhoneCandidates
          ? []
          : (phoneCandidates ?? this.phoneCandidates),
      callerCandidates: clearCallerCandidates
          ? []
          : (callerCandidates ?? this.callerCandidates),
      equipmentCandidates: clearEquipmentCandidates
          ? []
          : (equipmentCandidates ?? this.equipmentCandidates),
      isPhoneAmbiguous: isPhoneAmbiguous ?? this.isPhoneAmbiguous,
      isEquipmentAmbiguous: isEquipmentAmbiguous ?? this.isEquipmentAmbiguous,
      callerNoMatch: callerNoMatch ?? this.callerNoMatch,
      equipmentNoMatch: equipmentNoMatch ?? this.equipmentNoMatch,
      hasAnyContent: hasAnyContent ?? this.hasAnyContent,
      equipmentText: equipmentText ?? this.equipmentText,
      callerDisplayText: callerDisplayText ?? this.callerDisplayText,
      departmentText: departmentText ?? this.departmentText,
      selectedDepartmentId: clearSelectedDepartmentId
          ? null
          : (selectedDepartmentId ?? this.selectedDepartmentId),
      conflicts: clearConflicts ? const {} : (conflicts ?? this.conflicts),
      identificationOrder: clearIdentificationOrder
          ? const []
          : (identificationOrder ?? this.identificationOrder),
      autofills: autofills ?? this.autofills,
    );
  }

  SmartEntitySelectorState copyWithClearSelections() {
    return copyWith(
      clearSelectedPhone: true,
      clearSelectedCaller: true,
      clearSelectedEquipment: true,
      clearPhoneError: true,
      clearPhoneCandidates: true,
      clearCallerCandidates: true,
      clearEquipmentCandidates: true,
      isPhoneAmbiguous: false,
      isEquipmentAmbiguous: false,
      callerNoMatch: false,
      equipmentNoMatch: false,
      hasAnyContent: false,
      equipmentText: '',
      callerDisplayText: '',
      departmentText: '',
      clearSelectedDepartmentId: true,
      clearConflicts: true,
      clearIdentificationOrder: true,
      autofills: const {},
    );
  }
}

class OrphanQuickAddResult {
  const OrphanQuickAddResult({
    required this.requiresConfirmation,
    required this.message,
    this.successMessage,
  }) : failed = false;

  /// Η καταχώρηση σταμάτησε στη μέση· το [message] λέει γιατί και
  /// ανακοινώνεται όπως το μήνυμα επιτυχίας.
  const OrphanQuickAddResult.failed(this.message)
    : requiresConfirmation = false,
      successMessage = null,
      failed = true;

  final bool requiresConfirmation;
  final String message;
  final String? successMessage;
  final bool failed;
}
