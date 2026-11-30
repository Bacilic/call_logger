import 'dart:io';

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/utils/search_text_normalizer.dart';
import 'package:call_logger/features/directory/screens/widgets/department_employee_reassign_dialog.dart';
import 'package:call_logger/features/directory/screens/widgets/shared_asset_disconnect_dialog.dart';
import 'package:call_logger/features/directory/services/department_deletion_orchestrator.dart';
import 'package:call_logger/features/directory/services/department_deletion_undo_record.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

/// Ενιαία & ατομική διαγραφή τμήματος με ΔΙΑΓΡΑΦΗ υπαλλήλου (όχι μόνο μεταφορά),
/// με πλήρη αναίρεση.
void main() {
  late Database db;

  setUpAll(() async {
    initSqfliteFfiForTests();
    final dir = await Directory.systemTemp.createTemp('dept_userdel_test_');
    await DatabaseHelper.bindTestDatabaseFile('${dir.path}/dept_userdel.db');
    db = await DatabaseHelper.instance.database;
  });

  setUp(() async {
    await seedIsolatedTestDatabase();
    for (final t in const [
      'audit_log',
      'user_equipment',
      'user_phones',
      'department_phones',
      'phones',
      'equipment',
      'users',
      'departments',
    ]) {
      await db.delete(t);
    }
  });

  tearDownAll(() async {
    await releaseCallLoggerTestDatabase();
  });

  Future<int> insertDept(String name) => db.insert('departments', {
    'name': name,
    'name_key': SearchTextNormalizer.normalizeForSearch(name),
    'is_deleted': 0,
  });

  Future<int?> intVal(String sql, List<Object?> args) async {
    final rows = await db.rawQuery(sql, args);
    if (rows.isEmpty) return null;
    return (rows.first.values.first as num?)?.toInt();
  }

  test(
    'διαγραφή τμήματος με διαγραφή υπαλλήλου: ατομικό + πλήρες undo',
    () async {
      final deptDel = await insertDept('ΤμήμαΠρος');
      final dept2 = await insertDept('Στόχος');

      final userA = await db.insert('users', {
        'first_name': 'Άννα',
        'last_name': 'Δοκιμή',
        'department_id': deptDel,
        'is_deleted': 0,
      });
      final userB = await db.insert('users', {
        'first_name': 'Βασίλης',
        'last_name': 'Δοκιμή',
        'department_id': deptDel,
        'is_deleted': 0,
      });

      final phoneP = await db.insert('phones', {
        'number': 'P111',
        'is_deleted': 0,
      });
      await db.insert('user_phones', {'user_id': userA, 'phone_id': phoneP});

      final equipE = await db.insert('equipment', {
        'code_equipment': 'E111',
        'department_id': null,
        'is_deleted': 0,
      });
      await db.insert('user_equipment', {
        'user_id': userA,
        'equipment_id': equipE,
      });

      final plan = DepartmentDeletionPlan(
        departmentId: deptDel,
        employeeBatch: DepartmentEmployeeReassignBatch(
          transfers: {userB: SharedAssetTransferTarget.existing(dept2)},
        ),
        sharedBatch: const SharedAssetDisconnectBatchResult(),
        deletedEmployees: [
          DepartmentEmployeeDeletion(
            userId: userA,
            phoneBatch: const SharedAssetDisconnectBatchResult(
              phonesToDelete: ['P111'],
            ),
            equipmentBatch: SharedAssetDisconnectBatchResult(
              equipmentTransfers: {
                'E111': SharedAssetTransferTarget.existing(dept2),
              },
            ),
          ),
        ],
      );

      // ── Εκτέλεση (ατομικά) ──
      final employeesUndo = await applyDepartmentDeletionPlansAtomic(db, [
        plan,
      ]);

      expect(
        await intVal('SELECT is_deleted FROM departments WHERE id=?', [
          deptDel,
        ]),
        1,
      );
      expect(
        await intVal('SELECT department_id FROM users WHERE id=?', [userB]),
        dept2,
      );
      expect(
        await intVal('SELECT is_deleted FROM users WHERE id=?', [userA]),
        1,
      );
      expect(
        await intVal('SELECT is_deleted FROM phones WHERE id=?', [phoneP]),
        1,
      );
      expect(
        await intVal('SELECT department_id FROM equipment WHERE id=?', [
          equipE,
        ]),
        dept2,
      );
      expect(
        await intVal('SELECT COUNT(*) FROM user_phones WHERE user_id=?', [
          userA,
        ]),
        0,
      );
      expect(
        await intVal('SELECT COUNT(*) FROM user_equipment WHERE user_id=?', [
          userA,
        ]),
        0,
      );
      expect(employeesUndo.employeesUndo.deletedUserIds, contains(userA));

      // ── Πλήρης αναίρεση ──
      final deptUndo = DepartmentDeletionUndoRecord(
        deletedDepartmentIds: [deptDel],
        reassignedEmployees: [
          DepartmentDeletionReassignedEmployee(
            userId: userB,
            originalDeletedDeptId: deptDel,
          ),
        ],
        phoneTransfers: const [],
        softDeletedPhones: const [],
        equipmentTransfers: const [],
        softDeletedEquipment: const [],
        deletedEmployeesUndo: employeesUndo.employeesUndo,
      );
      await applyDepartmentDeletionUndo(db, deptUndo);

      expect(
        await intVal('SELECT is_deleted FROM departments WHERE id=?', [
          deptDel,
        ]),
        0,
      );
      expect(
        await intVal('SELECT department_id FROM users WHERE id=?', [userB]),
        deptDel,
      );
      expect(
        await intVal('SELECT is_deleted FROM users WHERE id=?', [userA]),
        0,
      );
      expect(
        await intVal('SELECT is_deleted FROM phones WHERE id=?', [phoneP]),
        0,
      );
      expect(
        await intVal(
          'SELECT COUNT(*) FROM user_phones WHERE user_id=? AND phone_id=?',
          [userA, phoneP],
        ),
        1,
      );
      expect(
        await intVal('SELECT department_id FROM equipment WHERE id=?', [
          equipE,
        ]),
        isNull,
      );
      expect(
        await intVal(
          'SELECT COUNT(*) FROM user_equipment WHERE user_id=? AND equipment_id=?',
          [userA, equipE],
        ),
        1,
      );
    },
  );

  test(
    'διαγραφή τμήματος με createNew: η αναίρεση soft-διαγράφει το νέο τμήμα',
    () async {
      const newDeptName = 'ΝέοΣτόχοςUndo';
      final deptDel = await insertDept('ΤμήμαΠρος');

      final userA = await db.insert('users', {
        'first_name': 'Άννα',
        'last_name': 'Δοκιμή',
        'department_id': deptDel,
        'is_deleted': 0,
      });
      final userB = await db.insert('users', {
        'first_name': 'Βασίλης',
        'last_name': 'Δοκιμή',
        'department_id': deptDel,
        'is_deleted': 0,
      });

      final phoneP = await db.insert('phones', {
        'number': 'P222',
        'is_deleted': 0,
      });
      await db.insert('user_phones', {'user_id': userA, 'phone_id': phoneP});

      final equipE = await db.insert('equipment', {
        'code_equipment': 'E222',
        'department_id': null,
        'is_deleted': 0,
      });
      await db.insert('user_equipment', {
        'user_id': userA,
        'equipment_id': equipE,
      });

      final target = SharedAssetTransferTarget.createNew(newDeptName);
      final plan = DepartmentDeletionPlan(
        departmentId: deptDel,
        employeeBatch: DepartmentEmployeeReassignBatch(
          transfers: {userB: target},
        ),
        sharedBatch: const SharedAssetDisconnectBatchResult(),
        deletedEmployees: [
          DepartmentEmployeeDeletion(
            userId: userA,
            phoneBatch: const SharedAssetDisconnectBatchResult(
              phonesToDelete: ['P222'],
            ),
            equipmentBatch: SharedAssetDisconnectBatchResult(
              equipmentTransfers: {'E222': target},
            ),
          ),
        ],
      );

      final employeesUndo = await applyDepartmentDeletionPlansAtomic(db, [
        plan,
      ]);

      final createdRows = await db.query(
        'departments',
        columns: ['id'],
        where: 'name_key = ? AND COALESCE(is_deleted, 0) = 0',
        whereArgs: [SearchTextNormalizer.normalizeForSearch(newDeptName)],
        limit: 1,
      );
      expect(createdRows, hasLength(1));
      final createdDeptId = createdRows.first['id'] as int;

      expect(
        await intVal('SELECT department_id FROM users WHERE id=?', [userB]),
        createdDeptId,
      );
      expect(
        await intVal('SELECT department_id FROM equipment WHERE id=?', [
          equipE,
        ]),
        createdDeptId,
      );

      final deptUndo = DepartmentDeletionUndoRecord(
        deletedDepartmentIds: [deptDel],
        reassignedEmployees: [
          DepartmentDeletionReassignedEmployee(
            userId: userB,
            originalDeletedDeptId: deptDel,
          ),
        ],
        phoneTransfers: const [],
        softDeletedPhones: const [],
        equipmentTransfers: const [],
        softDeletedEquipment: const [],
        deletedEmployeesUndo: employeesUndo.employeesUndo,
        createdDepartmentIds: [createdDeptId],
      );
      await applyDepartmentDeletionUndo(db, deptUndo);

      expect(
        await intVal('SELECT is_deleted FROM departments WHERE id=?', [
          deptDel,
        ]),
        0,
      );
      expect(
        await intVal('SELECT is_deleted FROM departments WHERE id=?', [
          createdDeptId,
        ]),
        1,
      );
      expect(
        await intVal('SELECT department_id FROM users WHERE id=?', [userB]),
        deptDel,
      );
      expect(
        await intVal('SELECT is_deleted FROM users WHERE id=?', [userA]),
        0,
      );
      expect(
        await intVal('SELECT department_id FROM equipment WHERE id=?', [
          equipE,
        ]),
        isNull,
      );
    },
  );

  // Η αναίρεση οφείλει να φέρει τη βάση ΑΚΡΙΒΩΣ όπως ήταν (κανόνας Διευθυντή
  // 30/10/2026). Σύγκριση ολόκληρης της βάσης — εκτός από το Ιστορικό, που
  // κρατά ίχνος και της διαγραφής και της αναίρεσης — και με το σημείωμα
  // αναίρεσης φτιαγμένο από τον ίδιο κώδικα με την οθόνη.
  test('διαγραφή τμήματος με διαγραφή υπαλλήλου: η αναίρεση φέρνει ολόκληρη τη βάση όπως ήταν', () async {
    final deptDel = await insertDept('Χειρουργείο');
    final dept2 = await insertDept('Παθολογική');
    final userA = await db.insert('users', {
      'first_name': 'Άννα',
      'last_name': 'Διαγράφεται',
      'department_id': deptDel,
      'location': 'Γραφείο 2',
      'is_deleted': 0,
    });
    final userB = await db.insert('users', {
      'first_name': 'Βασίλης',
      'last_name': 'Μεταφέρεται',
      'department_id': deptDel,
      'is_deleted': 0,
    });
    final phoneA = await db.insert('phones', {
      'number': '2222',
      'is_deleted': 0,
    });
    await db.insert('user_phones', {'user_id': userA, 'phone_id': phoneA});
    final phoneB = await db.insert('phones', {
      'number': '2223',
      'is_deleted': 0,
    });
    await db.insert('user_phones', {'user_id': userB, 'phone_id': phoneB});
    final equipA = await db.insert('equipment', {
      'code_equipment': 'E222',
      'department_id': deptDel,
      'is_deleted': 0,
    });
    await db.insert('user_equipment', {
      'user_id': userA,
      'equipment_id': equipA,
    });
    await db.insert('equipment', {
      'code_equipment': 'E333',
      'department_id': deptDel,
      'is_deleted': 0,
    });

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

    final plans = [
      DepartmentDeletionPlan(
        departmentId: deptDel,
        employeeBatch: DepartmentEmployeeReassignBatch(
          transfers: {userB: SharedAssetTransferTarget.existing(dept2)},
        ),
        sharedBatch: const SharedAssetDisconnectBatchResult(
          equipmentToDelete: ['E333'],
        ),
        deletedEmployees: [
          DepartmentEmployeeDeletion(
            userId: userA,
            phoneBatch: const SharedAssetDisconnectBatchResult(
              phonesToDelete: ['2222'],
            ),
            equipmentBatch: const SharedAssetDisconnectBatchResult(
              equipmentToDelete: ['E222'],
            ),
          ),
        ],
      ),
    ];
    final employeesUndo = await applyDepartmentDeletionPlansAtomic(db, plans);
    expect(
      await snapshot(),
      isNot(equals(before)),
      reason: 'η διαγραφή άλλαξε τη βάση',
    );

    final undo = await buildDepartmentDeletionUndoRecord(
      db,
      plans: plans,
      outcome: employeesUndo,
      createdDepartmentIds: const [],
    );
    await applyDepartmentDeletionUndo(db, undo);

    final after = await snapshot();
    for (final table in before.keys) {
      expect(
        after[table],
        // Η σειρά των γραμμών δεν σημαίνει τίποτα: οι σύνδεσμοι που
        // σβήστηκαν ξαναγράφονται, άρα παίρνουν άλλη θέση στον πίνακα.
        unorderedEquals(before[table]!),
        reason: 'ο πίνακας «$table» δεν επανήλθε όπως ήταν',
      );
    }
  });

  // Ο υπολογιστής της Άννας ήταν στο «Χειρουργείο» και μεταφέρθηκε στην
  // «Παθολογική». Η αναίρεση οφείλει να τον φέρει πίσω στο «Χειρουργείο»,
  // όχι χωρίς τμήμα: ο εξοπλισμός έχει πάντα τμήμα.
  test('διαγραφή τμήματος με μεταφορά του εξοπλισμού του διαγραμμένου: η αναίρεση τον φέρνει στο παλιό του τμήμα', () async {
    final deptDel = await insertDept('Χειρουργείο');
    final dept2 = await insertDept('Παθολογική');
    final userA = await db.insert('users', {
      'first_name': 'Άννα',
      'last_name': 'Διαγράφεται',
      'department_id': deptDel,
      'is_deleted': 0,
    });
    final equipA = await db.insert('equipment', {
      'code_equipment': 'E222',
      'department_id': deptDel,
      'is_deleted': 0,
    });
    await db.insert('user_equipment', {
      'user_id': userA,
      'equipment_id': equipA,
    });

    final plans = [
      DepartmentDeletionPlan(
        departmentId: deptDel,
        employeeBatch: const DepartmentEmployeeReassignBatch(transfers: {}),
        sharedBatch: const SharedAssetDisconnectBatchResult(),
        deletedEmployees: [
          DepartmentEmployeeDeletion(
            userId: userA,
            phoneBatch: const SharedAssetDisconnectBatchResult(),
            equipmentBatch: SharedAssetDisconnectBatchResult(
              equipmentTransfers: {
                'E222': SharedAssetTransferTarget.existing(dept2),
              },
            ),
          ),
        ],
      ),
    ];
    final outcome = await applyDepartmentDeletionPlansAtomic(db, plans);
    expect(
      await intVal('SELECT department_id FROM equipment WHERE id=?', [equipA]),
      dept2,
    );

    final undo = await buildDepartmentDeletionUndoRecord(
      db,
      plans: plans,
      outcome: outcome,
      createdDepartmentIds: const [],
    );
    await applyDepartmentDeletionUndo(db, undo);

    expect(
      await intVal('SELECT department_id FROM equipment WHERE id=?', [equipA]),
      deptDel,
    );
  });
}
