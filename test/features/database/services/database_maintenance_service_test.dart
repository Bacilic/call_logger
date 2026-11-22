// Συντήρηση βάσης: κάθε εκκαθάριση γράφεται μαζί με το ίχνος της στο Ιστορικό.
//
// Απόφαση Διευθυντή 22/11/2026: αν το Ιστορικό δεν μπορεί να γραφτεί,
// ακυρώνεται και η εκκαθάριση — δεν μένει ποτέ πίνακας που άδειασε χωρίς να
// φαίνεται ποιος τον άδειασε.
//
//   flutter test test/features/database/services/database_maintenance_service_test.dart

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/features/database/services/database_maintenance_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../test_setup.dart';

void main() {
  group('Συντήρηση βάσης — εκκαθάριση και Ιστορικό μαζί', () {
    late Database db;
    late DatabaseMaintenanceService service;

    registerCallLoggerIsolatedDatabaseHooks();

    setUp(() async {
      await seedIsolatedTestDatabase();
      db = await DatabaseHelper.instance.database;
      await db.delete('audit_log');
      await db.delete('tasks');
      service = DatabaseMaintenanceService();
    });

    Future<void> breakAudit() async {
      await db.execute(
        'CREATE TRIGGER break_audit BEFORE INSERT ON audit_log '
        "BEGIN SELECT RAISE(ABORT, 'σπασμένο Ιστορικό'); END",
      );
      addTearDown(() => db.execute('DROP TRIGGER IF EXISTS break_audit'));
    }

    Future<void> insertClosedTask(String updatedAt) => db.insert('tasks', {
      'title': 'Παλιά κλειστή',
      'status': 'closed',
      'due_date': updatedAt,
      'created_at': updatedAt,
      'updated_at': updatedAt,
      'is_deleted': 0,
    });

    Future<int> count(String table) async =>
        (await db.rawQuery('SELECT COUNT(*) AS n FROM $table')).first['n']!
            as int;

    test('άδειασμα πίνακα: χωρίς Ιστορικό δεν αδειάζει τίποτα', () async {
      await insertClosedTask('2026-01-10T09:00:00.000');
      await breakAudit();

      await expectLater(service.clearTableFull('tasks'), throwsA(anything));

      expect(await count('tasks'), 1);
    });

    test(
      'παλιές κλειστές εκκρεμότητες: χωρίς Ιστορικό δεν σβήνεται καμία',
      () async {
        await insertClosedTask('2025-01-10T09:00:00.000');
        await breakAudit();

        await expectLater(
          service.deleteClosedTasksOlderThan(DateTime(2026, 1, 1)),
          throwsA(anything),
        );

        expect(await count('tasks'), 1);
      },
    );

    test('παλιό Ιστορικό: χωρίς νέο ίχνος δεν σβήνεται το παλιό', () async {
      await db.insert('audit_log', {
        'action': 'ΔΟΚΙΜΗ',
        'timestamp': '2025-01-10T09:00:00.000',
      });
      await breakAudit();

      await expectLater(
        service.deleteAuditLogOlderThan(DateTime(2026, 1, 1)),
        throwsA(anything),
      );

      expect(await count('audit_log'), 1);
    });

    test('επιτυχής εκκαθάριση γράφει και το ίχνος της', () async {
      await insertClosedTask('2025-01-10T09:00:00.000');

      final removed = await service.deleteClosedTasksOlderThan(
        DateTime(2026, 1, 1),
      );

      expect(removed, 1);
      expect(await count('tasks'), 0);
      expect(
        await db.query(
          'audit_log',
          where: 'action = ?',
          whereArgs: ['ΔΙΑΓΡΑΦΗ ΠΑΛΑΙΩΝ ΚΛΕΙΣΤΩΝ ΕΚΚΡΕΜΟΤΗΤΩΝ'],
        ),
        hasLength(1),
      );
    });
  });
}
