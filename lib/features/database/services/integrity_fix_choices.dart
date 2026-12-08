import '../../../core/database/database_helper.dart';
import '../../../core/database/department_repository.dart';
import '../../../core/database/phone_repository.dart';
import '../../../core/database/user_repository.dart';
import '../../../core/services/settings_service.dart';
import '../../directory/models/catalog_validation_rules.dart';
import '../../directory/models/department_kind.dart';
import '../../directory/services/phone_transfer_split.dart';
import '../models/database_integrity_finding.dart';

/// Οι επιλογές που χρειάζεται ο διάλογος διόρθωσης ενός ευρήματος: σε ποια
/// τμήματα ή σε ποιους υπαλλήλους μπορεί να δοθεί το στοιχείο.
class IntegrityFixChoices {
  const IntegrityFixChoices({
    this.departments = const [],
    this.users = const [],
  });

  /// Ενεργά τμήματα (γραμμές `departments`).
  final List<Map<String, dynamic>> departments;

  /// Υπάλληλοι (γραμμές `users`) — μόνο για ορφανό τηλέφωνο.
  final List<Map<String, dynamic>> users;
}

/// Διαβάζει από τη βάση μόνο ό,τι προσφέρει ο διάλογος για το [checkType].
///
/// [affectedId]: η εγγραφή του ευρήματος — για ορφανό τηλέφωνο, το id του
/// τηλεφώνου, ώστε ένα εσωτερικό του κέντρου μας να μην προσφερθεί σε
/// εταιρεία ή εξωτερική μονάδα, ούτε στους ανθρώπους τους.
Future<IntegrityFixChoices> loadIntegrityFixChoices(
  IntegrityCheckType checkType, {
  int? affectedId,
}) async {
  final db = await DatabaseHelper.instance.database;
  final departments = DepartmentRepository(db);
  switch (checkType) {
    case IntegrityCheckType.orphanPhone:
      final allDepartments = await departments.getActiveDepartments();
      final allUsers = await UserRepository(db).getAllUsers();
      final number = affectedId == null
          ? null
          : await PhoneRepository(db).getNumberById(affectedId);
      if (number == null) {
        return IntegrityFixChoices(
          departments: allDepartments,
          users: allUsers,
        );
      }
      final rules = CatalogValidationRules.fromRawJson(
        await SettingsService().catalogs.getCatalogValidationRulesRaw(),
      );
      bool accepts(Object? kindValue) => departmentKindAcceptsPhones(
        kind: DepartmentKind.fromDbValue(kindValue),
        phones: [number],
        rules: rules,
      );
      final kindById = {
        for (final d in allDepartments) d['id'] as int: d['kind'],
      };
      return IntegrityFixChoices(
        departments: [
          for (final d in allDepartments)
            if (accepts(d['kind'])) d,
        ],
        // Υπάλληλος χωρίς τμήμα δεν είναι εκτός νοσοκομείου — μένει.
        users: [
          for (final u in allUsers)
            if (u['department_id'] == null ||
                accepts(kindById[u['department_id']]))
              u,
        ],
      );
    case IntegrityCheckType.usersWithoutDepartment:
    case IntegrityCheckType.usersInvalidDepartment:
    case IntegrityCheckType.equipmentInvalidDepartment:
      return IntegrityFixChoices(
        departments: await departments.getActiveDepartments(),
      );
    default:
      return const IntegrityFixChoices();
  }
}
