import '../../../core/database/department_repository.dart';
import '../../../core/database/equipment_repository.dart';
import '../../../core/database/integrity_service.dart';
import '../../../core/database/phone_repository.dart';
import '../../../core/database/sqlite_types.dart';
import '../../../core/database/user_repository.dart';

/// Μηχάνημα που η καταχώρηση πήρε από τους κατόχους του σε άλλο τμήμα.
typedef QuickAddMovedEquipment = ({
  int equipmentId,
  String equipmentCode,
  List<int> previousOwnerIds,
});

/// Τι **γέννησε** μία γρήγορη καταχώρηση — το υλικό της αναίρεσης.
///
/// Κρατά τις δημιουργίες, και ένα μόνο είδος μετακίνησης: το μηχάνημα που
/// ο νέος καλών πήρε από κάτοχο άλλου τμήματος ([movedEquipment]). Η αναίρεση
/// σβήνει τον νέο καλούντα· χωρίς επιστροφή στους προηγούμενους κατόχους το
/// μηχάνημα θα έμενε χωρίς κάτοχο — και συχνά χωρίς τμήμα.
///
/// Η εκκρεμότητα που γεννά η ίδια ροή κρατά μόνο **σε ποιον δείχνει** — δεν
/// ξεχωρίζει τι ήταν καινούριο, γι' αυτό δεν μπορεί να θεμελιώσει αναίρεση.
class QuickAddUndoRecord {
  const QuickAddUndoRecord({
    this.createdDepartmentId,
    this.createdDepartmentName,
    this.createdUserId,
    this.createdUserName,
    this.createdPhone,
    this.createdEquipmentCode,
    this.movedEquipment,
  });

  static const empty = QuickAddUndoRecord();

  /// Τμήμα που δεν υπήρχε πριν από την καταχώρηση.
  final int? createdDepartmentId;
  final String? createdDepartmentName;

  /// Υπάλληλος που δημιουργήθηκε ως νέος καλών.
  final int? createdUserId;
  final String? createdUserName;

  /// Τηλέφωνο που μπήκε πρώτη φορά στον κατάλογο.
  final String? createdPhone;

  /// Κωδικός εξοπλισμού που μπήκε πρώτη φορά στον κατάλογο.
  final String? createdEquipmentCode;

  /// Μηχάνημα που επιστρέφει στους προηγούμενους κατόχους του με την αναίρεση.
  final QuickAddMovedEquipment? movedEquipment;

  bool get isEmpty =>
      createdDepartmentId == null &&
      createdUserId == null &&
      createdPhone == null &&
      createdEquipmentCode == null &&
      movedEquipment == null;

  bool get isNotEmpty => !isEmpty;

  QuickAddUndoRecord copyWith({
    int? createdDepartmentId,
    String? createdDepartmentName,
    int? createdUserId,
    String? createdUserName,
    String? createdPhone,
    String? createdEquipmentCode,
    QuickAddMovedEquipment? movedEquipment,
  }) {
    return QuickAddUndoRecord(
      createdDepartmentId: createdDepartmentId ?? this.createdDepartmentId,
      createdDepartmentName:
          createdDepartmentName ?? this.createdDepartmentName,
      createdUserId: createdUserId ?? this.createdUserId,
      createdUserName: createdUserName ?? this.createdUserName,
      createdPhone: createdPhone ?? this.createdPhone,
      createdEquipmentCode: createdEquipmentCode ?? this.createdEquipmentCode,
      movedEquipment: movedEquipment ?? this.movedEquipment,
    );
  }
}

/// Τι ακριβώς θα σβηστεί, σε μία πρόταση προς τον χρήστη.
///
/// Απαριθμεί **μόνο ό,τι υπάρχει**: κουμπί που υπόσχεται διαγραφή τμήματος
/// χωρίς να έχει δημιουργηθεί τμήμα είναι μήνυμα-ψέμα.
String quickAddUndoSummary(QuickAddUndoRecord record) {
  final parts = <String>[
    if (record.createdUserName?.trim().isNotEmpty == true)
      'ο υπάλληλος «${record.createdUserName!.trim()}»',
    if (record.createdPhone?.trim().isNotEmpty == true)
      'το τηλέφωνο ${record.createdPhone!.trim()}',
    if (record.createdEquipmentCode?.trim().isNotEmpty == true)
      'ο εξοπλισμός ${record.createdEquipmentCode!.trim()}',
    if (record.createdDepartmentName?.trim().isNotEmpty == true)
      'το τμήμα «${record.createdDepartmentName!.trim()}»',
  ];
  final moved = record.movedEquipment;
  final returned = moved == null
      ? null
      : 'ο εξοπλισμός ${moved.equipmentCode} επέστρεψε στον προηγούμενο '
            'κάτοχό του';
  if (parts.isEmpty) {
    return returned == null
        ? 'Δεν υπάρχει τίποτα προς αναίρεση'
        : 'Αναίρεση: $returned';
  }
  final String deleted;
  if (parts.length == 1) {
    deleted = 'Αναίρεση: διαγράφηκε ${parts.single}';
  } else {
    final last = parts.removeLast();
    deleted = 'Αναίρεση: διαγράφηκαν ${parts.join(', ')} και $last';
  }
  if (returned == null) return deleted;
  // Δύο προτάσεις: τελεία και στο τέλος.
  final sentence = returned[0].toUpperCase() + returned.substring(1);
  return '$deleted. $sentence.';
}

/// Εκτελεί την αναίρεση μιας γρήγορης καταχώρησης.
///
/// **Η σειρά είναι κανόνας, όχι προτίμηση:** πρώτα φεύγουν όσα κατοικούν στο
/// τμήμα (υπάλληλος, τηλέφωνο, εξοπλισμός) και τελευταίο το ίδιο το τμήμα —
/// αλλιώς θα σβηνόταν ενώ ακόμη το κατοικεί κάποιος. Το μηχάνημα που πήρε ο
/// νέος καλών επιστρέφει στους προηγούμενους κατόχους του αμέσως μόλις
/// εκείνος σβηστεί.
///
/// **Όλα ή τίποτα:** ο καλών δίνει ως [executor] ανοιχτή συναλλαγή, και κάθε
/// βήμα — μαζί με την εκκρεμότητα του κύκλου ([createdTaskId]) — γράφει μέσα
/// της. Μια αποτυχία στη μέση δεν αφήνει μισή αναίρεση.
Future<void> applyQuickAddUndo(
  QuickAddUndoRecord record, {
  required Transaction executor,
  required UserRepository users,
  required PhoneRepository phones,
  required EquipmentRepository equipment,
  required DepartmentRepository departments,
  required IntegrityService integrity,
  int? createdTaskId,
}) async {
  if (createdTaskId != null) {
    await integrity.softDeleteTaskInTxn(executor, createdTaskId);
  }

  final createdUserId = record.createdUserId;
  if (createdUserId != null) {
    await users.deleteUsers([createdUserId], executor: executor);
  }

  final moved = record.movedEquipment;
  if (moved != null) {
    for (final ownerId in moved.previousOwnerIds) {
      await equipment.linkUserToEquipment(
        ownerId,
        moved.equipmentId,
        executor: executor,
      );
    }
  }

  final createdPhone = record.createdPhone?.trim();
  if (createdPhone != null && createdPhone.isNotEmpty) {
    final id = await phones.getPhoneIdByNumber(
      createdPhone,
      executor: executor,
    );
    if (id != null) {
      await phones.softDeletePhones([id], executor: executor);
    }
  }

  final createdEquipment = record.createdEquipmentCode?.trim();
  if (createdEquipment != null && createdEquipment.isNotEmpty) {
    final id = await equipment.getEquipmentIdByCode(
      createdEquipment,
      executor: executor,
    );
    if (id != null) {
      await equipment.deleteEquipments([id], executor: executor);
    }
  }

  final createdDepartmentId = record.createdDepartmentId;
  if (createdDepartmentId != null) {
    await departments.softDeleteDepartments([
      createdDepartmentId,
    ], executor: executor);
  }
}
