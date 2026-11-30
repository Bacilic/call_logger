import '../../../core/utils/deleted_links_still_shown.dart';
import '../models/task.dart';

/// Ποια από τα συνδεδεμένα στοιχεία της εκκρεμότητας (καλών, τμήμα,
/// εξοπλισμός) έχουν διαγραφεί από τον Κατάλογο **και** φαίνονται ακόμη
/// αμετάβλητα στη φόρμα επεξεργασίας. Ο κανόνας: [deletedLinksStillShown].
///
/// Επιστρέφει τα κείμενα με τη σειρά καλών → τμήμα → εξοπλισμός.
List<String> taskDeletedLinksStillShown(
  Task task, {
  required String callerText,
  required String departmentText,
  required String equipmentText,
}) => deletedLinksStillShown([
  (
    deleted: task.callerLinkedDeleted,
    saved: task.userText,
    current: callerText,
  ),
  (
    deleted: task.departmentLinkedDeleted,
    saved: task.departmentText,
    current: departmentText,
  ),
  (
    deleted: task.equipmentLinkedDeleted,
    saved: task.equipmentText,
    current: equipmentText,
  ),
]);
