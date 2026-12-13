import 'dart:convert';

import '../../../core/utils/history_entity_display_utils.dart';

/// Κατάσταση εργασίας (tasks.status).
enum TaskStatus { open, snoozed, closed }

extension TaskStatusX on TaskStatus {
  static TaskStatus fromString(String value) {
    switch (value.toLowerCase()) {
      case 'open':
        return TaskStatus.open;
      case 'snoozed':
        return TaskStatus.snoozed;
      case 'closed':
        return TaskStatus.closed;
      default:
        return TaskStatus.open;
    }
  }

  String get toDbValue => switch (this) {
    TaskStatus.open => 'open',
    TaskStatus.snoozed => 'snoozed',
    TaskStatus.closed => 'closed',
  };

  /// Ετικέτα για το UI (η DB κρατά αγγλικά κλειδιά).
  String get displayLabelEl => switch (this) {
    TaskStatus.open => 'ανοιχτή',
    TaskStatus.snoozed => 'αναβληθείσα',
    TaskStatus.closed => 'ολοκληρωμένη',
  };

  /// Ετικέτα chip φίλτρου (πληθυντικός, κεφαλαία).
  String get filterChipLabelEl => switch (this) {
    TaskStatus.open => 'Ανοιχτές',
    TaskStatus.snoozed => 'Αναβληθείσες',
    TaskStatus.closed => 'Ολοκληρωμένες',
  };
}

/// Μοντέλο εργασίας (πίνακας tasks).
class Task {
  static const String quickAddTag = '[QUICK_ADD]';

  /// Πρόθεμα γραμμής με υπόδειξη κανόνων επικύρωσης, μέσα στην περιγραφή
  /// γρήγορης καταχώρησης. Η κάρτα βάφει αυτές τις γραμμές πορτοκαλί.
  ///
  /// Είναι **φωτογραφία της στιγμής** της καταχώρησης: δεν ξαναϋπολογίζεται
  /// αν διορθωθεί η εγγραφή αργότερα — η εκκρεμότητα κλείνει όταν τελειώσει
  /// ο έλεγχος και το θέμα λήγει εκεί.
  static const String validationHintPrefix = '⚠ ';

  /// Επικεφαλίδα του τμήματος υποδείξεων (μία φορά, πάνω από τις γραμμές).
  static const String validationHintHeader = 'Προς έλεγχο — κανόνες επικύρωσης';
  static const String quickAddCategoryEn = 'Quick Add';
  static const String quickAddCategoryEl = 'Γρήγορη προσθήκη';
  static const String originManualFab = 'manual_fab';
  static const String originCallLinked = 'call_linked';
  static const String originQuickAdd = 'quick_add';
  static const String originLegacy = 'legacy';

  Task({
    this.id,
    this.callId,
    this.callerId,
    this.equipmentId,
    this.departmentId,
    this.phoneId,
    this.phoneText,
    this.userText,
    this.equipmentText,
    this.departmentText,
    this.categoryId,
    this.categoryText,
    required this.title,
    this.description,
    required this.dueDate,
    this.snoozeUntil,
    this.snoozeHistoryJson,
    required this.status,
    this.priority,
    this.solutionNotes,
    this.createdAt,
    this.updatedAt,
    this.completedAt,
    this.createdByOperatorId,
    this.assignedOperatorId,
    this.closedByOperatorId,
    this.origin = originLegacy,
    this.isDeleted = false,
    this.callerLinkedDeleted = false,
    this.equipmentLinkedDeleted = false,
    this.departmentLinkedDeleted = false,
    this.lansweeperState,
    this.lansweeperMainTicketId,
    this.lansweeperLastSyncAt,
    this.linkedCallTicketId,
  });

  final int? id;
  final int? callId;

  /// FK προς users.id (ο καλών της σχετικής κλήσης).
  final int? callerId;
  final int? equipmentId;
  final int? departmentId;

  /// Προαιρετικό αναγνωριστικό (π.χ. εσωτερικός αριθμός από τη φόρμα κλήσης).
  final int? phoneId;
  final String? phoneText;
  final String? userText;
  final String? equipmentText;
  final String? departmentText;

  /// Η κατηγορία προβλήματος της εκκρεμότητας, από την κοινή λίστα των
  /// κλήσεων (`categories`).
  ///
  /// **Δική της, όχι της κλήσης:** όταν γεννιέται από κλήση παίρνει την
  /// κατηγορία εκείνης, και από εκεί και πέρα ζει χωριστά — η κλήση μπορεί να
  /// μείνει «Nexus» και η εκκρεμότητα να γίνει «DataMed» (απόφαση Διευθυντή
  /// 09/12/2026). Το κείμενο κρατιέται δίπλα στο id όπως στις κλήσεις.
  final int? categoryId;
  final String? categoryText;

  /// Το όνομα της κατηγορίας για εμφάνιση — `null` όταν δεν έχει.
  String? get categoryLabel {
    final text = categoryText?.trim() ?? '';
    return text.isEmpty ? null : text;
  }

  final String title;
  final String? description;
  final String dueDate;
  final String? snoozeUntil;
  final String? snoozeHistoryJson;
  final String status;
  final int? priority;
  final String? solutionNotes;
  final String? createdAt;
  final String? updatedAt;

  /// Στιγμή της τελευταίας ολοκλήρωσης — επιβιώνει της αναίρεσης.
  ///
  /// Το [updatedAt] ξαναγράφεται σε κάθε αποθήκευση, οπότε δεν μπορεί να
  /// απαντήσει «πότε είχε λυθεί» αφότου η εκκρεμότητα ξανανοίξει.
  final String? completedAt;

  /// Ποιος χειριστής άνοιξε την εκκρεμότητα — `null` για όσες γράφτηκαν πριν
  /// υπάρξει η έννοια (διαβάζονται «Χωρίς χρήστη»).
  ///
  /// Σκέτο id χωρίς δεσμό προς `operators`, όπως τα [callerId] / [departmentId]:
  /// ο πίνακας είναι γνωστός σε παλαιότερες εκδόσεις της εφαρμογής και δεν
  /// επιτρέπεται να δεσμεύει πίνακα που εκείνες αγνοούν.
  final int? createdByOperatorId;

  /// Σε ποιον χειριστή ανατέθηκε. Γράφεται από τη 2η φάση της ανάθεσης — η
  /// στήλη υπάρχει ήδη ώστε η κοινόχρηστη βάση να μη χρειαστεί δεύτερο γύρο
  /// αναβάθμισης όταν έρθει η διεπαφή της.
  final int? assignedOperatorId;

  /// Ποιος χειριστής ολοκλήρωσε την εκκρεμότητα — `null` όσο είναι ανοιχτή και
  /// για όσες έκλεισαν πριν υπάρξει η στήλη.
  ///
  /// Σφραγίζεται **μόνο στη μετάβαση** προς «ολοκληρωμένη» και δεν σβήνεται
  /// ποτέ, όπως το [completedAt]: η αναίρεση χρειάζεται να δείχνει ποιος είχε
  /// κλείσει το θέμα και πότε.
  final int? closedByOperatorId;
  final String origin;
  final bool isDeleted;
  final bool callerLinkedDeleted;
  final bool equipmentLinkedDeleted;
  final bool departmentLinkedDeleted;

  /// Πού βρίσκεται η εκκρεμότητα απέναντι στο Lansweeper — μόνο για **ανάγνωση**.
  ///
  /// Οι τρεις τιμές γεμίζουν από τη βάση και ταξιδεύουν ως την κάρτα, αλλά
  /// **δεν γράφονται ποτέ μέσω του μοντέλου**: λείπουν επίτηδες από το
  /// [toMap], και το [copyWith] τις μεταφέρει χωρίς να δέχεται νέα τιμή.
  ///
  /// Ο λόγος είναι η αποθήκευση της φόρμας, που γράφει **ολόκληρη** την
  /// καρτέλα. Αν οι στήλες έμπαιναν στο [toMap], μια επεξεργασία τίτλου θα
  /// ξανάγραφε και την κατάσταση από ένα στιγμιότυπο που μπορεί να είναι
  /// δευτερόλεπτα παλιό — σβήνοντας το αίτημα που μόλις κατέγραψε συνάδελφος
  /// από άλλον σταθμό. Η μοναδική πόρτα εγγραφής είναι το
  /// `TasksLansweeperRepository`, με στοχευμένη ενημέρωση αυτών των στηλών.
  final String? lansweeperState;
  final String? lansweeperMainTicketId;
  final String? lansweeperLastSyncAt;

  /// Ο αριθμός αιτήματος **της κλήσης** από την οποία γεννήθηκε η εκκρεμότητα.
  ///
  /// Μόνο για ανάγνωση, όπως το [callerLinkedDeleted] και τα αδέλφια του:
  /// έρχεται από ένωση με τον πίνακα των κλήσεων, δεν ανήκει στη δική της
  /// γραμμή, και γι' αυτό λείπει από το [toMap].
  ///
  /// Υπάρχει για να μη χρειάζεται η κάρτα να **υποθέσει**: αντί για «αν εκείνη
  /// έχει αίτημα, η αποστολή θα σας ρωτήσει», λέει αν έχει και ποιο.
  final String? linkedCallTicketId;

  static DateTime? _parseDateTime(String? value) {
    if (value == null || value.isEmpty) return null;
    return DateTime.tryParse(value);
  }

  static String normalizeOrigin(String? value) {
    final raw = (value ?? '').trim().toLowerCase();
    if (raw == originManualFab ||
        raw == originCallLinked ||
        raw == originQuickAdd ||
        raw == originLegacy) {
      return raw;
    }
    return originLegacy;
  }

  factory Task.fromMap(Map<String, dynamic> map) {
    return Task(
      id: map['id'] as int?,
      callId: map['call_id'] as int?,
      callerId: map['caller_id'] as int? ?? map['user_id'] as int?,
      equipmentId: map['equipment_id'] as int?,
      departmentId: map['department_id'] as int?,
      phoneId: map['phone_id'] as int?,
      phoneText: map['phone_text'] as String?,
      userText: map['user_text'] as String?,
      equipmentText: map['equipment_text'] as String?,
      departmentText: map['department_text'] as String?,
      categoryId: map['category_id'] as int?,
      categoryText: map['category_text'] as String?,
      title: map['title'] as String? ?? '',
      description: map['description'] as String?,
      dueDate: map['due_date'] as String? ?? '',
      snoozeUntil: map['snooze_until'] as String?,
      snoozeHistoryJson: map['snooze_history_json'] as String?,
      status: map['status'] as String? ?? 'open',
      priority: map['priority'] as int?,
      solutionNotes: map['solution_notes'] as String?,
      createdAt: map['created_at'] as String?,
      updatedAt: map['updated_at'] as String?,
      completedAt: map['completed_at'] as String?,
      createdByOperatorId: map['created_by_operator_id'] as int?,
      assignedOperatorId: map['assigned_operator_id'] as int?,
      closedByOperatorId: map['closed_by_operator_id'] as int?,
      origin: normalizeOrigin(map['origin'] as String?),
      isDeleted: (map['is_deleted'] as int?) == 1,
      callerLinkedDeleted: historyEntityIsDeleted(map['caller_is_deleted']),
      equipmentLinkedDeleted: historyEntityIsDeleted(
        map['equipment_is_deleted'],
      ),
      departmentLinkedDeleted: historyEntityIsDeleted(
        map['department_is_deleted'],
      ),
      lansweeperState: map['lansweeper_state'] as String?,
      lansweeperMainTicketId: map['lansweeper_main_ticket_id'] as String?,
      lansweeperLastSyncAt: map['lansweeper_last_sync_at'] as String?,
      linkedCallTicketId: map['linked_call_ticket_id'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (callId != null) 'call_id': callId,
      if (callerId != null) 'caller_id': callerId,
      if (equipmentId != null) 'equipment_id': equipmentId,
      if (departmentId != null) 'department_id': departmentId,
      if (phoneId != null) 'phone_id': phoneId,
      if (phoneText != null) 'phone_text': phoneText,
      if (userText != null) 'user_text': userText,
      if (equipmentText != null) 'equipment_text': equipmentText,
      if (departmentText != null) 'department_text': departmentText,
      // Πάντα, και κενές: η αφαίρεση κατηγορίας από τη φόρμα πρέπει να
      // γράφεται — παραλειπόμενη στήλη θα κρατούσε σιωπηλά την παλιά.
      'category_id': categoryId,
      'category_text': categoryText,
      'title': title,
      if (description != null) 'description': description,
      'due_date': dueDate,
      if (snoozeUntil != null) 'snooze_until': snoozeUntil,
      if (snoozeHistoryJson != null) 'snooze_history_json': snoozeHistoryJson,
      'status': status,
      if (priority != null) 'priority': priority,
      if (solutionNotes != null) 'solution_notes': solutionNotes,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (completedAt != null) 'completed_at': completedAt,
      'created_by_operator_id': createdByOperatorId,
      'assigned_operator_id': assignedOperatorId,
      'closed_by_operator_id': closedByOperatorId,
      'origin': normalizeOrigin(origin),
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  Task copyWith({
    int? id,
    int? callId,
    int? callerId,
    int? equipmentId,
    int? departmentId,
    int? phoneId,
    String? phoneText,
    String? userText,
    String? equipmentText,
    String? departmentText,
    int? categoryId,
    String? categoryText,
    String? title,
    String? description,
    String? dueDate,
    String? snoozeUntil,
    String? snoozeHistoryJson,
    String? status,
    int? priority,
    String? solutionNotes,
    String? createdAt,
    String? updatedAt,
    String? completedAt,
    int? createdByOperatorId,
    int? assignedOperatorId,
    bool clearAssignedOperator = false,
    int? closedByOperatorId,
    String? origin,
    bool? isDeleted,
  }) {
    return Task(
      id: id ?? this.id,
      callId: callId ?? this.callId,
      callerId: callerId ?? this.callerId,
      equipmentId: equipmentId ?? this.equipmentId,
      departmentId: departmentId ?? this.departmentId,
      phoneId: phoneId ?? this.phoneId,
      phoneText: phoneText ?? this.phoneText,
      userText: userText ?? this.userText,
      equipmentText: equipmentText ?? this.equipmentText,
      departmentText: departmentText ?? this.departmentText,
      categoryId: categoryId ?? this.categoryId,
      categoryText: categoryText ?? this.categoryText,
      title: title ?? this.title,
      description: description ?? this.description,
      dueDate: dueDate ?? this.dueDate,
      snoozeUntil: snoozeUntil ?? this.snoozeUntil,
      snoozeHistoryJson: snoozeHistoryJson ?? this.snoozeHistoryJson,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      solutionNotes: solutionNotes ?? this.solutionNotes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      completedAt: completedAt ?? this.completedAt,
      createdByOperatorId: createdByOperatorId ?? this.createdByOperatorId,
      // Το «Χωρίς ανάθεση» είναι επιλογή, όχι απουσία τιμής — χωρίς τη
      // σημαία, η αφαίρεση υπευθύνου θα ήταν αδύνατο να αποθηκευτεί.
      assignedOperatorId: clearAssignedOperator
          ? null
          : (assignedOperatorId ?? this.assignedOperatorId),
      closedByOperatorId: closedByOperatorId ?? this.closedByOperatorId,
      origin: normalizeOrigin(origin ?? this.origin),
      isDeleted: isDeleted ?? this.isDeleted,
      // Ταξιδεύουν αυτούσιες, χωρίς παράμετρο που να τις αλλάζει: μια
      // επεξεργασία τίτλου δεν επιτρέπεται ούτε να τις χάσει ούτε να τις
      // ξαναγράψει. Η εγγραφή τους περνά αποκλειστικά από το αποθετήριο.
      lansweeperState: lansweeperState,
      lansweeperMainTicketId: lansweeperMainTicketId,
      lansweeperLastSyncAt: lansweeperLastSyncAt,
      linkedCallTicketId: linkedCallTicketId,
    );
  }

  /// Ενιαίο κείμενο για ευρετήριο αναζήτησης (τίτλος + πεδία κλήσης / περιγραφή).
  String get combinedSearchText => [
    title,
    description ?? '',
    userText ?? '',
    phoneText ?? '',
    equipmentText ?? '',
    departmentText ?? '',
    snoozeEntries.map((e) => e.note ?? '').where((s) => s.isNotEmpty).join(' '),
  ].join(' ');

  DateTime? get dueDateTime => _parseDateTime(dueDate);
  DateTime? get snoozeUntilDateTime => _parseDateTime(snoozeUntil);
  DateTime? get createdAtDateTime => _parseDateTime(createdAt);
  DateTime? get updatedAtDateTime => _parseDateTime(updatedAt);

  /// Στιγμή ολοκλήρωσης, με πισωγύρισμα στο [updatedAt] για εγγραφές που
  /// έκλεισαν πριν υπάρξει η στήλη και δεν έχουν ξαναγραφτεί από τότε.
  DateTime? get completedAtDateTime =>
      _parseDateTime(completedAt) ??
      (TaskStatusX.fromString(status) == TaskStatus.closed
          ? _parseDateTime(updatedAt)
          : null);

  /// Ιστορικό αναβολών (συμβατό με παλιό format λίστας από ISO strings).
  List<TaskSnoozeEntry> get snoozeEntries =>
      TaskSnoozeEntry.parseHistory(snoozeHistoryJson);

  List<DateTime> get snoozeHistory =>
      snoozeEntries.map((e) => e.dueAt ?? e.snoozedAt).toList();

  /// Επιστρέφει νέο Task με append στο ιστορικό αναβολών.
  ///
  /// [replacedDue] είναι η προθεσμία που ίσχυε **πριν** την αναβολή: η
  /// αναβολή την αντικαθιστά στη στήλη, και χωρίς αυτήν τα στατιστικά δεν
  /// ξέρουν αν η εκκρεμότητα ήταν καθυστερημένη τις προηγούμενες μέρες.
  Task addSnoozeEntry(
    DateTime date, {
    String? note,
    required String? replacedDue,
  }) {
    final trimmedNote = note?.trim();
    final effectiveNote = (trimmedNote != null && trimmedNote.isNotEmpty)
        ? trimmedNote
        : null;
    final entry = TaskSnoozeEntry(
      snoozedAt: DateTime.now(),
      dueAt: date,
      replacedDueAt: _parseDateTime(replacedDue),
      note: effectiveNote,
    );
    final next = [...snoozeEntries, entry].map((e) => e.toJson()).toList();
    return copyWith(snoozeHistoryJson: jsonEncode(next));
  }

  /// Ενημέρωση μόνο των σημειώσεων αναβολών — οι χρόνοι (snoozedAt/dueAt) μένουν αναλλοίωτοι.
  Task withUpdatedSnoozeNotes(List<String?> notes) {
    final entries = snoozeEntries;
    if (entries.isEmpty || notes.length != entries.length) {
      return this;
    }
    final next = <Map<String, dynamic>>[];
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final trimmed = notes[i]?.trim();
      final effectiveNote = (trimmed != null && trimmed.isNotEmpty)
          ? trimmed
          : null;
      next.add(entry.withNote(effectiveNote).toJson());
    }
    return copyWith(snoozeHistoryJson: jsonEncode(next));
  }

  bool get isQuickAdd => description?.contains(quickAddTag) ?? false;

  /// Η περιγραφή χωρίς την εσωτερική ετικέτα.
  ///
  /// Οι **αλλαγές γραμμής διατηρούνται**: οι υποδείξεις κανόνων ζουν σε δικές
  /// τους γραμμές και η σύμπτυξη όλων των κενών θα τις κολλούσε σε μία.
  String get cleanDescription {
    final raw = description;
    if (raw == null) return '';
    return raw
        .replaceAll(quickAddTag, '')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .split('\n')
        .map((line) => line.trim())
        .join('\n')
        .trim();
  }

  /// Εφαρμόζει τις τιμές μιας φόρμας επεξεργασίας πάνω στην εκκρεμότητα.
  ///
  /// Σε αντίθεση με το [copyWith], εδώ **το κενό είναι τιμή**: πεδίο που ο
  /// χρήστης άδειασε αποθηκεύεται άδειο αντί να κρατά σιωπηλά την παλιά του
  /// τιμή. Ό,τι δεν ανήκει στη φόρμα — κατάσταση, λύση, ιστορικό αναβολών,
  /// χρονοσφραγίδες — περνά ανέπαφο.
  Task withFormValues({
    required String title,
    required String? description,
    required String dueDate,
    required int? priority,
    required int? callerId,
    required String? userText,
    required String? phoneText,
    required String? departmentText,
    required String? equipmentText,
    required int? categoryId,
    required String? categoryText,
    String? updatedAt,
    int? assignedOperatorId,
    bool clearAssignedOperator = false,
  }) {
    return Task(
      id: id,
      callId: callId,
      callerId: callerId,
      equipmentId: equipmentId,
      departmentId: departmentId,
      phoneId: phoneId,
      phoneText: phoneText,
      userText: userText,
      equipmentText: equipmentText,
      departmentText: departmentText,
      categoryId: categoryId,
      categoryText: categoryText,
      title: title,
      description: description,
      dueDate: dueDate,
      snoozeUntil: snoozeUntil,
      snoozeHistoryJson: snoozeHistoryJson,
      status: status,
      priority: priority,
      solutionNotes: solutionNotes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      completedAt: completedAt,
      // Οι σφραγίδες χρήστη ΔΕΝ είναι πεδία φόρμας — αντιγράφονται πάντα.
      // Χωρίς αυτό, η πρώτη αποθήκευση από τη φόρμα θα ξέγραφε σιωπηλά ποιος
      // άνοιξε και ποιος έκλεισε την εκκρεμότητα: το toMap γράφει τις στήλες
      // ακόμη και κενές.
      createdByOperatorId: createdByOperatorId,
      assignedOperatorId: clearAssignedOperator
          ? null
          : (assignedOperatorId ?? this.assignedOperatorId),
      closedByOperatorId: closedByOperatorId,
      origin: origin,
      isDeleted: isDeleted,
      callerLinkedDeleted: callerLinkedDeleted,
      equipmentLinkedDeleted: equipmentLinkedDeleted,
      departmentLinkedDeleted: departmentLinkedDeleted,
    );
  }

  /// Η επεξεργασία [after] αφήνει την εκκρεμότητα [before] **ίδια** σε ό,τι
  /// αποθηκεύεται; Τότε η «Αποθήκευση» δεν γράφει τίποτα και δεν λέει
  /// τίποτα (Διευθυντής 04/12/2026): ούτε «Οι αλλαγές αποθηκεύτηκαν» ούτε νέα
  /// ώρα ενημέρωσης.
  ///
  /// Η ώρα ενημέρωσης δεν μετρά — τη γράφει η ίδια η φόρμα. Το κενό και το
  /// `null` είναι το ίδιο: η φόρμα αποθηκεύει τα άδεια πεδία ως `null`, ενώ
  /// παλαιότερες εγγραφές μπορεί να κρατούν κενό κείμενο.
  static bool editChangesNothing(Task before, Task after) {
    Map<String, Object?> comparable(Task t) => {
      for (final entry in t.toMap().entries)
        if (entry.key != 'updated_at')
          entry.key: switch (entry.value) {
            final String text when text.trim().isEmpty => null,
            final value => value,
          },
    };
    final a = comparable(before);
    final b = comparable(after);
    for (final key in {...a.keys, ...b.keys}) {
      if (a[key] != b[key]) return false;
    }
    return true;
  }

  /// Ξαναβάζει τον εσωτερικό δείκτη μπροστά από περιγραφή που τον έχασε.
  ///
  /// Οι φόρμες δείχνουν το [cleanDescription] — ο δείκτης είναι μηχανικός και
  /// δεν έχει νόημα για τον χρήστη. Χωρίς αυτό, η πρώτη κιόλας αποθήκευση θα
  /// τον έσβηνε και η εκκρεμότητα θα έπαυε να θεωρείται γρήγορης καταχώρησης:
  /// θα εξαφανίζονταν τα κουμπιά «Επεξεργασία Χρήστη/Τμήματος/Εξοπλισμού».
  static String? withQuickAddTag(String? description) {
    final text = description?.trim() ?? '';
    if (text.isEmpty) return quickAddTag;
    if (text.contains(quickAddTag)) return text;
    return '$quickAddTag $text';
  }

  /// Η περιγραφή που αποθηκεύεται από το κείμενο μιας φόρμας.
  ///
  /// Η φόρμα δείχνει το [cleanDescription] — χωρίς τον εσωτερικό δείκτη, με
  /// συμπτυγμένα κενά και χωρίς αλλαγές γραμμής τύπου Windows. Αν ο χρήστης
  /// δεν άγγιξε το κείμενο, επιστρέφει η αρχική περιγραφή **αυτούσια**: μια
  /// «Αποθήκευση» χωρίς αλλαγή δεν γράφει τροποποίηση στο Ιστορικό. Αλλιώς ο
  /// δείκτης γρήγορης καταχώρησης ξαναμπαίνει στη θέση του — η φόρμα τον
  /// έκρυψε, δεν τον κατάργησε.
  static String? descriptionFromForm(Task? original, String formText) {
    final typed = formText.trim();
    if (original != null) {
      if (typed == original.cleanDescription) return original.description;
      if (original.isQuickAdd) return withQuickAddTag(typed);
    }
    return typed.isEmpty ? null : typed;
  }

  /// Οι γραμμές υποδείξεων κανόνων, χωρίς πρόθεμα — κενή λίστα όταν η
  /// καταχώρηση ήταν καθαρή.
  List<String> get validationHintLines {
    return cleanDescription
        .split('\n')
        .where((line) => line.startsWith(validationHintPrefix.trim()))
        .map(
          (line) => line.replaceFirst(validationHintPrefix.trim(), '').trim(),
        )
        .where((line) => line.isNotEmpty)
        .toList();
  }

  String get displayTitle {
    var t = title;
    if (t.contains(quickAddTag)) {
      t = t.replaceAll(quickAddTag, '');
    }
    if (t.contains(quickAddCategoryEn)) {
      t = t.replaceAll(quickAddCategoryEn, quickAddCategoryEl);
    }
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

class TaskSnoozeEntry {
  const TaskSnoozeEntry({
    required this.snoozedAt,
    this.dueAt,
    this.replacedDueAt,
    this.note,
  });

  final DateTime snoozedAt;

  /// Η νέα προθεσμία που έδωσε η αναβολή.
  final DateTime? dueAt;

  /// Η προθεσμία που ίσχυε πριν την αναβολή· κενή στις αναβολές που
  /// γράφτηκαν πριν αρχίσει να καταγράφεται.
  final DateTime? replacedDueAt;

  final String? note;

  TaskSnoozeEntry withNote(String? value) => TaskSnoozeEntry(
    snoozedAt: snoozedAt,
    dueAt: dueAt,
    replacedDueAt: replacedDueAt,
    note: value,
  );

  Map<String, dynamic> toJson() => {
    'snoozedAt': snoozedAt.toIso8601String(),
    if (dueAt != null) 'dueAt': dueAt!.toIso8601String(),
    if (replacedDueAt != null)
      'replacedDueAt': replacedDueAt!.toIso8601String(),
    'note': ?note,
  };

  /// Νέο format: `[{"snoozedAt":"...","dueAt":"...","replacedDueAt":"..."}]`·
  /// το παλιό ήταν λίστα από σκέτες ημερομηνίες (η νέα προθεσμία).
  static List<TaskSnoozeEntry> parseHistory(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final entries = <TaskSnoozeEntry>[];
      for (final item in decoded) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          final snoozedAt = _parse(map['snoozedAt']);
          final noteRaw = map['note']?.toString().trim();
          final note = (noteRaw != null && noteRaw.isNotEmpty) ? noteRaw : null;
          if (snoozedAt != null) {
            entries.add(
              TaskSnoozeEntry(
                snoozedAt: snoozedAt,
                dueAt: _parse(map['dueAt']),
                replacedDueAt: _parse(map['replacedDueAt']),
                note: note,
              ),
            );
          }
          continue;
        }
        final asDate = DateTime.tryParse(item.toString());
        if (asDate != null) {
          entries.add(TaskSnoozeEntry(snoozedAt: asDate, dueAt: asDate));
        }
      }
      return entries;
    } catch (_) {
      return const [];
    }
  }

  static DateTime? _parse(Object? value) =>
      value == null ? null : DateTime.tryParse(value.toString());
}
