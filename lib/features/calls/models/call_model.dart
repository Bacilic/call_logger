import '../../../core/utils/history_entity_display_utils.dart';
import 'call_refined_source.dart';

/// Μοντέλο κλήσης (πίνακας calls).
class CallModel {
  CallModel({
    this.id,
    this.date,
    this.time,
    this.callerId,
    this.equipmentId,
    this.callerText,
    this.phoneText,
    this.departmentText,
    this.equipmentText,
    this.issue,
    this.solution,
    this.title,
    this.refinedSource,
    this.refinedAt,
    this.category,
    this.categoryId,
    this.status,
    this.duration,
    this.isPriority,
    this.lansweeperState,
    this.lansweeperMainTicketId,
    this.lansweeperLastSyncAt,
    this.createdByOperatorId,
    this.isDeleted = false,
    this.callerLinkedDeleted = false,
    this.equipmentLinkedDeleted = false,
    this.departmentLinkedDeleted = false,
    this.categoryLinkedDeleted = false,
  });

  final int? id;
  final String? date;
  final String? time;
  final int? callerId;
  final int? equipmentId;
  final String? callerText;
  final String? phoneText;
  final String? departmentText;
  final String? equipmentText;

  /// Η Περιγραφή κλήσης — ένα κείμενο, το καλύτερο διαθέσιμο: ξεκινά ως
  /// πρόχειρο του τηλεφώνου και η φόρμα Lansweeper το αντικαθιστά με το
  /// καθαρό κείμενο του ticket.
  final String? issue;

  /// Τι έγινε για να λυθεί — υπάρχει μόνο εδώ και στο ticket.
  final String? solution;

  /// Η σύντομη περίληψη της κλήσης, όπως γράφτηκε στη φόρμα του Lansweeper.
  ///
  /// Null σημαίνει «δεν υπάρχει» — ούτε η ΤΝ ούτε ο χειριστής έγραψαν δικό τους
  /// τίτλο, ή η κλήση δεν πέρασε ποτέ από τη φόρμα. Τότε οι λίστες δείχνουν την
  /// Περιγραφή, όπως έκαναν πάντα.
  final String? title;

  /// Πώς προέκυψε η Περιγραφή όταν πέρασε από εξευγενισμό: [CallRefinedSource].
  /// Null σημαίνει «δεν πέρασε ποτέ» — η Περιγραφή είναι ό,τι γράφτηκε στην ώρα
  /// της κλήσης.
  final String? refinedSource;

  /// Πότε γράφτηκε το εξευγενισμένο κείμενο (ISO 8601).
  final String? refinedAt;
  final String? category;
  final int? categoryId;
  final String? status;
  final int? duration;
  final int? isPriority;
  final String? lansweeperState;
  final String? lansweeperMainTicketId;
  final String? lansweeperLastSyncAt;

  /// Ποιος χειριστής κατέγραψε την κλήση — `null` για όσες γράφτηκαν πριν
  /// υπάρξει η έννοια (διαβάζονται «Χωρίς χρήστη»).
  ///
  /// Σκέτο id χωρίς δεσμό προς `operators`, όπως το [callerId]: ο πίνακας
  /// είναι γνωστός σε παλαιότερες εκδόσεις της εφαρμογής και δεν επιτρέπεται
  /// να δεσμεύει πίνακα που εκείνες αγνοούν. Γράφεται ΜΟΝΟ στη δημιουργία —
  /// καμία επεξεργασία δεν αλλάζει ποιος σήκωσε το τηλέφωνο.
  final int? createdByOperatorId;
  final bool isDeleted;

  /// Η συνδεδεμένη εγγραφή users είναι soft-deleted (ιστορική αλήθεια).
  final bool callerLinkedDeleted;

  /// Η συνδεδεμένη εγγραφή equipment είναι soft-deleted.
  final bool equipmentLinkedDeleted;

  /// Το τμήμα της κλήσης έχει διαγραφεί από τον Κατάλογο.
  ///
  /// **Βγαίνει από το όνομα, όχι από σύνδεση** — η κλήση δεν κρατά
  /// `department_id`. Ο κανόνας που ξεχωρίζει τη διαγραφή από το ορθογραφικό
  /// λάθος ζει στο `call_department_deleted_flag.dart`· εδώ φτάνει έτοιμη η
  /// απάντηση. Μόνο ερωτήματα που τη ζητούν ρητά τη γεμίζουν: για τα υπόλοιπα
  /// μένει `false`, δηλαδή «δεν ξέρω», που είναι και η ασφαλής σιωπή.
  final bool departmentLinkedDeleted;

  /// Η κατηγορία της κλήσης έχει διαγραφεί από τον Κατάλογο. Μόνο ερωτήματα
  /// που φέρνουν `category_is_deleted` τη γεμίζουν· αλλιώς μένει `false`.
  final bool categoryLinkedDeleted;

  factory CallModel.fromMap(Map<String, dynamic> map) {
    return CallModel(
      id: map['id'] as int?,
      date: map['date'] as String?,
      time: map['time'] as String?,
      callerId: map['caller_id'] as int?,
      equipmentId: map['equipment_id'] as int?,
      callerText: map['caller_text'] as String?,
      phoneText: map['phone_text'] as String?,
      departmentText: map['department_text'] as String?,
      equipmentText: map['equipment_text'] as String?,
      issue: map['issue'] as String?,
      solution: map['solution'] as String?,
      title: map['title'] as String?,
      refinedSource: map['refined_source'] as String?,
      refinedAt: map['refined_at'] as String?,
      category: map['category'] as String? ?? map['category_text'] as String?,
      categoryId: map['category_id'] as int?,
      status: map['status'] as String?,
      duration: map['duration'] as int?,
      isPriority: map['is_priority'] as int?,
      lansweeperState: map['lansweeper_state'] as String?,
      lansweeperMainTicketId: map['lansweeper_main_ticket_id'] as String?,
      lansweeperLastSyncAt: map['lansweeper_last_sync_at'] as String?,
      createdByOperatorId: map['created_by_operator_id'] as int?,
      isDeleted: (map['is_deleted'] as int?) == 1,
      callerLinkedDeleted: historyEntityIsDeleted(map['caller_is_deleted']),
      equipmentLinkedDeleted: historyEntityIsDeleted(
        map['equipment_is_deleted'],
      ),
      departmentLinkedDeleted: historyEntityIsDeleted(
        map['department_is_deleted'],
      ),
      categoryLinkedDeleted: historyEntityIsDeleted(map['category_is_deleted']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (date != null) 'date': date,
      if (time != null) 'time': time,
      if (callerId != null) 'caller_id': callerId,
      if (equipmentId != null) 'equipment_id': equipmentId,
      if (callerText != null) 'caller_text': callerText,
      if (phoneText != null) 'phone_text': phoneText,
      if (departmentText != null) 'department_text': departmentText,
      if (equipmentText != null) 'equipment_text': equipmentText,
      if (issue != null) 'issue': issue,
      if (solution != null) 'solution': solution,
      if (title != null) 'title': title,
      if (refinedSource != null) 'refined_source': refinedSource,
      if (refinedAt != null) 'refined_at': refinedAt,
      if (category != null) 'category_text': category,
      if (categoryId != null) 'category_id': categoryId,
      if (status != null) 'status': status,
      if (duration != null) 'duration': duration,
      if (isPriority != null) 'is_priority': isPriority,
      if (lansweeperState != null) 'lansweeper_state': lansweeperState,
      if (lansweeperMainTicketId != null)
        'lansweeper_main_ticket_id': lansweeperMainTicketId,
      if (lansweeperLastSyncAt != null)
        'lansweeper_last_sync_at': lansweeperLastSyncAt,
      // Πάντα παρόν, και με κενή τιμή: στήλη που λείπει από το toMap δεν
      // βγάζει λάθος, βγάζει σιωπή (μάθημα του schema_model_consistency_test).
      'created_by_operator_id': createdByOperatorId,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }
}
