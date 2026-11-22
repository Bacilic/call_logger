import '../../../core/database/department_repository.dart';
import '../../../core/database/sqlite_types.dart';
import '../../../core/utils/search_text_normalizer.dart';
import '../models/department_model.dart';
import 'bulk_action_undo_record.dart';

/// Πεδίο-στόχος του μαζικού Καθαρισμού τμημάτων.
///
/// Απόφαση Διευθυντή 29/07: ο Καθαρισμός αγγίζει **μόνο δικά του πεδία** —
/// ποτέ υπαλλήλους, εξοπλισμό ή τηλέφωνα. Αυτά δεν είναι χαρακτηριστικά του
/// τμήματος αλλά ανεξάρτητες οντότητες που το αναφέρουν· η τύχη τους
/// αποφασίζεται στον οδηγό διαγραφής τμήματος, ένα τμήμα τη φορά.
///
/// Το **Χρώμα** δεν καθαρίζεται: κάθε τμήμα καταλήγει πάντα με χρώμα (αν λείπει,
/// ανατίθεται αυτόματα στον χάρτη), άρα ο καθαρισμός θα ήταν απλώς «αλλαγή σε
/// άγνωστο χρώμα».
enum BulkDepartmentClearField { building, group, notes }

/// Τρόπος εφαρμογής μαζικών σημειώσεων τμήματος.
enum BulkDepartmentNotesMode { append, replace }

/// Στήλη του πίνακα `departments` ανά πεδίο καθαρισμού.
String bulkDepartmentClearColumn(BulkDepartmentClearField field) {
  switch (field) {
    case BulkDepartmentClearField.building:
      return 'building';
    case BulkDepartmentClearField.group:
      return 'group_name';
    case BulkDepartmentClearField.notes:
      return 'notes';
  }
}

String bulkDepartmentClearLabel(BulkDepartmentClearField field) {
  switch (field) {
    case BulkDepartmentClearField.building:
      return 'κτίριο';
    case BulkDepartmentClearField.group:
      return 'ομάδα';
    case BulkDepartmentClearField.notes:
      return 'σημειώσεις';
  }
}

/// Τρέχουσα τιμή του πεδίου καθαρισμού (για να ξεχωρίσουμε τα ήδη κενά).
String? bulkDepartmentClearValue(
  DepartmentModel d,
  BulkDepartmentClearField field,
) {
  switch (field) {
    case BulkDepartmentClearField.building:
      return d.building;
    case BulkDepartmentClearField.group:
      return d.groupName;
    case BulkDepartmentClearField.notes:
      return d.notes;
  }
}

/// Λίστα ονομάτων για μηνύματα: έως 5 ονομαστικά, μετά «+Ν ακόμη».
String bulkDepartmentNamesPreview(Iterable<DepartmentModel> departments) {
  final names = [
    for (final d in departments)
      if (d.name.trim().isNotEmpty) d.name.trim() else '—',
  ];
  if (names.isEmpty) return '';
  if (names.length <= 5) return names.join(', ');
  return '${names.take(5).join(', ')} +${names.length - 5} ακόμη';
}

/// Υπάρχουσες ομάδες, για προτάσεις στο ελεύθερο πεδίο «Ομάδα».
List<String> existingDepartmentGroups(Iterable<DepartmentModel> all) {
  final seen = <String, String>{};
  for (final d in all) {
    final g = d.groupName?.trim();
    if (g == null || g.isEmpty) continue;
    // Ο κοινός κανονικοποιητής: «Εργαστήρια» και «ΕΡΓΑΣΤΗΡΙΑ» (χωρίς τόνο,
    // όπως γράφονται τα ελληνικά κεφαλαία) είναι η ίδια ομάδα.
    seen.putIfAbsent(SearchTextNormalizer.normalizeForSearch(g), () => g);
  }
  final entries = seen.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
  return [for (final e in entries) e.value];
}

// ─────────────────────────── Σχέδιο καθαρισμού ───────────────────────────

/// Σχέδιο μαζικού καθαρισμού πεδίου τμήματος.
class BulkDepartmentClearPlan {
  const BulkDepartmentClearPlan({
    required this.field,
    required this.departments,
  });

  final BulkDepartmentClearField field;

  /// Μόνο όσα έχουν πράγματι τιμή στο πεδίο (τα ήδη κενά δεν μετράνε).
  final List<DepartmentModel> departments;

  bool get hasWork => departments.isNotEmpty;
}

BulkDepartmentClearPlan buildBulkDepartmentClearPlan({
  required List<DepartmentModel> selectedDepartments,
  required BulkDepartmentClearField field,
}) {
  return BulkDepartmentClearPlan(
    field: field,
    departments: [
      for (final d in selectedDepartments)
        if (d.id != null &&
            (bulkDepartmentClearValue(d, field) ?? '').trim().isNotEmpty)
          d,
    ],
  );
}

String bulkDepartmentClearConfirmationText(BulkDepartmentClearPlan plan) {
  final label = bulkDepartmentClearLabel(plan.field);
  return 'Θα καθαριστεί το πεδίο «$label» από ${plan.departments.length} '
      'τμήματα: ${bulkDepartmentNamesPreview(plan.departments)}.';
}

String bulkDepartmentClearResultMessage(BulkDepartmentClearPlan plan) {
  final label = bulkDepartmentClearLabel(plan.field);
  return 'Καθαρίστηκε το πεδίο «$label» από ${plan.departments.length} τμήματα.';
}

// ─────────────────────── Βοηθητικά ανάγνωσης σε txn ───────────────────────

const _kDepartmentUndoColumns = [
  'building',
  'color',
  'notes',
  'group_name',
  'map_hidden',
];

Future<Map<String, Object?>?> _departmentSnapshotInTxn(
  DatabaseExecutor txn,
  int departmentId,
) async {
  final rows = await txn.query(
    'departments',
    columns: _kDepartmentUndoColumns,
    where: 'id = ?',
    whereArgs: [departmentId],
    limit: 1,
  );
  if (rows.isEmpty) return null;
  return {for (final c in _kDepartmentUndoColumns) c: rows.first[c]};
}

// ─────────────────────── Εφαρμογές σε μία συναλλαγή ───────────────────────

/// Μαζική εγγραφή απλής στήλης τμήματος (κτίριο, χρώμα, ομάδα, σημειώσεις,
/// απόκρυψη χάρτη) ΜΕΣΑ στο [txn].
///
/// Κάθε τμήμα γράφεται μέσω του αποθετηρίου, ώστε να πάρει τη δική του
/// εγγραφή στο Ιστορικό, στην ίδια συναλλαγή.
Future<BulkActionUndoRecord> applyBulkDepartmentFieldInTxn(
  DatabaseExecutor txn,
  Database db, {
  required List<DepartmentModel> departments,
  required String column,
  required Object? value,
  BulkDepartmentNotesMode? notesMode,
}) async {
  if (departments.isEmpty) return const BulkActionUndoRecord();
  final repository = DepartmentRepository(db);
  final fieldsBefore = <int, Map<String, Object?>>{};

  for (final d in departments) {
    final id = d.id;
    if (id == null) continue;
    final snapshot = await _departmentSnapshotInTxn(txn, id);
    if (snapshot == null) continue;
    fieldsBefore[id] = snapshot;

    Object? next = value;
    if (notesMode == BulkDepartmentNotesMode.append) {
      final before = (snapshot[column] as String?)?.trim() ?? '';
      final addition = (value as String?)?.trim() ?? '';
      next = before.isEmpty ? addition : '$before\n$addition';
    }
    await repository.updateDepartment(
      id,
      {column: next},
      expected: null,
      executor: txn,
    );
  }

  return BulkActionUndoRecord(departmentFieldsBefore: fieldsBefore);
}

/// Μαζικός καθαρισμός πεδίου τμήματος ΜΕΣΑ στο [txn].
Future<BulkActionUndoRecord> applyBulkDepartmentClearInTxn(
  DatabaseExecutor txn,
  Database db,
  BulkDepartmentClearPlan plan,
) async {
  if (!plan.hasWork) return const BulkActionUndoRecord();
  return applyBulkDepartmentFieldInTxn(
    txn,
    db,
    departments: plan.departments,
    column: bulkDepartmentClearColumn(plan.field),
    value: null,
  );
}
