// Ατομικότητα σύνθετης επεξεργασίας κοινόχρηστων στοιχείων τμήματος.
//
// Συμβόλαιο: κάθε σύνθετη μετάβαση δεδομένων εκτελείται σε ΜΙΑ συναλλαγή —
// διακοπή/σφάλμα στη μέση δεν αφήνει μισοτελειωμένη κατάσταση.
//
//   flutter test test/features/directory/department_shared_assets_atomicity_test.dart

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/phone_repository.dart';
import 'package:call_logger/core/database/user_repository.dart';
import 'package:call_logger/core/services/lookup_service.dart';
import 'package:call_logger/features/calls/provider/lookup_provider.dart';
import 'package:call_logger/features/directory/providers/department_directory_provider.dart';
import 'package:call_logger/features/directory/services/asset_disconnect_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_setup.dart';

void main() {
  registerCallLoggerIsolatedDatabaseHooks();

  group('updateDepartmentSharedAssets — ατομικότητα', () {
    setUp(() async {
      await bindCallLoggerIsolatedTestDatabase();
    });

    test(
      'σφάλμα ελέγχου στη μέση αναιρεί και τις ήδη γραμμένες '
      'αλλαγές τηλεφώνων (μία συναλλαγή, όχι μισοτελειωμένη κατάσταση)',
      () async {
        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);
        await container.read(lookupServiceProvider.future);

        final db = await DatabaseHelper.instance.database;
        final deptRows = await db.query(
          'departments',
          where: 'name = ? AND COALESCE(is_deleted, 0) = 0',
          whereArgs: [kTestDepartmentName],
          limit: 1,
        );
        expect(deptRows, isNotEmpty);
        final deptId = deptRows.first['id'] as int;

        // Κοινόχρηστο τηλέφωνο τμήματος + κοινόχρηστος εξοπλισμός χωρίς κάτοχο.
        const directPhone = '2109998877';
        await PhoneRepository(db).addDepartmentDirectPhone(deptId, directPhone);
        await db.insert('equipment', {
          'code_equipment': 'EQ-ΑΤΟΜΙΚΟ',
          'type': 'Desktop',
          'department_id': deptId,
          'is_deleted': 0,
        });
        await LookupService.instance.loadFromDatabase(forceRefresh: true);

        final notifier = container.read(departmentDirectoryProvider.notifier);

        // Αφαίρεση ΚΑΙ του τηλεφώνου ΚΑΙ του εξοπλισμού· ο εξοπλισμός δεν έχει
        // ούτε κάτοχο ούτε διάθεση (μεταφορά/διαγραφή) → ο έλεγχος σκάει ΑΦΟΥ
        // έχει προηγηθεί η αφαίρεση του τηλεφώνου.
        await expectLater(
          notifier.updateDepartmentSharedAssets(
            deptId,
            sharedPhones: const [],
            sharedEquipmentCodes: const [],
          ),
          throwsA(isA<StateError>()),
        );

        final phoneRows = await db.rawQuery(
          '''
        SELECT dp.phone_id
        FROM department_phones dp
        JOIN phones p ON p.id = dp.phone_id
        WHERE dp.department_id = ? AND p.number = ?
        ''',
          [deptId, directPhone],
        );
        expect(
          phoneRows,
          isNotEmpty,
          reason:
              'η αφαίρεση τηλεφώνου πρέπει να αναιρείται όταν αποτύχει '
              'επόμενο βήμα της ίδιας αποθήκευσης',
        );
      },
    );

    // Τα νέα τμήματα μεταφοράς γεννιούνται ΜΟΝΟ στην εγγραφή, στην ίδια
    // συναλλαγή: μια ερώτηση που ακυρώνεται πριν, ή μια εγγραφή που σκάει,
    // δεν αφήνει άδειο τμήμα στον Κατάλογο.
    group('μεταφορά σε νέο τμήμα', () {
      Future<int> seed() async {
        final db = await DatabaseHelper.instance.database;
        final deptRows = await db.query(
          'departments',
          where: 'name = ? AND COALESCE(is_deleted, 0) = 0',
          whereArgs: [kTestDepartmentName],
          limit: 1,
        );
        final deptId = deptRows.first['id'] as int;
        await db.insert('equipment', {
          'code_equipment': 'EQ-ΜΕΤΑΦΟΡΑ',
          'type': 'Desktop',
          'department_id': deptId,
          'is_deleted': 0,
        });
        await LookupService.instance.loadFromDatabase(forceRefresh: true);
        return deptId;
      }

      Future<int> departmentsNamed(String name) async {
        final db = await DatabaseHelper.instance.database;
        return (await db.query(
          'departments',
          where: 'name = ? AND COALESCE(is_deleted, 0) = 0',
          whereArgs: [name],
        )).length;
      }

      test(
        'το νέο τμήμα δημιουργείται με την εγγραφή και παίρνει τον εξοπλισμό',
        () async {
          final container = ProviderContainer(
            overrides: callLoggerTestProviderOverrides(),
          );
          addTearDown(container.dispose);
          await container.read(lookupServiceProvider.future);
          final deptId = await seed();
          final notifier = container.read(departmentDirectoryProvider.notifier);

          await notifier.updateDepartmentSharedAssets(
            deptId,
            sharedPhones: const [],
            sharedEquipmentCodes: const [],
            equipmentTransfers: const {
              'EQ-ΜΕΤΑΦΟΡΑ': SharedAssetTransferTarget.createNew('Αποθήκη Β'),
            },
          );

          expect(await departmentsNamed('Αποθήκη Β'), 1);
        },
      );

      test('αποτυχία της εγγραφής δεν αφήνει το νέο τμήμα πίσω', () async {
        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);
        await container.read(lookupServiceProvider.future);
        final deptId = await seed();
        final db = await DatabaseHelper.instance.database;
        await db.execute(
          'CREATE TRIGGER refuse_eq_update BEFORE UPDATE ON equipment '
          "BEGIN SELECT RAISE(ABORT, 'database is locked'); END",
        );
        addTearDown(
          () => db.execute('DROP TRIGGER IF EXISTS refuse_eq_update'),
        );
        final notifier = container.read(departmentDirectoryProvider.notifier);

        await expectLater(
          notifier.updateDepartmentSharedAssets(
            deptId,
            sharedPhones: const [],
            sharedEquipmentCodes: const [],
            equipmentTransfers: const {
              'EQ-ΜΕΤΑΦΟΡΑ': SharedAssetTransferTarget.createNew('Αποθήκη Γ'),
            },
          ),
          throwsA(anything),
        );

        expect(await departmentsNamed('Αποθήκη Γ'), 0);
      });
    });

    // Τμήμα που φεύγει από το νοσοκομείο: εσωτερικό υπαλλήλου του που
    // μεταφέρεται φεύγει μόνο από τους δικούς του υπαλλήλους.
    test(
      'μεταφορά εσωτερικού: φεύγει από τον υπάλληλο του τμήματος, όχι από '
      'τον συνάδελφο άλλου τμήματος, και γίνεται κοινόχρηστο του προορισμού',
      () async {
        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);
        await container.read(lookupServiceProvider.future);
        final db = await DatabaseHelper.instance.database;
        final deptId =
            (await db.query(
                  'departments',
                  where: 'name = ? AND COALESCE(is_deleted, 0) = 0',
                  whereArgs: [kTestDepartmentName],
                  limit: 1,
                )).first['id']
                as int;
        final targetId = await db.insert('departments', {
          'name': 'Γραμματεία ΤΕΠ',
          'name_key': 'γραμματεια τεπ',
          'is_deleted': 0,
        });
        final otherId = await db.insert('departments', {
          'name': 'Ακτινολογικό',
          'name_key': 'ακτινολογικο',
          'is_deleted': 0,
        });
        final mine = await db.insert('users', {
          'first_name': 'Μαρία',
          'last_name': 'Ψαρρά',
          'department_id': deptId,
          'is_deleted': 0,
        });
        final colleague = await db.insert('users', {
          'first_name': 'Βαρβάρα',
          'last_name': 'Νικολάου',
          'department_id': otherId,
          'is_deleted': 0,
        });
        final users = UserRepository(db);
        await users.replaceUserPhones(mine, ['2534']);
        await users.replaceUserPhones(colleague, ['2534']);
        await LookupService.instance.loadFromDatabase(forceRefresh: true);

        await container
            .read(departmentDirectoryProvider.notifier)
            .updateDepartmentSharedAssets(
              deptId,
              sharedPhones: const [],
              sharedEquipmentCodes: const [],
              phoneTransfers: {
                '2534': SharedAssetTransferTarget.existing(targetId),
              },
              phoneHoldersToUnlink: {
                '2534': {mine},
              },
            );

        final phones = PhoneRepository(db);
        expect(await phones.holderUserIds('2534'), [colleague]);
        expect(await phones.sharedDepartmentIds('2534'), {targetId});
      },
    );
  });
}
