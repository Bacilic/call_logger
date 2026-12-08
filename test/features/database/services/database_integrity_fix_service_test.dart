import 'dart:io';

import 'package:call_logger/core/database/calls_search_index.dart';
import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/audit_service.dart';
import 'package:call_logger/core/database/phone_repository.dart';
import 'package:call_logger/core/database/user_repository.dart';
import 'package:call_logger/features/directory/services/asset_disconnect_models.dart';
import 'package:call_logger/features/directory/services/department_left_behind_assets.dart';
import 'package:call_logger/features/database/models/database_integrity_finding.dart';
import 'package:call_logger/features/database/models/integrity_fix_models.dart';
import 'package:call_logger/features/database/services/database_integrity_fix_service.dart';
import 'package:call_logger/features/database/services/database_integrity_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_setup.dart';

void main() {
  group('DatabaseIntegrityFixService', () {
    late DatabaseIntegrityFixService fixService;
    late DatabaseIntegrityService checkService;

    setUpAll(() async {
      initSqfliteFfiForTests();
      final dir = await Directory.systemTemp.createTemp('integrity_fix_test_');
      await DatabaseHelper.bindTestDatabaseFile('${dir.path}/integrity_fix.db');
      await DatabaseHelper.instance.database;
      fixService = DatabaseIntegrityFixService();
      checkService = DatabaseIntegrityService();
    });

    setUp(() async {
      await seedIsolatedTestDatabase();
      final db = await DatabaseHelper.instance.database;
      await db.delete('call_external_links');
      await db.delete('department_phones');
      await db.delete('audit_log');
      // Ολόκληρο το αρχείο στήνει **επίτηδες** σπασμένες αναφορές για να
      // ελέγξει ότι ο Fixer τις τακτοποιεί. Από την v38 η βάση τις απορρίπτει,
      // οπότε το στήσιμο πρέπει να παρακάμψει τον κανόνα που το ίδιο το
      // σενάριο παραβιάζει.
      await db.execute('PRAGMA foreign_keys = OFF');
    });

    tearDownAll(() async {
      await releaseCallLoggerTestDatabase();
    });

    test('junction cleanup removes orphan user_phones row', () async {
      final db = await DatabaseHelper.instance.database;
      final userId = await db.insert('users', {
        'first_name': 'X',
        'last_name': 'Y',
        'is_deleted': 1,
      });
      final phoneId = await db.insert('phones', {
        'number': '1111',
        'is_deleted': 0,
      });
      await db.insert('user_phones', {'user_id': userId, 'phone_id': phoneId});

      final before = await checkService.runCheck(
        IntegrityCheckType.orphanUserPhones,
      );
      expect(before, hasLength(1));

      final result = await fixService.applyFix(
        before.first,
        const IntegrityFixConfirm(),
      );
      expect(result.success, isTrue);

      final after = await checkService.runCheck(
        IntegrityCheckType.orphanUserPhones,
      );
      expect(after, isEmpty);

      final junction = await db.query(
        'user_phones',
        where: 'user_id = ? AND phone_id = ?',
        whereArgs: [userId, phoneId],
      );
      expect(junction, isEmpty);
    });

    test('rebuilds call search_index', () async {
      final db = await DatabaseHelper.instance.database;
      final callId = await db.insert('calls', {
        'phone_text': '4000',
        'status': 'completed',
        'search_index': '',
        'lansweeper_state': 'unsent',
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.callsMissingSearchIndex,
      );
      expect(findings, hasLength(1));

      final result = await fixService.applyFix(
        findings.first,
        const IntegrityFixConfirm(),
      );
      expect(result.success, isTrue);

      final row = await db.query('calls', where: 'id = ?', whereArgs: [callId]);
      final si = row.first['search_index'] as String?;
      expect(si, isNotNull);
      expect(si!.trim(), isNotEmpty);
    });

    // Το κενό ευρετήριο δεν είναι η μόνη βλάβη: ένα γεμάτο ευρετήριο γραμμένο
    // με παλιότερους κανόνες φαίνεται υγιές και δεν βρίσκεται.
    test('εντοπίζει και ξαναχτίζει ευρετήριο κλήσης σε παλιό κανόνα', () async {
      final db = await DatabaseHelper.instance.database;
      final callId = await db.insert('calls', {
        'phone_text': '4001',
        'caller_text': 'Βασίλης Δρόσος',
        'status': 'completed',
        // Η μορφή που έγραφε η εφαρμογή πριν τις 30/06/2026: τελικό «ς».
        'search_index': 'βασιλης δροσος 4001',
        'lansweeper_state': 'unsent',
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.callsMissingSearchIndex,
      );
      final mine = findings.where((f) => f.affectedId == callId).toList();
      expect(
        mine,
        hasLength(1),
        reason:
            'Ο έλεγχος πρέπει να πιάνει και το γεμάτο ευρετήριο που δεν '
            'συμφωνεί με τους σημερινούς κανόνες.',
      );
      expect(mine.first.title, contains('ξεπερασμένο'));

      final result = await fixService.applyFix(
        mine.first,
        const IntegrityFixConfirm(),
      );
      expect(result.success, isTrue);

      final row = await db.query('calls', where: 'id = ?', whereArgs: [callId]);
      expect(row.first['search_index'], contains('δροσοσ'));
    });

    test('rebuilds task search_index', () async {
      final db = await DatabaseHelper.instance.database;
      final now = DateTime.now().toIso8601String();
      final taskId = await db.insert('tasks', {
        'title': 'fix index task',
        'status': 'open',
        'search_index': '',
        'created_at': now,
        'updated_at': now,
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.tasksMissingSearchIndex,
      );
      final mine = findings.where((f) => f.affectedId == taskId).toList();
      expect(mine, hasLength(1));

      final result = await fixService.applyFix(
        mine.first,
        const IntegrityFixConfirm(),
      );
      expect(result.success, isTrue);

      final row = await db.query('tasks', where: 'id = ?', whereArgs: [taskId]);
      final si = row.first['search_index'] as String?;
      expect(si, isNotNull);
      expect(si!.trim(), isNotEmpty);
    });

    test('syncs task temporal inconsistency', () async {
      final db = await DatabaseHelper.instance.database;
      final created = '2026-06-10T12:00:00.000';
      final updated = '2026-06-09T12:00:00.000';
      final taskId = await db.insert('tasks', {
        'title': 'temporal task',
        'status': 'open',
        'search_index': 'x',
        'created_at': created,
        'updated_at': updated,
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.tasksTemporalInconsistency,
      );
      final mine = findings.where((f) => f.affectedId == taskId).toList();
      expect(mine, hasLength(1));

      final result = await fixService.applyFix(
        mine.first,
        const IntegrityFixConfirm(),
      );
      expect(result.success, isTrue);

      final row = await db.query('tasks', where: 'id = ?', whereArgs: [taskId]);
      expect(row.first['updated_at'], created);
    });

    test('fixes department name_key', () async {
      final db = await DatabaseHelper.instance.database;
      final deptId = await db.insert('departments', {
        'name': 'Νέο Τμήμα Fix',
        'name_key': 'wrong',
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.departmentsInvalidNameKey,
      );
      final mine = findings.where((f) => f.affectedId == deptId).toList();
      expect(mine, hasLength(1));

      final result = await fixService.applyFix(
        mine.first,
        const IntegrityFixConfirm(),
      );
      expect(result.success, isTrue);

      final row = await db.query(
        'departments',
        where: 'id = ?',
        whereArgs: [deptId],
      );
      expect(row.first['name_key'], mine.first.context['expectedNameKey']);
    });

    test('rebuilds audit search_text', () async {
      final db = await DatabaseHelper.instance.database;
      final auditId = await db.insert('audit_log', {
        'action': 'TEST',
        'timestamp': DateTime.now().toIso8601String(),
        'user_performing': 'tester',
        'details': 'δοκιμή audit',
        'entity_type': AuditEntityTypes.user,
        'entity_id': 1,
        'entity_name': 'Test User',
        'search_text': '',
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.auditMissingSearchText,
      );
      final mine = findings.where((f) => f.affectedId == auditId).toList();
      expect(mine, hasLength(1));

      final result = await fixService.applyFix(
        mine.first,
        const IntegrityFixConfirm(),
      );
      expect(result.success, isTrue);

      final row = await db.query(
        'audit_log',
        where: 'id = ?',
        whereArgs: [auditId],
      );
      final st = row.first['search_text'] as String?;
      expect(st, isNotNull);
      expect(st!.trim(), isNotEmpty);
    });

    test('pragma finding rejects inline fix', () async {
      const finding = DatabaseIntegrityFinding(
        severity: IntegritySeverity.critical,
        category: IntegrityCategory.technicalFlow,
        checkType: IntegrityCheckType.pragmaQuickCheck,
        title: 'PRAGMA fail',
        description: 'corrupt',
      );
      final result = await fixService.applyFix(
        finding,
        const IntegrityFixConfirm(),
      );
      expect(result, isA<IntegrityFixFailure>());
    });

    test('single task deleted FK fix clears only one field', () async {
      final db = await DatabaseHelper.instance.database;
      final now = DateTime.now().toIso8601String();
      final taskId = await db.insert('tasks', {
        'title': 'Multi invalid FK task',
        'status': 'open',
        'search_index': 'multi invalid fk',
        'caller_id': 990011,
        'equipment_id': 990012,
        'department_id': 990013,
        'phone_id': 990014,
        'created_at': now,
        'updated_at': now,
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.tasksDeletedLinkedEntities,
      );
      expect(findings, hasLength(4));
      expect(
        findings.map((f) => f.findingKey).toSet(),
        hasLength(4),
        reason: 'κάθε ανύπαρκτο πεδίο πρέπει να έχει μοναδικό findingKey',
      );

      final callerFinding = findings.firstWhere(
        (f) => f.context['invalidField'] == 'caller_id',
      );
      final result = await fixService.applyFix(
        callerFinding,
        const IntegrityFixConfirm(),
      );
      expect(result, isA<IntegrityFixSuccess>());

      final row = await db.query('tasks', where: 'id = ?', whereArgs: [taskId]);
      expect(row.first['caller_id'], isNull);
      expect(row.first['equipment_id'], 990012);
      expect(row.first['department_id'], 990013);
      expect(row.first['phone_id'], 990014);

      final after = await checkService.runCheck(
        IntegrityCheckType.tasksDeletedLinkedEntities,
      );
      expect(after, hasLength(3));
      expect(
        after.map((f) => f.context['invalidField']).toSet(),
        equals({'equipment_id', 'department_id', 'phone_id'}),
      );
    });

    test('bulk fix creates separate audit entries', () async {
      final db = await DatabaseHelper.instance.database;
      final userId1 = await db.insert('users', {
        'first_name': 'A',
        'last_name': 'One',
        'is_deleted': 1,
      });
      final userId2 = await db.insert('users', {
        'first_name': 'B',
        'last_name': 'Two',
        'is_deleted': 1,
      });
      final phone1 = await db.insert('phones', {
        'number': '9001',
        'is_deleted': 0,
      });
      final phone2 = await db.insert('phones', {
        'number': '9002',
        'is_deleted': 0,
      });
      await db.insert('user_phones', {'user_id': userId1, 'phone_id': phone1});
      await db.insert('user_phones', {'user_id': userId2, 'phone_id': phone2});

      final findings = await checkService.runCheck(
        IntegrityCheckType.orphanUserPhones,
      );
      expect(findings.length, greaterThanOrEqualTo(2));

      final bulk = await fixService.applyBulkFix(findings);
      expect(bulk.successCount, findings.length);

      final auditRows = await db.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: [DatabaseHelper.auditActionIntegrityFix],
      );
      expect(auditRows.length, greaterThanOrEqualTo(findings.length));
    });

    test('SQLITE_BUSY returns IntegrityFixLockFailure', () async {
      final db = await DatabaseHelper.instance.database;
      final callId = await db.insert('calls', {
        'phone_text': '5000',
        'status': 'completed',
        'search_index': '',
        'lansweeper_state': 'unsent',
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.callsMissingSearchIndex,
      );
      final mine = findings.where((f) => f.affectedId == callId).toList();
      expect(mine, hasLength(1));

      final lockingService = DatabaseIntegrityFixService(
        searchIndexFactory: (database) => _LockingCallsSearchIndex(database),
      );
      final result = await lockingService.applyFix(
        mine.first,
        const IntegrityFixConfirm(),
      );
      expect(result, isA<IntegrityFixLockFailure>());
      final lock = result as IntegrityFixLockFailure;
      expect(lock.dbPath, isNotEmpty);
    });

    test('user department fix audit contains human labels', () async {
      final db = await DatabaseHelper.instance.database;
      final deptId = await db.insert('departments', {
        'name': 'Κουζίνα',
        'name_key': 'κουζινα',
        'is_deleted': 0,
      });
      final userId = await db.insert('users', {
        'first_name': 'Μαρία',
        'last_name': 'Πανά',
        'department_id': null,
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.usersWithoutDepartment,
      );
      final mine = findings.where((f) => f.affectedId == userId).toList();
      expect(mine, hasLength(1));

      final result = await fixService.applyFix(
        mine.first,
        IntegrityFixAssignDepartment(deptId),
      );
      expect(result.success, isTrue);

      final auditRows = await db.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: [DatabaseHelper.auditActionIntegrityFix],
        orderBy: 'id DESC',
        limit: 1,
      );
      expect(auditRows, isNotEmpty);
      final details = auditRows.first['details'] as String? ?? '';
      expect(details, contains('Πανά'));
      expect(details, contains('Κουζίνα'));
    });

    // Ό,τι δεν ακολουθεί τον υπάλληλο σε εταιρεία γράφεται μαζί με την
    // ανάθεση (απόφαση 03/12/2026: μεταφορά ή κατάργηση).
    test(
      'ανάθεση σε εταιρεία: το εσωτερικό πάει στο τμήμα που διαλέχτηκε',
      () async {
        final db = await DatabaseHelper.instance.database;
        final companyId = await db.insert('departments', {
          'name': 'DataMed',
          'name_key': 'datamed',
          'kind': 'company',
          'is_deleted': 0,
        });
        final hospitalId = await db.insert('departments', {
          'name': 'Γραμματεία ΤΕΠ',
          'name_key': 'γραμματεια τεπ',
          'is_deleted': 0,
        });
        final userId = await db.insert('users', {
          'first_name': 'Βαρβάρα',
          'last_name': 'Τεχνικού',
          'department_id': null,
          'is_deleted': 0,
        });
        await UserRepository(db).replaceUserPhones(userId, ['2534']);

        final findings = await checkService.runCheck(
          IntegrityCheckType.usersWithoutDepartment,
        );
        final mine = findings.firstWhere((f) => f.affectedId == userId);

        final result = await fixService.applyFix(
          mine,
          IntegrityFixAssignDepartment(
            companyId,
            leftBehind: [
              DepartmentEmployeeLeftBehind(
                userId: userId,
                phoneBatch: SharedAssetDisconnectBatchResult(
                  phoneTransfers: {
                    '2534': SharedAssetTransferTarget.existing(hospitalId),
                  },
                ),
              ),
            ],
          ),
        );
        expect(result.success, isTrue);

        final phones = PhoneRepository(db);
        expect(await phones.holderUserIds('2534'), isEmpty);
        expect(await phones.sharedDepartmentIds('2534'), {hospitalId});
        final user = await db.query(
          'users',
          where: 'id = ?',
          whereArgs: [userId],
        );
        expect(user.single['department_id'], companyId);
      },
    );

    test('soft deletes user without department', () async {
      final db = await DatabaseHelper.instance.database;
      final userId = await db.insert('users', {
        'first_name': 'Χωρίς',
        'last_name': 'Τμήμα',
        'department_id': null,
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.usersWithoutDepartment,
      );
      final mine = findings.where((f) => f.affectedId == userId).toList();
      expect(mine, hasLength(1));

      final result = await fixService.applyFix(
        mine.first,
        const IntegrityFixSoftDeleteUser(),
      );
      expect(result.success, isTrue);

      final row = await db.query('users', where: 'id = ?', whereArgs: [userId]);
      expect(row.first['is_deleted'], 1);

      final after = await checkService.runCheck(
        IntegrityCheckType.usersWithoutDepartment,
      );
      expect(after.where((f) => f.affectedId == userId), isEmpty);
    });

    test('disconnects phone from hard-missing department', () async {
      final db = await DatabaseHelper.instance.database;
      final phoneId = await db.insert('phones', {
        'number': '6100-missing-dept',
        'department_id': 990101,
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.phoneInvalidDepartment,
      );
      final mine = findings.where((f) => f.affectedId == phoneId).toList();
      expect(mine, hasLength(1));

      final result = await fixService.applyFix(
        mine.first,
        const IntegrityFixConfirm(),
      );
      expect(result.success, isTrue);

      final row = await db.query(
        'phones',
        where: 'id = ?',
        whereArgs: [phoneId],
      );
      expect(row.first['department_id'], isNull);

      final after = await checkService.runCheck(
        IntegrityCheckType.phoneInvalidDepartment,
      );
      expect(after.where((f) => f.affectedId == phoneId), isEmpty);

      final audits = await db.query(
        'audit_log',
        where: 'action = ? AND entity_id = ?',
        whereArgs: [DatabaseHelper.auditActionIntegrityFix, phoneId],
      );
      expect(audits, isNotEmpty);
    });

    test('disconnects equipment from hard-missing department', () async {
      final db = await DatabaseHelper.instance.database;
      final equipmentId = await db.insert('equipment', {
        'code_equipment': 'EQ-FIX-MISSING-DEPT',
        'department_id': 990301,
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.equipmentInvalidDepartment,
      );
      final mine = findings.where((f) => f.affectedId == equipmentId).toList();
      expect(mine, hasLength(1));

      final result = await fixService.applyFix(
        mine.first,
        const IntegrityFixConfirm(),
      );
      expect(result.success, isTrue);

      final row = await db.query(
        'equipment',
        where: 'id = ?',
        whereArgs: [equipmentId],
      );
      expect(row.first['department_id'], isNull);

      final after = await checkService.runCheck(
        IntegrityCheckType.equipmentInvalidDepartment,
      );
      expect(after.where((f) => f.affectedId == equipmentId), isEmpty);

      final audits = await db.query(
        'audit_log',
        where: 'action = ? AND entity_id = ?',
        whereArgs: [DatabaseHelper.auditActionIntegrityFix, equipmentId],
      );
      expect(audits, isNotEmpty);
    });

    test(
      'assigns equipment with hard-missing department to an active one',
      () async {
        final db = await DatabaseHelper.instance.database;
        final storeId = await db.insert('departments', {
          'name': 'Αποθήκη Fix Equipment',
          'name_key': 'αποθηκη fix equipment',
          'is_deleted': 0,
        });
        final equipmentId = await db.insert('equipment', {
          'code_equipment': 'EQ-FIX-ASSIGN-DEPT',
          'department_id': 990302,
          'is_deleted': 0,
        });

        final findings = await checkService.runCheck(
          IntegrityCheckType.equipmentInvalidDepartment,
        );
        final mine = findings
            .where((f) => f.affectedId == equipmentId)
            .toList();
        expect(mine, hasLength(1));

        final result = await fixService.applyFix(
          mine.first,
          IntegrityFixAssignDepartment(storeId),
        );
        expect(result.success, isTrue);

        final row = await db.query(
          'equipment',
          where: 'id = ?',
          whereArgs: [equipmentId],
        );
        expect(
          row.first['department_id'],
          storeId,
          reason: 'Το μηχάνημα μένει χρεωμένο σε τμήμα — δεν γίνεται ορφανό',
        );

        final after = await checkService.runCheck(
          IntegrityCheckType.equipmentInvalidDepartment,
        );
        expect(after.where((f) => f.affectedId == equipmentId), isEmpty);

        final audits = await db.query(
          'audit_log',
          where: 'action = ? AND entity_id = ?',
          whereArgs: [DatabaseHelper.auditActionIntegrityFix, equipmentId],
        );
        expect(audits, isNotEmpty);
      },
    );

    test('clears department floor and map placement columns', () async {
      final db = await DatabaseHelper.instance.database;
      final deptId = await db.insert('departments', {
        'name': 'Dept Fix Floor',
        'name_key': 'dept_fix_floor',
        'floor_id': 990201,
        'map_floor': 990201,
        'map_x': 50.0,
        'map_y': 60.0,
        'map_width': 30.0,
        'map_height': 20.0,
        'map_rotation': 15.0,
        'color': '#FF0000',
        'is_deleted': 0,
      });

      final findings = await checkService.runCheck(
        IntegrityCheckType.departmentInvalidFloor,
      );
      final mine = findings.where((f) => f.affectedId == deptId).toList();
      expect(mine, hasLength(1));

      final result = await fixService.applyFix(
        mine.first,
        const IntegrityFixConfirm(),
      );
      expect(result.success, isTrue);

      final row = await db.query(
        'departments',
        where: 'id = ?',
        whereArgs: [deptId],
      );
      expect(row.first['floor_id'], isNull);
      expect(row.first['map_floor'], isNull);
      expect(row.first['map_x'], 0.0);
      expect(row.first['map_y'], 0.0);
      expect(row.first['map_width'], 0.0);
      expect(row.first['map_height'], 0.0);
      expect(row.first['map_rotation'], 0.0);
      expect(row.first['color'], '#FF0000');

      final after = await checkService.runCheck(
        IntegrityCheckType.departmentInvalidFloor,
      );
      expect(after.where((f) => f.affectedId == deptId), isEmpty);

      final audits = await db.query(
        'audit_log',
        where: 'action = ? AND entity_id = ?',
        whereArgs: [DatabaseHelper.auditActionIntegrityFix, deptId],
      );
      expect(audits, isNotEmpty);
    });

    // Δύο διαγνωστικά δεν διορθώνονται από τα δεδομένα, για διαφορετικό λόγο
    // το καθένα — και τα δύο οφείλουν να το ΛΕΝΕ, όχι να ανταποκρίνονται με
    // ψεύτικη επιτυχία που σβήνει το εύρημα από την οθόνη.
    group('τα δύο που δεν διορθώνονται', () {
      DatabaseIntegrityFinding findingOf(IntegrityCheckType type) {
        return DatabaseIntegrityFinding(
          severity: IntegritySeverity.critical,
          category: IntegrityCategory.referential,
          checkType: type,
          title: type.displayNameEl,
          description: 'σενάριο ελέγχου',
        );
      }

      test('ο έλεγχος SQLite αρνείται ρητά', () async {
        final result = await fixService.applyFix(
          findingOf(IntegrityCheckType.pragmaQuickCheck),
          const IntegrityFixConfirm(),
        );
        expect(result, isA<IntegrityFixFailure>());
      });

      // ΤΟ ΣΦΑΛΜΑ: ο χρήστης πατά «Διόρθωση», η εφαρμογή λέει ότι έγινε, το
      // εύρημα φεύγει από τη λίστα — και τίποτα δεν άλλαξε.
      test('οι παραβιάσεις κανόνων ΔΕΝ δηλώνουν ψεύτικη επιτυχία', () async {
        final result = await fixService.applyFix(
          findingOf(IntegrityCheckType.foreignKeyViolations),
          const IntegrityFixConfirm(),
        );
        expect(
          result,
          isA<IntegrityFixFailure>(),
          reason:
              'Ο εκτελεστής δεν αγγίζει τα δεδομένα για αυτόν τον τύπο. Αν '
              'απαντήσει «επιτυχία», η οθόνη σβήνει το εύρημα σαν λυμένο.',
        );
      });

      // Και τα δύο πρέπει να μένουν έξω από τη «Διόρθωση όλων»: εκεί δεν
      // υπάρχει καν βλέμμα χρήστη να προσέξει ότι κάτι δεν έγινε.
      test('κανένα από τα δύο δεν μπαίνει στη «Διόρθωση όλων»', () {
        expect(IntegrityCheckType.pragmaQuickCheck.allowsBulkFix, isFalse);
        expect(IntegrityCheckType.foreignKeyViolations.allowsBulkFix, isFalse);
      });
    });
  });
}

class _LockingCallsSearchIndex extends CallsSearchIndex {
  const _LockingCallsSearchIndex(super.db);

  @override
  Future<void> rebuildSearchIndexForCallId(int callId) async {
    throw Exception('SqliteException(5): database is locked');
  }
}
