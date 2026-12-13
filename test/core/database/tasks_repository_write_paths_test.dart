// Χαρακτηρισμός των κρίσιμων διαδρομών εγγραφής του TasksRepository
// (δημιουργία, τροποποίηση, κλείσιμο, soft διαγραφή εκκρεμότητας):
// τι γράφεται στη βάση και τι ίχνος μένει στο audit_log.
//
//   flutter test test/core/database/tasks_repository_write_paths_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:call_logger/core/database/audit_service.dart';
import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/tasks_repository.dart';
import 'package:call_logger/core/models/operator.dart';
import 'package:call_logger/core/services/current_operator.dart';
import 'package:call_logger/features/tasks/models/task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

import 'package:call_logger/core/database/audit_action_labels.dart';

void main() {
  group('TasksRepository — διαδρομές εγγραφής', () {
    late TasksRepository repo;
    late Database db;

    setUpAll(() async {
      initSqfliteFfiForTests();
      final dir = await Directory.systemTemp.createTemp(
        'tasks_repository_test_',
      );
      await DatabaseHelper.bindTestDatabaseFile('${dir.path}/tasks_repo.db');
      db = await DatabaseHelper.instance.database;
    });

    setUp(() async {
      await seedIsolatedTestDatabase();
      await db.delete('audit_log');
      await db.delete('tasks');
      repo = TasksRepository();
    });

    tearDownAll(() async {
      await releaseCallLoggerTestDatabase();
    });

    Map<String, dynamic>? decodeJson(String? raw) {
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v));
      }
      return null;
    }

    Task newTask({String title = 'Έλεγχος εκτυπωτή στη Γραμματεία'}) => Task(
      title: title,
      description: 'Ο εκτυπωτής βγάζει κενές σελίδες μετά το τελευταίο τόνερ.',
      dueDate: DateTime(2026, 8, 1, 9, 0).toIso8601String(),
      status: 'open',
    );

    test('createTask: γράφει χρονοσφραγίδες, search_index και audit', () async {
      final id = await repo.createTask(newTask());

      final rows = await db.query('tasks', where: 'id = ?', whereArgs: [id]);
      expect(rows, hasLength(1));
      final row = rows.single;
      expect(row['created_at'], isNotNull);
      expect(row['updated_at'], row['created_at']);
      final searchIndex = (row['search_index'] as String?) ?? '';
      expect(
        searchIndex,
        isNotEmpty,
        reason: 'Χωρίς search_index η εκκρεμότητα δεν βρίσκεται στην αναζήτηση',
      );

      final audit = await db.query(
        'audit_log',
        where: 'action = ? AND entity_type = ? AND entity_id = ?',
        whereArgs: ['ΔΗΜΙΟΥΡΓΙΑ ΕΚΚΡΕΜΟΤΗΤΑΣ', AuditEntityTypes.task, id],
      );
      expect(audit, hasLength(1));
      final nv = decodeJson(audit.single['new_values_json'] as String?);
      expect(nv?['title'], 'Έλεγχος εκτυπωτή στη Γραμματεία');
    });

    test('closeTask: κλείσιμο + λύση + audit με το παλιό status', () async {
      final id = await repo.createTask(newTask());

      await repo.closeTask(id, 'Αντικαταστάθηκε το τόνερ.');

      final row = (await db.query(
        'tasks',
        where: 'id = ?',
        whereArgs: [id],
      )).single;
      expect(row['status'], 'closed');
      expect(row['solution_notes'], 'Αντικαταστάθηκε το τόνερ.');

      final audit = await db.query(
        'audit_log',
        where: 'action = ? AND entity_id = ?',
        whereArgs: ['ΚΛΕΙΣΙΜΟ ΕΚΚΡΕΜΟΤΗΤΑΣ', id],
      );
      expect(audit, hasLength(1));
      expect(
        decodeJson(audit.single['old_values_json'] as String?)?['status'],
        'open',
      );
      expect(
        decodeJson(audit.single['new_values_json'] as String?)?['status'],
        'closed',
      );
    });

    test('closeTask σε ανύπαρκτο id: καμία εγγραφή, κανένα audit', () async {
      await repo.closeTask(987654, 'δεν υπάρχει');

      final audit = await db.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: ['ΚΛΕΙΣΙΜΟ ΕΚΚΡΕΜΟΤΗΤΑΣ'],
      );
      expect(audit, isEmpty);
    });

    test('updateTask: αλλαγή τίτλου αφήνει audit με το πριν/μετά', () async {
      final id = await repo.createTask(newTask());
      final stored = Task.fromMap(
        (await db.query('tasks', where: 'id = ?', whereArgs: [id])).single,
      );

      await repo.updateTask(
        stored.copyWith(title: 'Έλεγχος εκτυπωτή — 2ος όροφος'),
      );

      final row = (await db.query(
        'tasks',
        where: 'id = ?',
        whereArgs: [id],
      )).single;
      expect(row['title'], 'Έλεγχος εκτυπωτή — 2ος όροφος');

      final audit = await db.query(
        'audit_log',
        where: 'action = ? AND entity_id = ?',
        whereArgs: ['ΤΡΟΠΟΠΟΙΗΣΗ ΕΚΚΡΕΜΟΤΗΤΑΣ', id],
      );
      expect(audit, hasLength(1));
      expect(
        decodeJson(audit.single['old_values_json'] as String?)?['title'],
        'Έλεγχος εκτυπωτή στη Γραμματεία',
      );
    });

    // Ζωντανός έλεγχος 09/12: η αλλαγή κατηγορίας αποθηκευόταν, αλλά το
    // Ιστορικό δεν την κατέγραφε — η κατηγορία έλειπε από τα πεδία του.
    test('updateTask: αλλαγή κατηγορίας αφήνει ίχνος στο Ιστορικό', () async {
      final id = await repo.createTask(newTask());
      final stored = Task.fromMap(
        (await db.query('tasks', where: 'id = ?', whereArgs: [id])).single,
      );
      await db.delete('audit_log');

      await repo.updateTask(
        stored.copyWith(categoryId: 2, categoryText: 'Medico'),
      );

      final audit = await db.query(
        'audit_log',
        where: 'action = ? AND entity_id = ?',
        whereArgs: ['ΤΡΟΠΟΠΟΙΗΣΗ ΕΚΚΡΕΜΟΤΗΤΑΣ', id],
      );
      expect(audit, hasLength(1));
      expect(
        decodeJson(
          audit.single['new_values_json'] as String?,
        )?['category_text'],
        'Medico',
      );
    });

    test('updateTask χωρίς ουσιαστική αλλαγή: κανένα audit-θόρυβος', () async {
      final id = await repo.createTask(newTask());
      final stored = Task.fromMap(
        (await db.query('tasks', where: 'id = ?', whereArgs: [id])).single,
      );
      await db.delete('audit_log');

      await repo.updateTask(stored);

      final audit = await db.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: ['ΤΡΟΠΟΠΟΙΗΣΗ ΕΚΚΡΕΜΟΤΗΤΑΣ'],
      );
      expect(
        audit,
        isEmpty,
        reason:
            'Αποθήκευση χωρίς αλλαγή στα ελεγχόμενα πεδία δεν πρέπει να '
            'γεμίζει το ιστορικό με κενές τροποποιήσεις',
      );
    });

    test(
      'deleteTask: soft διαγραφή — η γραμμή μένει με is_deleted=1',
      () async {
        final id = await repo.createTask(newTask());

        await repo.deleteTask(id);

        final rows = await db.query('tasks', where: 'id = ?', whereArgs: [id]);
        expect(
          rows,
          hasLength(1),
          reason: 'Soft delete: η εγγραφή διατηρείται',
        );
        expect(rows.single['is_deleted'], 1);
      },
    );

    group('πεδία που ο χρήστης αδειάζει', () {
      Future<Map<String, dynamic>> rowOf(int id) async =>
          (await db.query('tasks', where: 'id = ?', whereArgs: [id])).single;

      test('η σβησμένη περιγραφή σβήνεται και στη βάση', () async {
        final id = await repo.createTask(newTask());
        expect((await rowOf(id))['description'], isNotNull);

        final stored = Task.fromMap(await rowOf(id));
        await repo.updateTask(
          stored.withFormValues(
            title: stored.title,
            description: null,
            dueDate: stored.dueDate,
            priority: stored.priority,
            callerId: stored.callerId,
            userText: stored.userText,
            phoneText: stored.phoneText,
            departmentText: stored.departmentText,
            equipmentText: stored.equipmentText,
            categoryId: stored.categoryId,
            categoryText: stored.categoryText,
          ),
        );

        expect(
          (await rowOf(id))['description'],
          isNull,
          reason: 'Το κενό είναι απόφαση του χρήστη, όχι «καμία αλλαγή»',
        );
      });

      test('τα σβησμένα πεδία καλούντα σβήνονται και στη βάση', () async {
        final id = await repo.createTask(
          Task(
            title: 'Με στοιχεία καλούντα',
            dueDate: DateTime(2026, 8, 1, 9).toIso8601String(),
            status: 'open',
            userText: 'Ψαρρά Σοφία',
            phoneText: '2565',
            departmentText: 'Γραμματεία ΤΕΠ',
            equipmentText: '5067',
          ),
        );
        final stored = Task.fromMap(await rowOf(id));
        expect(stored.userText, 'Ψαρρά Σοφία');

        await repo.updateTask(
          stored.withFormValues(
            title: stored.title,
            description: stored.description,
            dueDate: stored.dueDate,
            priority: stored.priority,
            callerId: null,
            userText: null,
            phoneText: null,
            departmentText: null,
            equipmentText: null,
            categoryId: null,
            categoryText: null,
          ),
        );

        final row = await rowOf(id);
        expect(row['user_text'], isNull);
        expect(row['phone_text'], isNull);
        expect(row['department_text'], isNull);
        expect(row['equipment_text'], isNull);
      });

      test('η withFormValues δεν αγγίζει τίποτα εκτός φόρμας', () async {
        final id = await repo.createTask(newTask());
        await repo.closeTask(id, 'Αντικαταστάθηκε το τόνερ.');
        final stored = Task.fromMap(await rowOf(id));

        final edited = stored.withFormValues(
          title: 'Νέος τίτλος',
          description: null,
          dueDate: stored.dueDate,
          priority: 2,
          callerId: null,
          userText: null,
          phoneText: null,
          departmentText: null,
          equipmentText: null,
          categoryId: null,
          categoryText: null,
        );

        // Ό,τι δεν ανήκει στη φόρμα μένει ακριβώς όπως ήταν — και ο έλεγχος
        // γίνεται πάνω στο toMap, ώστε να πιάνει και πεδία που θα προστεθούν.
        const formKeys = {
          'title',
          'description',
          'due_date',
          'priority',
          'caller_id',
          'user_text',
          'phone_text',
          'department_text',
          'equipment_text',
        };
        final before = stored.toMap();
        final after = edited.toMap();
        for (final key in before.keys.where((k) => !formKeys.contains(k))) {
          expect(
            after[key],
            before[key],
            reason:
                'Το «$key» δεν ανήκει στη φόρμα και δεν επιτρέπεται να αλλάξει',
          );
        }
        expect(after['completed_at'], before['completed_at']);
        expect(after['solution_notes'], 'Αντικαταστάθηκε το τόνερ.');
      });
    });

    group('completed_at — η σφραγίδα ολοκλήρωσης', () {
      Future<Map<String, dynamic>> rowOf(int id) async =>
          (await db.query('tasks', where: 'id = ?', whereArgs: [id])).single;

      Future<Task> taskOf(int id) async => Task.fromMap(await rowOf(id));

      test('closeTask: σφραγίζει τη στιγμή ολοκλήρωσης', () async {
        final id = await repo.createTask(newTask());

        await repo.closeTask(id, 'Αντικαταστάθηκε το τόνερ.');

        expect((await rowOf(id))['completed_at'], isNotNull);
      });

      test('αναίρεση ολοκλήρωσης: η στιγμή παραμένει', () async {
        final id = await repo.createTask(newTask());
        await repo.closeTask(id, 'Αντικαταστάθηκε το τόνερ.');
        final closedAt = (await rowOf(id))['completed_at'] as String?;

        await repo.updateTask((await taskOf(id)).copyWith(status: 'open'));

        final row = await rowOf(id);
        expect(row['status'], 'open');
        expect(
          row['completed_at'],
          closedAt,
          reason: 'Η κάρτα δείχνει πότε είχε λυθεί — δεν σβήνεται στο άνοιγμα',
        );
      });

      test('επεξεργασία ολοκληρωμένης: η στιγμή δεν μετακινείται', () async {
        final id = await repo.createTask(newTask());
        await repo.closeTask(id, 'Αντικαταστάθηκε το τόνερ.');
        final closedAt = (await rowOf(id))['completed_at'] as String?;

        await repo.updateTask(
          (await taskOf(id)).copyWith(title: 'Διορθωμένος τίτλος'),
        );

        final row = await rowOf(id);
        expect(row['title'], 'Διορθωμένος τίτλος');
        expect(
          row['completed_at'],
          closedAt,
          reason: 'Μια διόρθωση κειμένου δεν είναι νέα ολοκλήρωση',
        );
      });

      test('δεύτερο κλείσιμο: η στιγμή ενημερώνεται', () async {
        final id = await repo.createTask(newTask());
        await repo.closeTask(id, 'Πρώτη λύση.');
        final firstClosedAt = (await rowOf(id))['completed_at'] as String?;
        await repo.updateTask((await taskOf(id)).copyWith(status: 'open'));

        await repo.closeTask(id, 'Δεύτερη λύση.');

        final row = await rowOf(id);
        expect(firstClosedAt, isNotNull);
        expect(
          row['completed_at'],
          row['updated_at'],
          reason: 'Το νέο κλείσιμο ξαναγράφει τη σφραγίδα στη στιγμή του',
        );
      });

      test('ανοιχτή εκκρεμότητα: καμία σφραγίδα', () async {
        final id = await repo.createTask(newTask());

        expect((await rowOf(id))['completed_at'], isNull);
      });
    });

    group('closed_by_operator_id — ποιος ολοκλήρωσε', () {
      Future<Map<String, dynamic>> rowOf(int id) async =>
          (await db.query('tasks', where: 'id = ?', whereArgs: [id])).single;

      Future<Task> taskOf(int id) async => Task.fromMap(await rowOf(id));

      Operator person(int id, String name) =>
          Operator(id: id, displayName: name, createdAt: DateTime(2026, 1, 1));

      tearDown(CurrentOperator.reset);

      test('closeTask: σφραγίζει τον ενεργό χειριστή', () async {
        CurrentOperator.activate(person(11, 'Βασίλης'));
        final id = await repo.createTask(newTask());

        await repo.closeTask(id, 'Αντικαταστάθηκε το τόνερ.');

        expect((await rowOf(id))['closed_by_operator_id'], 11);
      });

      test('ξένη ανάθεση: σφραγίζεται ο κλείσας, όχι ο υπεύθυνος', () async {
        CurrentOperator.activate(person(11, 'Βασίλης'));
        final id = await repo.createTask(newTask());
        await repo.assignTask(id, 22);

        await repo.closeTask(id, 'Το έλυσα εγώ στη βάρδια μου.');

        final row = await rowOf(id);
        expect(row['assigned_operator_id'], 22);
        expect(row['closed_by_operator_id'], 11);
      });

      test('αναίρεση ολοκλήρωσης: ο κλείσας παραμένει', () async {
        CurrentOperator.activate(person(11, 'Βασίλης'));
        final id = await repo.createTask(newTask());
        await repo.closeTask(id, 'Αντικαταστάθηκε το τόνερ.');

        await repo.updateTask((await taskOf(id)).copyWith(status: 'open'));

        final row = await rowOf(id);
        expect(row['status'], 'open');
        expect(
          row['closed_by_operator_id'],
          11,
          reason: 'Η αναίρεση χρειάζεται να δείχνει ποιος είχε κλείσει',
        );
      });

      test('επεξεργασία ολοκληρωμένης: ο κλείσας δεν αλλάζει', () async {
        CurrentOperator.activate(person(11, 'Βασίλης'));
        final id = await repo.createTask(newTask());
        await repo.closeTask(id, 'Αντικαταστάθηκε το τόνερ.');

        CurrentOperator.activate(person(22, 'Βλάσης'));
        await repo.updateTask(
          (await taskOf(id)).copyWith(title: 'Διορθωμένος τίτλος'),
        );

        expect((await rowOf(id))['closed_by_operator_id'], 11);
      });

      test('νέο κλείσιμο μετά από αναίρεση: γράφεται ο νέος', () async {
        CurrentOperator.activate(person(11, 'Βασίλης'));
        final id = await repo.createTask(newTask());
        await repo.closeTask(id, 'Πρώτη λύση.');
        await repo.updateTask((await taskOf(id)).copyWith(status: 'open'));

        CurrentOperator.activate(person(22, 'Βλάσης'));
        await repo.closeTask(id, 'Δεύτερη λύση.');

        expect((await rowOf(id))['closed_by_operator_id'], 22);
      });

      test('χωρίς αναγνωρισμένο χειριστή: μένει κενό', () async {
        CurrentOperator.reset();
        final id = await repo.createTask(newTask());

        await repo.closeTask(id, 'Αντικαταστάθηκε το τόνερ.');

        final row = await rowOf(id);
        expect(row['completed_at'], isNotNull);
        expect(row['closed_by_operator_id'], isNull);
      });

      test('ανοιχτή εκκρεμότητα: καμία σφραγίδα', () async {
        CurrentOperator.activate(person(11, 'Βασίλης'));
        final id = await repo.createTask(newTask());

        expect((await rowOf(id))['closed_by_operator_id'], isNull);
      });
    });

    test(
      'δεύτερη διαγραφή της ίδιας εκκρεμότητας: μία εγγραφή στο Ιστορικό',
      () async {
        final id = await repo.createTask(
          Task(
            title: 'Εκτυπωτής Γραμματείας ΤΕΠ',
            dueDate: DateTime(2026, 10, 17, 10).toIso8601String(),
            status: 'open',
          ),
        );
        // Δύο σταθμοί πατούν «Διαγραφή» σχεδόν ταυτόχρονα.
        await repo.deleteTask(id);
        await repo.deleteTask(id);

        final deletions = await db.query(
          'audit_log',
          where: 'entity_type = ? AND entity_id = ? AND action = ?',
          whereArgs: [AuditEntityTypes.task, id, kAuditActionDelete],
        );
        expect(deletions, hasLength(1));
      },
    );

    test('κλείσιμο: η εγγραφή Ιστορικού γράφει ποια εκκρεμότητα', () async {
      final id = await repo.createTask(
        Task(
          title: 'Εκτυπωτής Γραμματείας ΤΕΠ',
          dueDate: DateTime(2026, 10, 17, 10).toIso8601String(),
          status: 'open',
        ),
      );
      await repo.closeTask(id, 'Άλλαξε το τόνερ.');

      final closes = await db.query(
        'audit_log',
        where: 'entity_type = ? AND entity_id = ? AND action = ?',
        whereArgs: [AuditEntityTypes.task, id, 'ΚΛΕΙΣΙΜΟ ΕΚΚΡΕΜΟΤΗΤΑΣ'],
      );
      expect(closes.single['entity_name'], 'Εκτυπωτής Γραμματείας ΤΕΠ');
    });
  });
}
