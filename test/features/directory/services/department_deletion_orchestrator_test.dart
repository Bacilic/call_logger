import 'dart:io';

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/services/lookup_service.dart';
import 'package:call_logger/core/utils/search_text_normalizer.dart';
import 'package:call_logger/features/directory/screens/widgets/department_employee_reassign_dialog.dart';
import 'package:call_logger/features/directory/screens/widgets/shared_asset_disconnect_dialog.dart';
import 'package:call_logger/features/directory/services/department_deletion_orchestrator.dart';
import 'package:call_logger/features/directory/models/catalog_validation_rules.dart';
import 'package:call_logger/features/directory/services/department_deletion_undo_record.dart';
import 'package:call_logger/features/directory/services/department_left_behind_assets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../test_setup.dart';

void main() {
  group('department_deletion_orchestrator', () {
    late Database db;

    setUpAll(() async {
      initSqfliteFfiForTests();
      final tempDir = await Directory.systemTemp.createTemp(
        'department_deletion_orchestrator_test_',
      );
      await DatabaseHelper.bindTestDatabaseFile(
        '${tempDir.path}/department_deletion_orchestrator.db',
      );
      db = await DatabaseHelper.instance.database;
    });

    setUp(() async {
      await seedIsolatedTestDatabase();
      await db.delete('audit_log');
      await db.delete('user_equipment');
      await db.delete('user_phones');
      await db.delete('department_phones');
      await db.delete('phones');
      await db.delete('equipment');
      await db.delete('users');
      await db.delete('departments');
      LookupService.instance.resetForReload();
      await LookupService.instance.loadFromDatabase();
    });

    tearDownAll(() async {
      await releaseCallLoggerTestDatabase();
    });

    Future<int> insertDepartment(String name) async {
      return db.insert('departments', {
        'name': name,
        'name_key': SearchTextNormalizer.normalizeForSearch(name),
        'is_deleted': 0,
      });
    }

    Future<int> insertUser({
      required String firstName,
      required String lastName,
      required int departmentId,
    }) async {
      return db.insert('users', {
        'first_name': firstName,
        'last_name': lastName,
        'department_id': departmentId,
        'is_deleted': 0,
      });
    }

    Future<int> insertSharedPhone(String number, int departmentId) async {
      final phoneId = await db.insert('phones', {
        'number': number,
        'department_id': departmentId,
        'is_deleted': 0,
      });
      await db.insert('department_phones', {
        'department_id': departmentId,
        'phone_id': phoneId,
      });
      return phoneId;
    }

    Future<int> insertSharedEquipment(String code, int departmentId) async {
      return db.insert('equipment', {
        'code_equipment': code,
        'department_id': departmentId,
        'is_deleted': 0,
      });
    }

    DepartmentDeletionPlan planFor({
      required int sourceId,
      required int targetId,
      required int userId,
      required String phone,
      required String equipmentCode,
    }) {
      return DepartmentDeletionPlan(
        departmentId: sourceId,
        employeeBatch: DepartmentEmployeeReassignBatch(
          transfers: {userId: SharedAssetTransferTarget.existing(targetId)},
        ),
        sharedBatch: SharedAssetDisconnectBatchResult(
          phoneTransfers: {phone: SharedAssetTransferTarget.existing(targetId)},
          equipmentTransfers: {
            equipmentCode: SharedAssetTransferTarget.existing(targetId),
          },
        ),
      );
    }

    test(
      'επιτυχία: δύο plans → μεταφορές και soft-delete εφαρμόζονται',
      () async {
        final targetId = await insertDepartment('Στόχος Orchestrator');
        final source1 = await insertDepartment('Πηγή A');
        final source2 = await insertDepartment('Πηγή B');
        final user1 = await insertUser(
          firstName: 'Άλφα',
          lastName: 'Ένα',
          departmentId: source1,
        );
        final user2 = await insertUser(
          firstName: 'Βήτα',
          lastName: 'Δύο',
          departmentId: source2,
        );
        await insertSharedPhone('2310666001', source1);
        await insertSharedPhone('2310666002', source2);
        await insertSharedEquipment('PC-ORCH-1', source1);
        await insertSharedEquipment('PC-ORCH-2', source2);

        await applyDepartmentDeletionPlansAtomic(db, [
          planFor(
            sourceId: source1,
            targetId: targetId,
            userId: user1,
            phone: '2310666001',
            equipmentCode: 'PC-ORCH-1',
          ),
          planFor(
            sourceId: source2,
            targetId: targetId,
            userId: user2,
            phone: '2310666002',
            equipmentCode: 'PC-ORCH-2',
          ),
        ]);

        expect(
          (await db.query(
            'users',
            where: 'id = ?',
            whereArgs: [user1],
          )).single['department_id'],
          targetId,
        );
        expect(
          (await db.query(
            'users',
            where: 'id = ?',
            whereArgs: [user2],
          )).single['department_id'],
          targetId,
        );
        expect(
          (await db.query(
            'phones',
            where: 'number = ?',
            whereArgs: ['2310666001'],
          )).single['department_id'],
          targetId,
        );
        expect(
          (await db.query(
            'phones',
            where: 'number = ?',
            whereArgs: ['2310666002'],
          )).single['department_id'],
          targetId,
        );
        expect(
          (await db.query(
            'equipment',
            where: 'code_equipment = ?',
            whereArgs: ['PC-ORCH-1'],
          )).single['department_id'],
          targetId,
        );
        expect(
          (await db.query(
            'equipment',
            where: 'code_equipment = ?',
            whereArgs: ['PC-ORCH-2'],
          )).single['department_id'],
          targetId,
        );
        expect(
          (await db.query(
            'departments',
            where: 'id = ?',
            whereArgs: [source1],
          )).single['is_deleted'],
          1,
        );
        expect(
          (await db.query(
            'departments',
            where: 'id = ?',
            whereArgs: [source2],
          )).single['is_deleted'],
          1,
        );
      },
    );

    test(
      'rollback: σφάλμα στο δεύτερο plan → καμία αλλαγή στα δύο τμήματα',
      () async {
        final targetId = await insertDepartment('Στόχος Rollback Orch');
        final source1 = await insertDepartment('Πηγή Rollback A');
        final source2 = await insertDepartment('Πηγή Rollback B');
        final user1 = await insertUser(
          firstName: 'Γάμμα',
          lastName: 'Ένα',
          departmentId: source1,
        );
        final user2 = await insertUser(
          firstName: 'Δέλτα',
          lastName: 'Δύο',
          departmentId: source2,
        );
        final phone1 = await insertSharedPhone('2310666011', source1);
        final phone2 = await insertSharedPhone('2310666012', source2);
        final eq1 = await insertSharedEquipment('PC-ORCH-R1', source1);
        final eq2 = await insertSharedEquipment('PC-ORCH-R2', source2);

        // Αποτυχία κατά το soft-delete του δεύτερου τμήματος → όλο το txn.
        await db.execute('''
          CREATE TRIGGER IF NOT EXISTS fail_second_dept_soft_delete
          BEFORE UPDATE OF is_deleted ON departments
          WHEN NEW.is_deleted = 1 AND OLD.id = $source2
          BEGIN
            SELECT RAISE(ABORT, 'intentional orchestrator rollback');
          END;
        ''');

        await expectLater(
          () => applyDepartmentDeletionPlansAtomic(db, [
            planFor(
              sourceId: source1,
              targetId: targetId,
              userId: user1,
              phone: '2310666011',
              equipmentCode: 'PC-ORCH-R1',
            ),
            planFor(
              sourceId: source2,
              targetId: targetId,
              userId: user2,
              phone: '2310666012',
              equipmentCode: 'PC-ORCH-R2',
            ),
          ]),
          throwsA(isA<DatabaseException>()),
        );

        await db.execute('DROP TRIGGER IF EXISTS fail_second_dept_soft_delete');

        expect(
          (await db.query(
            'users',
            where: 'id = ?',
            whereArgs: [user1],
          )).single['department_id'],
          source1,
        );
        expect(
          (await db.query(
            'users',
            where: 'id = ?',
            whereArgs: [user2],
          )).single['department_id'],
          source2,
        );
        expect(
          (await db.query(
            'departments',
            where: 'id = ?',
            whereArgs: [source1],
          )).single['is_deleted'],
          0,
        );
        expect(
          (await db.query(
            'departments',
            where: 'id = ?',
            whereArgs: [source2],
          )).single['is_deleted'],
          0,
        );
        expect(
          (await db.query(
            'phones',
            where: 'id = ?',
            whereArgs: [phone1],
          )).single['department_id'],
          source1,
        );
        expect(
          (await db.query(
            'phones',
            where: 'id = ?',
            whereArgs: [phone2],
          )).single['department_id'],
          source2,
        );
        expect(
          (await db.query(
            'equipment',
            where: 'id = ?',
            whereArgs: [eq1],
          )).single['department_id'],
          source1,
        );
        expect(
          (await db.query(
            'equipment',
            where: 'id = ?',
            whereArgs: [eq2],
          )).single['department_id'],
          source2,
        );
      },
    );

    // Σενάριο του roadmap: διαγράφεται το «Λογιστήριο» και ο υπάλληλός του Χ
    // μεταφέρεται σε ΕΤΑΙΡΕΙΑ. Ο υπολογιστής PC123 και το εσωτερικό 2345
    // ανήκουν στο νοσοκομείο: δεν ακολουθούν τον άνθρωπο εκεί. Το τμήμα τους
    // διαγράφεται, οπότε ρωτιέται πού πάνε — εδώ: ο PC123 στην «Παθολογική»
    // (τον ρωτά η ερώτηση για τον εξοπλισμό του τμήματος, όπου ανήκει), το
    // 2345 διαγράφεται.
    Future<
      ({
        int source,
        int pathology,
        int userX,
        int phoneId,
        int pcId,
        List<DepartmentDeletionPlan> plans,
      })
    >
    seedCompanyTransfer() async {
      final source = await insertDepartment('Λογιστήριο');
      final pathology = await insertDepartment('Παθολογική');
      final company = await db.insert('departments', {
        'name': 'Εταιρεία Συντήρησης',
        'name_key': SearchTextNormalizer.normalizeForSearch(
          'Εταιρεία Συντήρησης',
        ),
        'kind': 'company',
        'is_deleted': 0,
      });
      final userX = await insertUser(
        firstName: 'Χρήστος',
        lastName: 'Μεταφέρεται',
        departmentId: source,
      );
      final phoneId = await db.insert('phones', {
        'number': '2345',
        'is_deleted': 0,
      });
      await db.insert('user_phones', {'user_id': userX, 'phone_id': phoneId});
      final mobileId = await db.insert('phones', {
        'number': '6912345678',
        'is_deleted': 0,
      });
      await db.insert('user_phones', {'user_id': userX, 'phone_id': mobileId});
      final pcId = await db.insert('equipment', {
        'code_equipment': 'PC123',
        'department_id': source,
        'is_deleted': 0,
      });
      await db.insert('user_equipment', {
        'user_id': userX,
        'equipment_id': pcId,
      });
      LookupService.instance.resetForReload();
      await LookupService.instance.loadFromDatabase();

      final transfers = {userX: SharedAssetTransferTarget.existing(company)};
      // Το ίδιο σχέδιο που φτιάχνει η οθόνη πριν ρωτήσει.
      final candidates = findLeftBehindAssets(
        transfers: transfers,
        deletedUserIds: const {},
        deletingDepartmentIds: {source},
        lookup: LookupService.instance,
        rules: const CatalogValidationRules(),
      );
      expect(candidates, hasLength(1));
      expect(candidates.single.askPhones, [
        '2345',
      ], reason: 'το κινητό ακολουθεί· ρωτιέται μόνο το εσωτερικό');
      expect(
        candidates.single.askEquipmentCodes,
        isEmpty,
        reason: 'ανήκει στο τμήμα: το ρωτά η ερώτηση του τμήματος',
      );
      expect(candidates.single.unlinkOnlyEquipmentCodes, ['PC123']);

      return (
        source: source,
        pathology: pathology,
        userX: userX,
        phoneId: phoneId,
        pcId: pcId,
        plans: [
          DepartmentDeletionPlan(
            departmentId: source,
            employeeBatch: DepartmentEmployeeReassignBatch(
              transfers: transfers,
            ),
            sharedBatch: SharedAssetDisconnectBatchResult(
              equipmentTransfers: {
                'PC123': SharedAssetTransferTarget.existing(pathology),
              },
            ),
            leftBehind: [
              DepartmentEmployeeLeftBehind(
                userId: userX,
                phoneBatch: const SharedAssetDisconnectBatchResult(
                  phonesToDelete: ['2345'],
                ),
                unlinkOnlyEquipmentCodes:
                    candidates.single.unlinkOnlyEquipmentCodes,
              ),
            ],
          ),
        ],
      );
    }

    Future<int?> scalar(String sql, List<Object?> args) async {
      final rows = await db.rawQuery(sql, args);
      if (rows.isEmpty) return null;
      return (rows.first.values.first as num?)?.toInt();
    }

    test('μεταφορά υπαλλήλου σε εταιρεία: εξοπλισμός και εσωτερικό δεν ακολουθούν', () async {
      final s = await seedCompanyTransfer();

      await applyDepartmentDeletionPlansAtomic(db, s.plans);

      expect(
        await scalar('SELECT COUNT(*) FROM user_equipment WHERE user_id = ?', [
          s.userX,
        ]),
        0,
        reason: 'ο PC123 του νοσοκομείου δεν ακολουθεί τον Χ στην εταιρεία',
      );
      expect(
        await scalar(
          'SELECT COUNT(*) FROM user_phones WHERE user_id = ? AND phone_id = ?',
          [s.userX, s.phoneId],
        ),
        0,
        reason: 'το εσωτερικό 2345 δεν ακολουθεί τον Χ στην εταιρεία',
      );
      expect(
        await scalar('SELECT COUNT(*) FROM user_phones WHERE user_id = ?', [
          s.userX,
        ]),
        1,
        reason: 'το κινητό του Χ τον ακολουθεί',
      );
      expect(
        await scalar('SELECT department_id FROM equipment WHERE id = ?', [
          s.pcId,
        ]),
        s.pathology,
      );
      expect(
        await scalar('SELECT is_deleted FROM phones WHERE id = ?', [s.phoneId]),
        1,
      );
    });

    // Κανόνας Διευθυντή 30/10/2026: η αναίρεση φέρνει τη βάση ΑΚΡΙΒΩΣ όπως
    // ήταν — σύγκριση ολόκληρης της βάσης, εκτός από το Ιστορικό.
    test('μεταφορά υπαλλήλου σε εταιρεία: η αναίρεση φέρνει ολόκληρη τη βάση όπως ήταν', () async {
      final s = await seedCompanyTransfer();

      Future<Map<String, List<Map<String, Object?>>>> snapshot() async {
        final tables = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%' AND name != 'audit_log' "
          'ORDER BY name',
        );
        return {
          for (final t in tables)
            t['name'] as String: await db.rawQuery(
              'SELECT * FROM "${t['name']}" ORDER BY rowid',
            ),
        };
      }

      final before = await snapshot();
      final outcome = await applyDepartmentDeletionPlansAtomic(db, s.plans);
      final undo = await buildDepartmentDeletionUndoRecord(
        db,
        plans: s.plans,
        outcome: outcome,
        createdDepartmentIds: const [],
      );
      await applyDepartmentDeletionUndo(db, undo);

      final after = await snapshot();
      for (final table in before.keys) {
        expect(
          after[table],
          // Οι σύνδεσμοι που σβήστηκαν ξαναγράφονται: η σειρά των γραμμών
          // δεν σημαίνει τίποτα.
          unorderedEquals(before[table]!),
          reason: 'ο πίνακας «$table» δεν επανήλθε όπως ήταν',
        );
      }
    });

    // Εξωτερική μονάδα: κρατά δικά μας μηχανήματα, ποτέ δικό μας εσωτερικό.
    // Μηχάνημα κοινό με συνάδελφο που μένει στο νοσοκομείο: δεν ρωτιέται,
    // απλώς φεύγει από τον μεταφερόμενο.
    test('εξωτερική μονάδα και κοινά πράγματα: ρωτιέται μόνο ό,τι μένει χωρίς κανέναν', () async {
      final source = await insertDepartment('Ακτινολογικό');
      final stays = await insertDepartment('Χειρουργείο');
      final external = await db.insert('departments', {
        'name': 'Κέντρο Υγείας',
        'name_key': SearchTextNormalizer.normalizeForSearch('Κέντρο Υγείας'),
        'kind': 'external_unit',
        'is_deleted': 0,
      });
      final company = await db.insert('departments', {
        'name': 'Εταιρεία Β',
        'name_key': SearchTextNormalizer.normalizeForSearch('Εταιρεία Β'),
        'kind': 'company',
        'is_deleted': 0,
      });
      final toExternal = await insertUser(
        firstName: 'Ελένη',
        lastName: 'Εξωτερική',
        departmentId: source,
      );
      final toCompany = await insertUser(
        firstName: 'Κώστας',
        lastName: 'Εταιρεία',
        departmentId: source,
      );
      final colleague = await insertUser(
        firstName: 'Μαρία',
        lastName: 'Μένει',
        departmentId: stays,
      );
      final internalId = await db.insert('phones', {
        'number': '2501',
        'is_deleted': 0,
      });
      await db.insert('user_phones', {
        'user_id': toExternal,
        'phone_id': internalId,
      });
      final pcExternal = await db.insert('equipment', {
        'code_equipment': 'PC-EXT',
        'department_id': source,
        'is_deleted': 0,
      });
      await db.insert('user_equipment', {
        'user_id': toExternal,
        'equipment_id': pcExternal,
      });
      final sharedPc = await db.insert('equipment', {
        'code_equipment': 'PC-KOINO',
        'department_id': stays,
        'is_deleted': 0,
      });
      for (final userId in [toCompany, colleague]) {
        await db.insert('user_equipment', {
          'user_id': userId,
          'equipment_id': sharedPc,
        });
      }
      LookupService.instance.resetForReload();
      await LookupService.instance.loadFromDatabase();

      final candidates = findLeftBehindAssets(
        transfers: {
          toExternal: SharedAssetTransferTarget.existing(external),
          toCompany: SharedAssetTransferTarget.existing(company),
        },
        deletedUserIds: const {},
        deletingDepartmentIds: {source},
        lookup: LookupService.instance,
        rules: const CatalogValidationRules(),
      );
      final byUser = {for (final c in candidates) c.userId: c};

      expect(byUser[toExternal]!.askPhones, ['2501']);
      expect(
        byUser[toExternal]!.askEquipmentCodes,
        isEmpty,
        reason: 'η εξωτερική μονάδα κρατά δικά μας μηχανήματα',
      );
      expect(byUser[toCompany]!.asksAnything, isFalse);
      expect(byUser[toCompany]!.unlinkOnlyEquipmentCodes, ['PC-KOINO']);
    });

    test('η αναίρεση σβήνει μόνο τα νέα τμήματα που δημιούργησε η ίδια η '
        'διαγραφή, όχι όσα υπήρχαν ήδη με το ίδιο όνομα', () async {
      final sourceId = await insertDepartment('Πηγή Δ');
      final existingId = await insertDepartment('Υπάρχον Δ');
      final userId = await insertUser(
        firstName: 'Άννα',
        lastName: 'Δοκιμή',
        departmentId: sourceId,
      );
      await insertSharedPhone('2999', sourceId);
      LookupService.instance.resetForReload();
      await LookupService.instance.loadFromDatabase();

      final undo = await executeDepartmentDeletion(db, [
        DepartmentDeletionPlan(
          departmentId: sourceId,
          employeeBatch: DepartmentEmployeeReassignBatch(
            transfers: {userId: SharedAssetTransferTarget.createNew('Νέο Δ')},
          ),
          sharedBatch: const SharedAssetDisconnectBatchResult(
            phoneTransfers: {
              '2999': SharedAssetTransferTarget.createNew('Υπάρχον Δ'),
            },
          ),
        ),
      ]);

      final created = await db.query(
        'departments',
        columns: ['id'],
        where: 'name = ?',
        whereArgs: ['Νέο Δ'],
      );
      expect(undo.deletedDepartmentIds, [sourceId]);
      expect(undo.createdDepartmentIds, [created.single['id']]);
      expect(undo.createdDepartmentIds, isNot(contains(existingId)));
    });
  });

  group('υπολογισμοί πάνω στο σχέδιο διαγραφής', () {
    // Δύο τμήματα, με νέους και υπάρχοντες προορισμούς σε κάθε είδος απόφασης.
    final plans = [
      const DepartmentDeletionPlan(
        departmentId: 1,
        employeeBatch: DepartmentEmployeeReassignBatch(
          transfers: {
            10: SharedAssetTransferTarget.createNew('  Νέο Α '),
            11: SharedAssetTransferTarget.existing(5),
          },
        ),
        sharedBatch: SharedAssetDisconnectBatchResult(
          phoneTransfers: {'2100': SharedAssetTransferTarget.existing(5)},
          equipmentTransfers: {'PC-1': SharedAssetTransferTarget.existing(7)},
        ),
        leftBehind: [
          DepartmentEmployeeLeftBehind(
            userId: 10,
            phoneBatch: SharedAssetDisconnectBatchResult(
              phoneTransfers: {
                '2200': SharedAssetTransferTarget.createNew('Νέο Β'),
              },
            ),
          ),
        ],
        deletedEmployees: [
          DepartmentEmployeeDeletion(
            userId: 12,
            equipmentBatch: SharedAssetDisconnectBatchResult(
              equipmentTransfers: {
                'PC-2': SharedAssetTransferTarget.createNew('Νέο Γ'),
              },
            ),
          ),
        ],
      ),
      const DepartmentDeletionPlan(
        departmentId: 2,
        employeeBatch: DepartmentEmployeeReassignBatch(
          transfers: {
            20: SharedAssetTransferTarget.createNew('Νέο Α'),
            21: SharedAssetTransferTarget.existing(9),
            22: SharedAssetTransferTarget.createNew('   '),
          },
        ),
        sharedBatch: SharedAssetDisconnectBatchResult(),
      ),
    ];

    test('τα ζητούμενα νέα τμήματα μαζεύονται από κάθε απόφαση, μία φορά το '
        'καθένα, χωρίς κενά', () {
      expect(requestedNewDepartmentNames(plans), {'Νέο Α', 'Νέο Β', 'Νέο Γ'});
    });

    test('το μήνυμα παίρνει μοναδικούς προορισμούς με τη σειρά τους, από '
        'κάθε απόφαση, και ονομάζει «τμήμα» όποιο δεν έχει όνομα', () {
      final summary = summarizeDepartmentDeletionTransfers(
        plans,
        departmentName: (id) => {5: ' Γραμματεία ', 7: '  '}[id],
      );
      expect(summary.targets, [
        (name: 'Νέο Α', isNew: true),
        (name: 'Γραμματεία', isNew: false),
        (name: 'τμήμα', isNew: false),
        (name: 'Νέο Β', isNew: true),
        (name: 'Νέο Γ', isNew: true),
        (name: 'τμήμα', isNew: false),
      ]);
      expect(summary.transferredPhones, isTrue);
      expect(summary.transferredEquipment, isTrue);
    });

    test('κάθε νέο τμήμα που κρατά η αναίρεση το ονομάζει και το μήνυμα', () {
      final summary = summarizeDepartmentDeletionTransfers(
        plans,
        departmentName: (_) => null,
      );
      expect({
        for (final t in summary.targets)
          if (t.isNew) t.name,
      }, requestedNewDepartmentNames(plans));
    });

    test('ό,τι μένει πίσω μετρά στις κατηγορίες του μηνύματος, ακόμη κι '
        'όταν το τμήμα δεν έχει κοινά', () {
      final summary = summarizeDepartmentDeletionTransfers(const [
        DepartmentDeletionPlan(
          departmentId: 3,
          employeeBatch: DepartmentEmployeeReassignBatch(transfers: {}),
          sharedBatch: SharedAssetDisconnectBatchResult(),
          leftBehind: [
            DepartmentEmployeeLeftBehind(
              userId: 30,
              phoneBatch: SharedAssetDisconnectBatchResult(
                phoneTransfers: {
                  '2534': SharedAssetTransferTarget.createNew('Ψ'),
                },
              ),
            ),
          ],
        ),
      ], departmentName: (_) => null);
      expect(summary.targets, [(name: 'Ψ', isNew: true)]);
      expect(summary.transferredPhones, isTrue);
      expect(summary.transferredEquipment, isFalse);
    });

    test('χωρίς κοινά τηλέφωνα και εξοπλισμό, το μήνυμα δεν τα αναφέρει', () {
      final summary = summarizeDepartmentDeletionTransfers([
        plans[1],
      ], departmentName: (_) => null);
      expect(summary.targets, [
        (name: 'Νέο Α', isNew: true),
        (name: 'τμήμα', isNew: false),
      ]);
      expect(summary.transferredPhones, isFalse);
      expect(summary.transferredEquipment, isFalse);
    });
  });
}
