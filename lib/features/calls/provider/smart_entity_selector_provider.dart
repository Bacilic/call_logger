import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// Μόνο για τον τύπο [DatabaseExecutor] στις υπογραφές — καμία εκτέλεση SQL εδώ.
import 'package:sqflite_common/sqflite.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/directory_support.dart';
import '../../../core/services/lookup_service.dart';
import '../../../core/utils/phone_list_parser.dart';
import '../../../core/utils/search_text_normalizer.dart';
import 'conflict_engine.dart';
import 'lookup_provider.dart';
import '../models/equipment_model.dart';
import '../models/user_model.dart';
import '../../directory/models/department_model.dart';
import '../../tasks/models/task.dart';
import 'smart_entity_selector_association.dart';
import 'smart_entity_selector_lookups.dart';
import '../models/call_model.dart';
import 'smart_entity_selector_state.dart';
import 'quick_add_undo_record.dart';

export 'smart_entity_selector_state.dart';

/// Notifier για τον έξυπνο επιλογέα: update/clear, recentPhones, clearAfterSubmit.
/// Focus και controllers ανήκουν στο widget· το notifier δουλεύει μόνο με state.
///
/// Σύνθεση: τα lookups/autofill ζουν στο [SmartEntitySelectorLookups] και οι
/// συσχετίσεις/γρήγορες εκκρεμότητες στο [SmartEntitySelectorAssociation] —
/// ανεξάρτητες κλάσεις που δουλεύουν πάνω στην κατάσταση μέσω των γεφυρών.
class SmartEntitySelectorNotifier extends Notifier<SmartEntitySelectorState> {
  /// Συνεργάτης lookups/autofill (τηλέφωνο, καλών, εξοπλισμός, τμήμα).
  late final SmartEntitySelectorLookups lookups = SmartEntitySelectorLookups(
    this,
  );

  /// Συνεργάτης συσχετίσεων / quick-add / γρήγορων εκκρεμοτήτων.
  late final SmartEntitySelectorAssociation association =
      SmartEntitySelectorAssociation(this);

  // ─── Γέφυρες για τους συνεργάτες (state/ref του Notifier είναι protected) ───

  /// Πρόσβαση κατάστασης χωρίς `ref` — όχι για widgets.
  ///
  /// Τη χρησιμοποιούν οι συνεργάτες του επιλογέα και οι γέφυρες των controllers
  /// κλήσης, που τρέχουν πέρα από διαλόγους και δεν μπορούν να στηριχτούν σε
  /// widget που μπορεί να έχει ξηλωθεί μέχρι να τελειώσουν.
  SmartEntitySelectorState get selectorState => state;
  set selectorState(SmartEntitySelectorState value) => state = value;

  /// Ref για τους συνεργάτες του επιλογέα — όχι για widgets.
  Ref get selectorRef => ref;

  /// Φρουρός επανεισόδου για τα entity lookups. **Ποτέ δεν τίθεται χειροκίνητα**
  /// — μόνο μέσα από την [runExclusiveLookup], που κρατά η ίδια το ζευγάρωμα.
  bool _isFillingFromLookup = false;

  bool get isFillingFromLookup => _isFillingFromLookup;

  int _phoneLookupGeneration = 0;

  int get phoneLookupGeneration => _phoneLookupGeneration;
  int bumpPhoneLookupGeneration() => ++_phoneLookupGeneration;

  static const int criticalTaskPriority = 2;
  static const int _maxRecentPhones = 20;

  /// Έως ένα quick task ανά κύκλο φόρμας· set μόνο μετά επιτυχή insert.
  int? associationQuickTaskId;

  /// Τι γέννησε η ΤΕΛΕΥΤΑΙΑ γρήγορη καταχώρηση — η προσφορά αναίρεσης.
  ///
  /// Ζει όσο η στιγμή: κάθε νέα καταχώρηση την αντικαθιστά, η υποβολή της
  /// κλήσης και ο μηδενισμός του κύκλου τη σβήνουν. Δεν ταξιδεύει στην
  /// εκκρεμότητα — εκείνη ζει μέρες, και μια αναίρεση τριών ημερών θα έσβηνε
  /// τμήμα που στο μεταξύ απέκτησε ανθρώπους.
  QuickAddUndoRecord lastQuickAddUndo = QuickAddUndoRecord.empty;

  /// True μετά πράσινο (+) που δημιούργησε καλόντα χωρίς τηλέφωνο — το πρώτο
  /// πληκτρολόγημα τηλεφώνου συμπληρώνει, όχι νέο lookup.
  bool callerAwaitingPhoneAssociation = false;

  /// Εκτελεί ένα entity lookup ως **αποκλειστική** ενέργεια και εγγυάται τον
  /// επανυπολογισμό των δεικτών στο τέλος — ακόμη και σε σφάλμα.
  ///
  /// Αντικαθιστά το χειροκίνητο μοτίβο «σήκωσε σημαία → try → finally κατέβασε
  /// σημαία → ξαναϋπολόγισε», όπου ο καλούντας μπορούσε να ξεχάσει το μισό.
  /// Όσο τρέχει ένα lookup, κάθε **φωλιασμένη** κλήση επιστρέφει αμέσως `false`
  /// χωρίς να μπει καν στο `try` — οπότε κανένα εσωτερικό `finally` δεν μπορεί
  /// να κατεβάσει πρόωρα τη σημαία του εξωτερικού.
  ///
  /// [anchorCandidate] = το πεδίο που επικύρωσε ο χρήστης, ως υποψήφια άγκυρα
  /// (§Α.6)· `null` όταν το lookup δεν προέρχεται από ενέργεια χρήστη.
  ///
  /// [onBeforeRecompute] = τακτοποίηση καταστάσεων (π.χ. αποκατάσταση λιστών
  /// υποψηφίων) που πρέπει να έχει ολοκληρωθεί **πριν** διαβαστεί η κατάσταση
  /// για τον υπολογισμό των δεικτών.
  bool runExclusiveLookup(
    SelectorField? anchorCandidate,
    void Function() body, {
    void Function()? onBeforeRecompute,
  }) {
    if (_isFillingFromLookup) return false;
    _isFillingFromLookup = true;
    try {
      body();
    } finally {
      onBeforeRecompute?.call();
      _recomputeConflicts(
        anchorCandidate,
        ref.read(lookupServiceProvider).value?.service,
      );
      _isFillingFromLookup = false;
    }
    return true;
  }

  /// Παράγωγες εγγραφές audit πριν το id κλήσης/εκκρεμότητας (καλωδίωση Φάσης 3).
  final PendingAuditOriginRows _pendingAuditOriginRows =
      PendingAuditOriginRows();

  static const Set<String> _kMainAuditActionsWithoutOrigin = {
    'ΔΗΜΙΟΥΡΓΙΑ ΚΛΗΣΗΣ',
    'ΔΗΜΙΟΥΡΓΙΑ ΕΚΚΡΕΜΟΤΗΤΑΣ',
  };

  /// Προωθεί στο repository — το SQL ζει στο `core/database/`.
  Future<int> maxAuditLogId(DatabaseExecutor executor) =>
      PendingAuditOriginRows.maxAuditLogId(executor);

  /// Καταγράφει νέες παράγωγες εγγραφές audit μετά από associate (όχι κύριες κλήσης/εκκρεμότητας).
  Future<void> trackDerivativeAuditsSince(int sinceId) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await PendingAuditOriginRows.auditRowsSince(db, sinceId);
    for (final row in rows) {
      final action = (row['action'] as String?)?.trim() ?? '';
      if (_kMainAuditActionsWithoutOrigin.contains(action)) continue;
      _pendingAuditOriginRows.track(row['id'] as int?);
    }
  }

  /// Εφαρμόζει «από κλήση #N» στις εκκρεμείς παράγωγες εγγραφές (μέσα σε transaction submit).
  Future<void> stampPendingAuditOriginsForCall(
    DatabaseExecutor txn,
    int callId,
  ) async {
    if (_pendingAuditOriginRows.isEmpty) return;
    await _pendingAuditOriginRows.applyOriginSuffix(
      txn,
      DirectorySupport.auditOriginSuffixFromCall(callId),
    );
  }

  /// Εφαρμόζει «από εκκρεμότητα #N» στις εκκρεμείς παράγωγες εγγραφές.
  Future<void> stampPendingAuditOriginsForTask(
    DatabaseExecutor txn,
    int taskId,
  ) async {
    if (_pendingAuditOriginRows.isEmpty) return;
    await _pendingAuditOriginRows.applyOriginSuffix(
      txn,
      DirectorySupport.auditOriginSuffixFromTask(taskId),
    );
  }

  void clearPendingAuditOrigins() => _pendingAuditOriginRows.clear();

  // ─── Δείκτες σύγκρουσης: μετάφραση state → ConflictEngine → state ───
  // Εδώ **δεν** ζει κανένας κανόνας σύγκρουσης — οι κανόνες ζουν στη μηχανή,
  // ώστε να είναι τεστάριστοι χωρίς provider.

  /// Τα ψηφία του πεδίου τηλεφώνου — κανονικοποιημένη μορφή για κάθε σύγκριση.
  String _phoneDigitsOfState() =>
      state.selectedPhone?.replaceAll(RegExp(r'[^0-9]'), '').trim() ?? '';

  ConflictSnapshot _snapshotOfState() => ConflictSnapshot(
    phoneDigits: _phoneDigitsOfState(),
    caller: state.selectedCaller,
    callerText: state.callerDisplayText,
    departmentId: state.selectedDepartmentId,
    departmentText: state.departmentText,
    equipment: state.selectedEquipment,
    equipmentText: state.equipmentText,
  );

  /// Νέα σειρά επικύρωσης: κρατά όσα πεδία παραμένουν **συμπληρωμένα**
  /// με την αρχική τους σειρά και προσθέτει στο τέλος το [committed] — το πεδίο
  /// που μόλις επικύρωσε ο χρήστης.
  ///
  /// Δεν απαιτείται το πεδίο να υπάρχει στη βάση. Πεδία που γέμισαν με autofill
  /// δεν φτάνουν ποτέ εδώ ως [committed], άρα δεν γίνονται ποτέ άγκυρα.
  List<SelectorField> _nextCommitOrder(
    SelectorField? committed,
    Set<SelectorField> filled,
  ) {
    final next = state.identificationOrder
        .where(filled.contains)
        .toList(growable: true);
    if (committed != null &&
        filled.contains(committed) &&
        !next.contains(committed)) {
      next.add(committed);
    }
    return next;
  }

  /// Επανυπολογισμός **όλων** των δεικτών εξ αρχής.
  ///
  /// Το [committed] δεν συμμετέχει στον υπολογισμό των σχέσεων — χρησιμεύει
  /// **μόνο** ως υποψήφια άγκυρα (§Α.6). Ίδιο state ⇒ ίδιοι δείκτες, όποιο κι
  /// αν είναι το [committed] (§Α.3, κανόνας ανεξαρτησίας από την εστίαση).
  void _recomputeConflicts(SelectorField? committed, LookupService? lookup) {
    if (lookup == null) {
      if (state.conflicts.isNotEmpty) {
        state = state.copyWith(clearConflicts: true);
      }
      return;
    }
    final result = ConflictEngine(
      snapshot: _snapshotOfState(),
      lookup: lookup,
    ).run();
    final order = _nextCommitOrder(committed, result.filledFields);
    state = state.copyWith(
      conflicts: result.conflicts,
      clearConflicts: result.conflicts.isEmpty,
      identificationOrder: order,
      clearIdentificationOrder: order.isEmpty,
    );
  }

  /// Επανυπολογισμός χωρίς νέα υποψήφια άγκυρα — για φόρτωση έτοιμης φόρμας
  /// (Ιστορικό/Εκκρεμότητες, §Α.6) όπου κανένα πεδίο δεν επικυρώθηκε.
  void _refreshConflictsWithoutAnchor() {
    _recomputeConflicts(null, ref.read(lookupServiceProvider).value?.service);
  }

  // ─── Αντιπρόσωποι προς τους συνεργάτες (σταθερό API για τα widgets) ───

  void performPhoneLookup(String phone) => lookups.performPhoneLookup(phone);

  /// Lookup εξοπλισμού για userId: 0 → no match hint, 1 → setEquipment, >1 → dropdown candidates.
  void performEquipmentLookup(int userId) =>
      lookups.performEquipmentLookup(userId);

  void performCallerLookup(String nameOrQuery, {String? phoneFieldDigits}) =>
      lookups.performCallerLookup(
        nameOrQuery,
        phoneFieldDigits: phoneFieldDigits,
      );

  void performEquipmentLookupByCode(String code) =>
      lookups.performEquipmentLookupByCode(code);

  Future<OrphanQuickAddResult?> quickAddOrphanToDepartment({
    bool forceSharedOnConflict = false,
  }) => association.quickAddOrphanToDepartment(
    forceSharedOnConflict: forceSharedOnConflict,
  );

  /// True όσο υπάρχει γρήγορη καταχώρηση που μπορεί να αναιρεθεί.
  bool get hasQuickAddUndoOffer => lastQuickAddUndo.isNotEmpty;

  /// Σβήνει την προσφορά χωρίς να αναιρέσει τίποτα — η καταχώρηση μένει.
  ///
  /// Την καλεί ό,τι κάνει την αναίρεση επικίνδυνη: η υποβολή της κλήσης (που
  /// πλέον αναφέρει τις νέες καρτέλες) και το κλείσιμο του κύκλου.
  void settleQuickAddUndoOffer() => lastQuickAddUndo = QuickAddUndoRecord.empty;

  Future<String?> undoLastQuickAdd() => association.undoLastQuickAdd();

  /// Το «+». Ό,τι κι αν έγραψε, η φόρμα άλλαξε (καλών, τμήμα, συνδέσεις)
  /// χωρίς να αλλάξει πεδίο — άρα οι δείκτες σύγκρουσης ξαναϋπολογίζονται
  /// εδώ, αλλιώς μένουν κόκκινα «!» για σχέσεις που μόλις φτιάχτηκαν.
  Future<String?> associateCurrentIfNeeded({
    bool updatePrimaryDepartment = false,
    BuildContext? context,
  }) async {
    final message = await association.associateCurrentIfNeeded(
      updatePrimaryDepartment: updatePrimaryDepartment,
      context: context,
    );
    if (ref.mounted) _refreshConflictsWithoutAnchor();
    return message;
  }

  bool computeHasAnyContent({
    String? phoneText,
    String? callerText,
    String? equipmentText,
    String? departmentText,
  }) {
    final phone =
        phoneText?.trim().isNotEmpty ??
        state.selectedPhone?.trim().isNotEmpty ??
        false;
    final caller =
        callerText?.trim().isNotEmpty ??
        state.callerDisplayText.trim().isNotEmpty;
    final equipment =
        equipmentText?.trim().isNotEmpty ??
        state.equipmentText.trim().isNotEmpty;
    final department =
        departmentText?.trim().isNotEmpty ??
        state.departmentText.trim().isNotEmpty;
    return phone ||
        caller ||
        equipment ||
        department ||
        state.selectedCaller != null ||
        state.selectedEquipment != null ||
        state.callerCandidates.isNotEmpty ||
        state.equipmentCandidates.isNotEmpty;
  }

  /// Κλήση μετά από Enter ή focus out· ενημερώνει hasAnyContent για εμφάνιση κουμπιού "Καθαρισμός όλων"
  /// και αποθηκεύει το equipmentText/departmentText. Το UI περνάει τις τρέχουσες τιμές πεδίων.
  /// Κρατά υπάρχουσα τιμή state όταν το UI περνάει κενό πεδίο πριν συγχρονιστεί με provider.
  static String _mergeTextFieldIntoState(
    String? fieldValue,
    String stateValue,
  ) {
    if (fieldValue == null) return stateValue;
    if (fieldValue.isEmpty && stateValue.trim().isNotEmpty) return stateValue;
    return fieldValue;
  }

  void checkContent({
    String? phoneText,
    String? callerText,
    String? equipmentText,
    String? departmentText,
  }) {
    final mergedEquipment = equipmentText != null
        ? _mergeTextFieldIntoState(equipmentText.trim(), state.equipmentText)
        : state.equipmentText;
    final mergedDepartment = _mergeTextFieldIntoState(
      departmentText,
      state.departmentText,
    );
    state = state.copyWith(
      hasAnyContent: computeHasAnyContent(
        phoneText: phoneText,
        callerText: callerText,
        equipmentText: equipmentText,
        departmentText: departmentText,
      ),
      equipmentText: mergedEquipment,
      // Στο departmentText κρατάμε το ακριβές input του χρήστη (με κενά),
      // ώστε να μην αφαιρούνται αυτόματα τα διαστήματα πληκτρολόγησης.
      departmentText: mergedDepartment,
    );
    // Αυτή η μέθοδος είναι **καθαρός συγχρονισμός κειμένου** και
    // καλείται και κατά την πληκτρολόγηση. Δεν αγγίζει ΠΟΤΕ τους δείκτες —
    // ούτε τους σβήνει (θα ήταν το Δ10) ούτε τους ξαναϋπολογίζει (θα εμφάνιζε
    // ✱ πριν την επικύρωση). Μόνο τα lookups του §Ζ.2 τα ξαναχτίζουν.
  }

  @override
  SmartEntitySelectorState build() {
    return SmartEntitySelectorState();
  }

  /// Φόρτωση πεδίων επιλογέα από υπάρχον `Task` (λειτουργία επεξεργασίας).
  Future<void> loadFromTask(Task task) async {
    final lookupBundle = await ref.read(lookupServiceProvider.future);
    if (!ref.mounted) return;
    final lookupService = lookupBundle.service;
    final user = task.callerId != null
        ? lookupService.findUserById(task.callerId)
        : null;

    final phoneRaw = task.phoneText?.trim();
    final phoneValue = phoneRaw != null && phoneRaw.isNotEmpty
        ? phoneRaw
        : null;

    final trimmedUserText = (task.userText ?? '').trim();
    final nameTrim = (user?.name ?? '').trim();
    final callerDisplayText = trimmedUserText.isNotEmpty
        ? trimmedUserText
        : nameTrim;

    final hasAnyContent =
        user != null ||
        phoneValue != null ||
        trimmedUserText.isNotEmpty ||
        (task.departmentText?.trim().isNotEmpty ?? false) ||
        (task.equipmentText?.trim().isNotEmpty ?? false);

    state = state.copyWith(
      selectedCaller: user,
      clearSelectedCaller: user == null,
      selectedPhone: phoneValue,
      clearSelectedPhone: phoneValue == null,
      callerDisplayText: callerDisplayText,
      departmentText: task.departmentText ?? '',
      equipmentText: task.equipmentText ?? '',
      hasAnyContent: hasAnyContent,
      clearPhoneCandidates: true,
      clearCallerCandidates: true,
      clearEquipmentCandidates: true,
      isPhoneAmbiguous: false,
      isEquipmentAmbiguous: false,
      callerNoMatch: false,
      equipmentNoMatch: false,
      clearIdentificationOrder: true,
    );
    // Κανένα πεδίο δεν επικυρώθηκε από τον χρήστη → καμία άγκυρα.
    // Οι δείκτες όμως υπολογίζονται: «ο υπάλληλος άλλαξε έκτοτε τμήμα» είναι
    // αληθινή και χρήσιμη πληροφορία.
    _refreshConflictsWithoutAnchor();
  }

  /// Φόρτωση πεδίων επιλογέα από υπάρχουσα `CallModel` (λειτουργία επεξεργασίας ιστορικού).
  ///
  /// Ακολουθεί το ίδιο pattern με `loadFromTask`: μόνο in-memory lookup cache και
  /// fallback σε snapshot κειμένων της κλήσης όταν οι συσχετισμένες οντότητες
  /// λείπουν ή είναι soft-deleted.
  Future<void> loadFromCall(CallModel call) async {
    final lookupBundle = await ref.read(lookupServiceProvider.future);
    if (!ref.mounted) return;
    final lookupService = lookupBundle.service;

    final user = call.callerId != null
        ? lookupService.findUserById(call.callerId)
        : null;

    final equipmentTextTrimmed = (call.equipmentText ?? '').trim();
    final equipment = equipmentTextTrimmed.isEmpty
        ? null
        : lookupService.findEquipmentsByCode(equipmentTextTrimmed).firstOrNull;

    final phoneRaw = call.phoneText?.trim();
    final phoneValue = phoneRaw != null && phoneRaw.isNotEmpty
        ? phoneRaw
        : null;

    final snapshotCaller = (call.callerText ?? '').trim();
    final callerDisplayText = snapshotCaller.isNotEmpty
        ? snapshotCaller
        : (user?.name ?? user?.fullNameWithDepartment ?? '').trim();

    final hasAnyContent =
        user != null ||
        equipment != null ||
        phoneValue != null ||
        snapshotCaller.isNotEmpty ||
        (call.departmentText?.trim().isNotEmpty ?? false) ||
        equipmentTextTrimmed.isNotEmpty;

    state = state.copyWith(
      selectedCaller: user,
      clearSelectedCaller: user == null,
      selectedEquipment: equipment,
      clearSelectedEquipment: equipment == null,
      selectedPhone: phoneValue,
      clearSelectedPhone: phoneValue == null,
      callerDisplayText: callerDisplayText,
      departmentText: call.departmentText ?? '',
      equipmentText: call.equipmentText ?? '',
      hasAnyContent: hasAnyContent,
      clearPhoneCandidates: true,
      clearCallerCandidates: true,
      clearEquipmentCandidates: true,
      isPhoneAmbiguous: false,
      isEquipmentAmbiguous: false,
      callerNoMatch: false,
      equipmentNoMatch: false,
      clearIdentificationOrder: true,
    );
    // Φορτωμένη φόρμα → δείκτες ναι, άγκυρα όχι.
    _refreshConflictsWithoutAnchor();
  }

  void updatePhone(String? value) {
    if (value == state.selectedPhone && state.selectedCaller != null) return;
    if (_isFillingFromLookup) {
      state = state.copyWith(
        selectedPhone: value,
        clearSelectedPhone: value == null,
        clearPhoneError: true,
        clearPhoneCandidates: true,
      );
      return;
    }
    // Πρώτο τηλέφωνο μετά πράσινο (+) χωρίς τηλέφωνο: συμπλήρωση συσχέτισης.
    final committedCallerId = state.selectedCaller?.id;
    final phoneFieldWasEmpty =
        state.selectedPhone == null || state.selectedPhone!.trim().isEmpty;
    if (committedCallerId != null &&
        callerAwaitingPhoneAssociation &&
        phoneFieldWasEmpty &&
        value != null &&
        value.trim().isNotEmpty) {
      state = state.copyWith(
        selectedPhone: value,
        clearSelectedPhone: false,
        clearPhoneError: true,
        clearPhoneCandidates: true,
        isPhoneAmbiguous: false,
      );
      callerAwaitingPhoneAssociation = false;
      return;
    }
    // Ό,τι είχε συμπληρώσει ο προηγούμενος αριθμός φεύγει με το πρώτο
    // πλήκτρο — πριν λυθεί ο δεσμός με τον καλούντα παρακάτω.
    lookups.dropStaleAutofills(phone: value ?? '');
    final preserveEquipment = lookups.hasManualEquipmentSelection;
    state = state.copyWith(
      selectedPhone: value,
      clearSelectedPhone: value == null,
      clearPhoneError: true,
      clearPhoneCandidates: true,
    );
    // Η πληκτρολόγηση δεν αγγίζει δείκτες. Το **άδειασμα** όμως είναι
    // οριστική μεταβολή τιμής, οπότε οι σχέσεις ξαναχτίζονται χωρίς το πεδίο.
    state = state.copyWith(
      clearCallerCandidates: true,
      clearSelectedCaller: true,
      clearEquipmentCandidates: true,
      clearSelectedEquipment: !preserveEquipment,
      isPhoneAmbiguous: false,
      isEquipmentAmbiguous: false,
      callerNoMatch: false,
      equipmentNoMatch: false,
    );
    if (value == null || value.trim().isEmpty) {
      // Όσο το τμήμα μένει συμπληρωμένο, κάθε άδειο πεδίο ξαναδείχνει τους
      // υποψήφιους του τμήματος — και ο καλών, του οποίου η λίστα μόλις
      // καθαρίστηκε παραπάνω.
      final lookupForRestore = ref.read(lookupServiceProvider).value?.service;
      lookups.restoreDepartmentPhoneCandidatesIfNeeded(lookupForRestore);
      lookups.restoreDepartmentCallerCandidatesIfNeeded(lookupForRestore);
      if (!preserveEquipment) {
        lookups.restoreDepartmentEquipmentCandidatesIfNeeded(lookupForRestore);
      }
      _refreshConflictsWithoutAnchor();
    }
  }

  /// Ρητή επιλογή τηλεφώνου από λίστα προτάσεων (Autocomplete/Search).
  /// Δεν κάνει destructive reset caller/equipment και κρατά ως source την επιλογή λίστας.
  void setPhone(String phone) {
    final trimmed = phone.trim();
    if (trimmed.isEmpty) {
      updatePhone(null);
      return;
    }
    state = state.copyWith(
      selectedPhone: trimmed,
      clearSelectedPhone: false,
      clearPhoneError: true,
      clearPhoneCandidates: true,
      isPhoneAmbiguous: false,
    );
  }

  List<String> _recentPhonesWithPhoneBumped(String trimmed) {
    final list = List<String>.from(state.recentPhones);
    list.remove(trimmed);
    list.insert(0, trimmed);
    if (list.length > _maxRecentPhones) {
      list.length = _maxRecentPhones;
    }
    return list;
  }

  /// Επιλογή τηλεφώνου από τη λίστα `phoneCandidates` (ήδη γνωστός καλούντας).
  /// Δεν καθαρίζει context καλούντα / εξοπλισμού.
  void selectPhoneFromCandidates(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    state = state.copyWith(
      selectedPhone: trimmed,
      clearSelectedPhone: false,
      clearPhoneError: true,
      clearPhoneCandidates: true,
      isPhoneAmbiguous: false,
      recentPhones: _recentPhonesWithPhoneBumped(trimmed),
    );

    final callerId = state.selectedCaller?.id;
    final canAutofillEquipment = state.equipmentText.trim().isEmpty;
    if (callerId != null && canAutofillEquipment) {
      performEquipmentLookup(callerId);
    }
    _recomputeConflicts(
      SelectorField.phone,
      ref.read(lookupServiceProvider).value?.service,
    );
  }

  void clearPhone() {
    association.resetQuickTaskCycle();
    state = state.copyWithClearSelections();
  }

  /// Μηδενίζει selectedPhone, selectedCaller, selectedEquipment, phoneError, candidates.
  /// Ο καθαρισμός των πεδίων κειμένου γίνεται από το UI.
  void clearAll() {
    association.resetQuickTaskCycle();
    state = state.copyWithClearSelections();
  }

  /// Μηδενίζει μόνο τις λίστες candidates και τα ambiguous flags (όχι τα επιλεγμένα πεδία).
  void clearAllCandidates() {
    state = state.copyWith(
      clearPhoneCandidates: true,
      clearCallerCandidates: true,
      clearEquipmentCandidates: true,
      isPhoneAmbiguous: false,
      isEquipmentAmbiguous: false,
      callerNoMatch: false,
      equipmentNoMatch: false,
    );
  }

  void clearPhoneCandidates() {
    state = state.copyWith(clearPhoneCandidates: true, isPhoneAmbiguous: false);
  }

  void setCaller(UserModel? value) {
    // Ό,τι είχε συμπληρώσει ο προηγούμενος καλών φεύγει πριν κριθεί αν
    // υπάρχει κενό πεδίο για τον νέο.
    lookups.dropStaleAutofills(
      caller: value == null ? '' : (value.name ?? value.fullNameWithDepartment),
    );
    final before = state;
    final departmentAlreadyFilled = state.departmentText.trim().isNotEmpty;
    final shouldAutofillDepartment = !departmentAlreadyFilled && value != null;

    if (shouldAutofillDepartment) {
      final deptText = lookups.departmentTextForUser(value);
      state = state.copyWith(
        selectedCaller: value,
        clearPhoneCandidates: true,
        clearCallerCandidates: true,
        isPhoneAmbiguous: false,
        callerNoMatch: false,
        callerDisplayText: value.name ?? value.fullNameWithDepartment,
        departmentText: deptText,
        selectedDepartmentId: value.departmentId,
      );
    } else {
      state = state.copyWith(
        selectedCaller: value,
        clearSelectedCaller: value == null,
        clearPhoneCandidates: true,
        clearCallerCandidates: true,
        isPhoneAmbiguous: false,
        callerNoMatch: false,
        callerDisplayText: value?.name ?? value?.fullNameWithDepartment ?? '',
      );
    }
    if (value != null) {
      final pool = value.phoneJoined.trim();
      final sp = state.selectedPhone?.trim() ?? '';
      if (pool.isNotEmpty &&
          sp.isNotEmpty &&
          sp == pool &&
          PhoneListParser.splitPhones(sp).length > 1) {
        state = state.copyWith(clearSelectedPhone: true, clearPhoneError: true);
      }
      lookups.recordAutofill(SelectorField.caller, before);
    }
    // Επανυπολογισμός και στην αφαίρεση καλούντα — αλλιώς μένουν
    // μπαγιάτικοι δείκτες για οντότητα που δεν υπάρχει πια στη φόρμα.
    _recomputeConflicts(
      value != null ? SelectorField.caller : null,
      ref.read(lookupServiceProvider).value?.service,
    );
  }

  void updateSelectedCaller(UserModel? value) {
    setCaller(value);
  }

  /// Ταυτοποίηση υπάρχοντος καλούντα τη στιγμή της καταγραφής της κλήσης.
  ///
  /// Σε αντίθεση με το [setCaller] ΔΕΝ αγγίζει τηλέφωνο, τμήμα ή υποψηφίους:
  /// τα πεδία έχουν ήδη τη μορφή που θέλει ο χρήστης και ο καθαρισμός τους θα
  /// μπορούσε να ακυρώσει την ίδια την υποβολή (`canSubmitCall`).
  void attachExistingCallerForSubmit(UserModel user) {
    state = state.copyWith(
      selectedCaller: user,
      callerDisplayText: user.name ?? user.fullNameWithDepartment,
    );
  }

  /// Κάθε αλλαγή κειμένου του Καλούντα περνά από εδώ — πληκτρολόγηση ή
  /// επιλογή από λίστα. Κείμενο που δεν ονομάζει πια τον δεμένο υπάλληλο τον
  /// λύνει· το κείμενο γράφεται ΜΕΤΑ το λύσιμο, γιατί το [setCaller] αδειάζει
  /// το πεδίο και θα έσβηνε ό,τι μόλις έγραψε ο χρήστης.
  void updateCallerDisplayText(String text) {
    final bound = state.selectedCaller;
    if (bound != null && !_textNamesCaller(text, bound)) {
      setCaller(null);
    }
    // Πέρα από το λύσιμο, η πληκτρολόγηση δεν αγγίζει δείκτες — μόνο η επικύρωση.
    state = state.copyWith(callerDisplayText: text);
    lookups.dropStaleAutofills();
    if (text.trim().isEmpty) {
      // Άδειασμα με backspace: ίδια συμπεριφορά με το κουμπί «×».
      lookups.restoreDepartmentCallerCandidatesIfNeeded(
        ref.read(lookupServiceProvider).value?.service,
      );
      _refreshConflictsWithoutAnchor();
    }
  }

  static bool _textNamesCaller(String text, UserModel caller) {
    final t = text.trim();
    return t == caller.name?.trim() ||
        t == caller.fullNameWithDepartment.trim();
  }

  void clearCaller() {
    state = state.copyWith(
      clearSelectedCaller: true,
      clearPhoneCandidates: true,
      clearCallerCandidates: true,
      isPhoneAmbiguous: false,
      callerDisplayText: '',
    );
    lookups.dropStaleAutofills();
    // Με συμπληρωμένο τμήμα, το άδειο πεδίο ξαναδείχνει τους υπαλλήλους του —
    // όπως ήδη κάνουν το τηλέφωνο και ο εξοπλισμός στον δικό τους καθαρισμό.
    // Επαναφέρεται και η λίστα τηλεφώνων που καθαρίστηκε παραπάνω (ο βοηθός
    // δεν αγγίζει συμπληρωμένο τηλέφωνο).
    final lookupForRestore = ref.read(lookupServiceProvider).value?.service;
    lookups.restoreDepartmentCallerCandidatesIfNeeded(lookupForRestore);
    lookups.restoreDepartmentPhoneCandidatesIfNeeded(lookupForRestore);
    _refreshConflictsWithoutAnchor();
  }

  /// Το τμήμα που λέγεται **ακριβώς** [text] — το κριτήριο που κλειδώνει το
  /// πεδίο Τμήμα, είτε γράφεται είτε κατοχυρώνεται.
  DepartmentModel? _departmentExactlyNamed(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final lookup = ref.read(lookupServiceProvider).value?.service;
    if (lookup == null) return null;
    final normalized = SearchTextNormalizer.normalizeForSearch(trimmed);
    for (final dep in lookup.departments) {
      if (SearchTextNormalizer.normalizeForSearch(dep.name) == normalized) {
        return dep;
      }
    }
    return null;
  }

  /// Κατοχύρωση (Enter) κειμένου που γράφτηκε στο πεδίο Τμήμα: όταν ταυτίζεται
  /// με τμήμα, ισοδυναμεί με την επιλογή του από τη λίστα — ένα αναγνωρισμένο
  /// τμήμα φέρνει τους υποψήφιούς του όποιος κι αν είναι ο δρόμος. Επιστρέφει
  /// το τμήμα, ή `null` όταν το κείμενο δεν είναι τμήμα (τότε δεν αλλάζει τίποτα).
  DepartmentModel? commitTypedDepartment(String text) {
    final dept = _departmentExactlyNamed(text);
    if (dept == null) return null;
    selectDepartment(dept);
    return dept;
  }

  void updateDepartmentText(String text) {
    final trimmed = text.trim();
    final int? matchedDepartmentId = _departmentExactlyNamed(trimmed)?.id;
    // Όταν το κείμενο δεν ταιριάζει σε γνωστό τμήμα, μηδενίζουμε το id·
    // αλλιώς μένει stale id (π.χ. από autofill) και το hasPendingDepartmentChange
    // συγκρίνει λάθος μόνο ids → κρύβεται το «Προσθήκη».
    final clearDeptId = trimmed.isEmpty || matchedDepartmentId == null;
    final hasPhoneInput = state.selectedPhone?.trim().isNotEmpty == true;
    final hasEquipmentInput = state.equipmentText.trim().isNotEmpty;
    final hasCallerInput =
        state.callerDisplayText.trim().isNotEmpty ||
        state.selectedCaller != null;

    state = state.copyWith(
      // Αποθηκεύουμε το raw κείμενο (με κενά) ώστε ο χρήστης να βλέπει
      // ακριβώς αυτό που πληκτρολόγησε. Το trimming χρησιμοποιείται μόνο
      // για matching/clearSelectedDepartmentId.
      departmentText: text,
      selectedDepartmentId: matchedDepartmentId,
      clearSelectedDepartmentId: clearDeptId,
      clearPhoneCandidates: clearDeptId && !hasPhoneInput,
      clearEquipmentCandidates: clearDeptId && !hasEquipmentInput,
      clearCallerCandidates: clearDeptId && !hasCallerInput,
      isPhoneAmbiguous: clearDeptId && !hasPhoneInput
          ? false
          : state.isPhoneAmbiguous,
      isEquipmentAmbiguous: clearDeptId && !hasEquipmentInput
          ? false
          : state.isEquipmentAmbiguous,
      hasAnyContent: computeHasAnyContent(departmentText: text),
    );
    // Η πληκτρολόγηση δεν αγγίζει δείκτες· το άδειασμα ναι.
    if (trimmed.isEmpty) _refreshConflictsWithoutAnchor();
  }

  void selectDepartment(DepartmentModel dept) {
    final departmentId = dept.id;
    if (departmentId == null) {
      updateDepartmentText(dept.name);
      return;
    }
    final asyncLookup = ref.read(lookupServiceProvider);
    final lookup = asyncLookup.value?.service;

    List<UserModel>? callerCandidates;
    List<EquipmentModel>? equipmentCandidates;
    List<String>? phoneCandidates;
    final hasCallerInput = state.callerDisplayText.trim().isNotEmpty;
    final keepCallerUntouched = hasCallerInput || state.selectedCaller != null;
    final hasPhoneInput = state.selectedPhone?.trim().isNotEmpty == true;
    final hasEquipmentInput = state.equipmentText.trim().isNotEmpty;

    if (lookup != null) {
      // Αν ο καλών είναι ήδη ορισμένος/ορατός, δεν τον πειράζουμε στην αλλαγή τμήματος.
      // Prefill λίστας caller μόνο όταν το πεδίο είναι πραγματικά κενό.
      if (!keepCallerUntouched) {
        callerCandidates = lookups.departmentCallersWithPhoneOwnersFirst(
          lookup,
          departmentId,
        );
      }
      if (!hasEquipmentInput) {
        equipmentCandidates = lookup.getAllEquipmentByDepartment(departmentId);
      }
      if (!hasPhoneInput) {
        phoneCandidates = lookup.getPhonesByDepartment(departmentId);
      }
    }

    state = state.copyWith(
      departmentText: dept.name,
      selectedDepartmentId: departmentId,
      clearSelectedCaller: !keepCallerUntouched,
      callerDisplayText: keepCallerUntouched ? state.callerDisplayText : '',
      callerNoMatch: false,
      equipmentNoMatch: false,
      isPhoneAmbiguous: false,
      isEquipmentAmbiguous: false,
    );
    // Και τα τρία πεδία περνούν από το ίδιο συμβόλαιο: μοναδική αντιστοίχιση
    // στο τμήμα = αυτόματη συμπλήρωση, πολλαπλή = λίστα υποψηφίων. Οι πηγές
    // ενώνουν ήδη προσωπικά και κοινόχρηστα στοιχεία, οπότε ένα μονοπρόσωπο
    // τμήμα με κοινόχρηστο τηλέφωνο/εξοπλισμό συμπληρώνεται το ίδιο σωστά.
    // Πεδίο που ο χρήστης έχει ήδη γεμίσει μένει ανέγγιχτο (η αντίστοιχη
    // μεταβλητή είναι `null`).
    if (callerCandidates != null) {
      lookups.applyCallerCandidatesFromLookup(callerCandidates);
    }
    if (equipmentCandidates != null) {
      lookups.applyEquipmentCandidatesFromLookup(equipmentCandidates);
    }
    if (phoneCandidates != null) {
      lookups.applyPhoneCandidatesFromLookup(phoneCandidates);
    }
    _recomputeConflicts(SelectorField.department, lookup);
  }

  void setEquipment(EquipmentModel? value) {
    final text = value?.selectorFieldText ?? '';
    state = state.copyWith(
      selectedEquipment: value,
      clearSelectedEquipment: value == null,
      equipmentText: text,
      clearEquipmentCandidates: true,
      isEquipmentAmbiguous: false,
      equipmentNoMatch: false,
    );
    lookups.dropStaleAutofills();
  }

  /// Η πληκτρολόγηση στο πεδίο Εξοπλισμού: άδειο πεδίο καθαρίζει, κείμενο που
  /// δεν είναι πια αυτό του δεμένου εξοπλισμού τον λύνει.
  void updateEquipmentText(String text) {
    if (text.trim().isEmpty) {
      clearEquipment();
      return;
    }
    final bound = state.selectedEquipment;
    if (bound != null && text != bound.selectorFieldText) {
      clearEquipment();
    }
    checkContent(equipmentText: text);
    lookups.dropStaleAutofills(equipment: text);
  }

  void clearEquipment() {
    state = state.copyWith(
      clearSelectedEquipment: true,
      clearEquipmentCandidates: true,
      isEquipmentAmbiguous: false,
      equipmentNoMatch: false,
      equipmentText: '',
      hasAnyContent: computeHasAnyContent(equipmentText: ''),
    );
    lookups.dropStaleAutofills();
    final lookupForRestore = ref.read(lookupServiceProvider).value?.service;
    lookups.restoreDepartmentEquipmentCandidatesIfNeeded(lookupForRestore);
    if (state.selectedPhone?.trim().isEmpty ?? true) {
      lookups.restoreDepartmentPhoneCandidatesIfNeeded(lookupForRestore);
    }
    _refreshConflictsWithoutAnchor();
  }

  void setPhoneError(String? message) {
    state = state.copyWith(
      phoneError: message,
      clearPhoneError: message == null,
    );
  }

  void clearPhoneError() {
    state = state.copyWith(clearPhoneError: true);
  }

  void markPhoneUsed(String phone) {
    final trimmed = phone.trim();
    if (trimmed.isEmpty) return;
    state = state.copyWith(recentPhones: _recentPhonesWithPhoneBumped(trimmed));
  }

  void clearAfterSubmit() {
    association.resetQuickTaskCycle();
    state = state.copyWithClearSelections();
  }

  /// Ανανεώνει το [selectedEquipment] από τον τρέχοντα κατάλογο lookup
  /// (μετά αποθήκευση εξοπλισμού). Αν το [equipmentText] ταυτίζεται με τον
  /// παλιό κωδικό και ο κωδικός άλλαξε, συγχρονίζεται και το κείμενο πεδίου.
  /// Ενημερώνει επίσης μπαγιάτικα αντίγραφα στο [equipmentCandidates].
  Future<void> refreshSelectedEquipmentFromLookup() async {
    final current = state.selectedEquipment;
    final id = current?.id;
    if (id == null) return;
    final bundle = await ref.read(lookupServiceProvider.future);
    if (!ref.mounted) return;
    final fresh = bundle.service.findEquipmentById(id);
    if (fresh == null) return;

    final oldCode = current!.code?.trim() ?? '';
    final newCode = fresh.code?.trim() ?? '';
    final trimmedText = state.equipmentText.trim();
    String? syncedEquipmentText;
    if (oldCode.isNotEmpty &&
        newCode.isNotEmpty &&
        oldCode != newCode &&
        trimmedText == oldCode) {
      syncedEquipmentText = newCode;
    }

    List<EquipmentModel>? refreshedCandidates;
    if (state.equipmentCandidates.any((e) => e.id == id)) {
      refreshedCandidates = state.equipmentCandidates
          .map((e) => e.id == id ? fresh : e)
          .toList();
    }

    state = state.copyWith(
      selectedEquipment: fresh,
      equipmentText: syncedEquipmentText ?? state.equipmentText,
      equipmentCandidates: refreshedCandidates ?? state.equipmentCandidates,
    );
  }
}

/// Κατάσταση έξυπνου επιλογέα για τη φόρμα **Κλήσεων** (ξεχωριστό instance από Tasks).
final callSmartEntityProvider =
    NotifierProvider<SmartEntitySelectorNotifier, SmartEntitySelectorState>(
      SmartEntitySelectorNotifier.new,
    );

/// Κατάσταση έξυπνου επιλογέα για φόρμες **Εκκρεμοτήτων** / άλλες οθόνες.
final taskSmartEntityProvider =
    NotifierProvider<SmartEntitySelectorNotifier, SmartEntitySelectorState>(
      SmartEntitySelectorNotifier.new,
    );

/// Κατάσταση έξυπνου επιλογέα για dialog επεξεργασίας από Ιστορικό κλήσεων.
final historyEditSmartEntityProvider =
    NotifierProvider<SmartEntitySelectorNotifier, SmartEntitySelectorState>(
      SmartEntitySelectorNotifier.new,
    );

/// Ανανεώνει το `selectedEquipment` σε όλους τους ενεργούς επιλογείς (κλήση,
/// εκκρεμότητα, επεξεργασία ιστορικού) μετά από invalidate του lookup.
Future<void> refreshSelectedEquipmentInAllSelectors(WidgetRef ref) async {
  // Οι καλούντες μόλις έχουν κάνει invalidate το lookup. Τα επιμέρους refresh
  // επιστρέφουν νωρίς όταν δεν υπάρχει επιλεγμένος εξοπλισμός, οπότε το
  // ξέπλυμα πρέπει να γίνει εδώ — αλλιώς το lookup μένει «βρόμικο» και
  // ξεπλένεται σύγχρονα μέσα στο επόμενο build της οθόνης κλήσεων.
  await ref.read(lookupServiceProvider.future);
  await ref
      .read(callSmartEntityProvider.notifier)
      .refreshSelectedEquipmentFromLookup();
  await ref
      .read(taskSmartEntityProvider.notifier)
      .refreshSelectedEquipmentFromLookup();
  await ref
      .read(historyEditSmartEntityProvider.notifier)
      .refreshSelectedEquipmentFromLookup();
}
