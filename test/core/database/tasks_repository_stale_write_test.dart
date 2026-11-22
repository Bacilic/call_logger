// Ο φρουρός μπαγιάτικης εγγραφής: σε κοινόχρηστη βάση δύο χρήστες κρατούν ο
// καθένας τη δική του εικόνα, και ο δεύτερος που αποθηκεύει δεν επιτρέπεται να
// σβήσει σιωπηλά τη δουλειά του πρώτου.
//
//   flutter test test/core/database/tasks_repository_stale_write_test.dart

import 'dart:io';

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/tasks_repository.dart';
import 'package:call_logger/core/errors/task_deleted_elsewhere_exception.dart';
import 'package:call_logger/core/errors/task_stale_exception.dart';
import 'package:call_logger/features/tasks/models/task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

void main() {
  group('TasksRepository — φρουρός μπαγιάτικης εγγραφής', () {
    late TasksRepository repo;
    late Database db;

    setUpAll(() async {
      initSqfliteFfiForTests();
      final dir = await Directory.systemTemp.createTemp('tasks_stale_test_');
      await DatabaseHelper.bindTestDatabaseFile('${dir.path}/tasks_stale.db');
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

    Future<Task> readTask(int id) async {
      final rows = await db.query('tasks', where: 'id = ?', whereArgs: [id]);
      return Task.fromMap(Map<String, dynamic>.from(rows.single));
    }

    /// Στήνει το σενάριο: ο Bacilic κρατά την εικόνα των 16:31, ο Βλάσης
    /// ολοκληρώνει στο μεταξύ.
    Future<({Task stale, int id})> staleAfterOtherClosed() async {
      final id = await repo.createTask(
        Task(
          title: 'Για δω τι θα δω;',
          description: 'Δοκιμή για χρήστες',
          dueDate: DateTime(2026, 8, 22, 16, 31).toIso8601String(),
          status: 'open',
        ),
      );
      // Η εικόνα που κρατά η οθόνη του Bacilic.
      final stale = await readTask(id);

      // Ο Βλάσης ολοκληρώνει από το δικό του μηχάνημα.
      await repo.closeTask(id, 'Αντικαταστάθηκε το καλώδιο.');

      final afterOther = await readTask(id);
      expect(
        afterOther.updatedAt,
        isNot(stale.updatedAt),
        reason:
            'Χωρίς αλλαγή σφραγίδας το σενάριο δεν στήθηκε — το τεστ θα ήταν κενό',
      );
      return (stale: stale, id: id);
    }

    test('updateTask: η ξένη ολοκλήρωση δεν εξαφανίζεται σιωπηλά', () async {
      final scenario = await staleAfterOtherClosed();

      await expectLater(
        () => repo.updateTask(
          scenario.stale.copyWith(status: TaskStatus.snoozed.toDbValue),
        ),
        throwsA(isA<TaskStaleException>()),
      );

      final row = await readTask(scenario.id);
      expect(
        row.status,
        TaskStatus.closed.toDbValue,
        reason: 'Η ολοκλήρωση του άλλου χρήστη πρέπει να έχει μείνει ακέραιη',
      );
      expect(row.solutionNotes, 'Αντικαταστάθηκε το καλώδιο.');
    });

    test('updateTask: η εξαίρεση δείχνει τη φρέσκια εγγραφή', () async {
      final scenario = await staleAfterOtherClosed();

      try {
        await repo.updateTask(
          scenario.stale.copyWith(status: TaskStatus.open.toDbValue),
        );
        fail('Έπρεπε να απορριφθεί η μπαγιάτικη εγγραφή');
      } on TaskStaleException catch (e) {
        expect(e.fresh.status, TaskStatus.closed.toDbValue);
        expect(e.fresh.solutionNotes, 'Αντικαταστάθηκε το καλώδιο.');
        expect(e.attempted.status, TaskStatus.open.toDbValue);
        expect(
          e.changedAt,
          isNotNull,
          reason: 'Η στιγμή της ξένης αλλαγής έρχεται από το Ιστορικό',
        );
      }
    });

    test('updateTask: με force ο χρήστης γράφει εν γνώσει του', () async {
      final scenario = await staleAfterOtherClosed();

      await repo.updateTask(
        scenario.stale.copyWith(status: TaskStatus.open.toDbValue),
        force: true,
      );

      final row = await readTask(scenario.id);
      expect(row.status, TaskStatus.open.toDbValue);
    });

    test('updateTask: διαγραμμένη από άλλον σταθμό δεν ανασταίνεται', () async {
      final id = await repo.createTask(
        Task(
          title: 'Εκτυπωτής Γραμματείας ΤΕΠ',
          dueDate: DateTime(2026, 10, 17, 10).toIso8601String(),
          status: 'open',
        ),
      );
      // Η εικόνα που κρατά η φόρμα επεξεργασίας του σταθμού Α.
      final open = await readTask(id);

      // Ο σταθμός Β τη διαγράφει.
      await repo.deleteTask(id);

      await expectLater(
        () => repo.updateTask(
          open.copyWith(title: 'Εκτυπωτής Γραμματείας ΤΕΠ — νέο τόνερ'),
          expected: open,
        ),
        throwsA(isA<TaskDeletedElsewhereException>()),
      );

      final row = await readTask(id);
      expect(row.isDeleted, isTrue, reason: 'Η διαγραφή πρέπει να μείνει');
      expect(row.title, 'Εκτυπωτής Γραμματείας ΤΕΠ');
    });

    test('updateTask: χωρίς διένεξη γράφει κανονικά', () async {
      final id = await repo.createTask(
        Task(
          title: 'Ήσυχη εκκρεμότητα',
          dueDate: DateTime(2026, 8, 22, 16, 31).toIso8601String(),
          status: 'open',
        ),
      );
      final fresh = await readTask(id);

      await repo.updateTask(fresh.copyWith(title: 'Μετονομασμένη'));

      expect((await readTask(id)).title, 'Μετονομασμένη');
    });

    test('closeTask: δεύτερο κλείσιμο δεν σβήνει την ξένη λύση', () async {
      final scenario = await staleAfterOtherClosed();

      await expectLater(
        () => repo.closeTask(
          scenario.id,
          'Άν την έχει ολοκληρώσει ο Βλάσης;;',
          expected: scenario.stale,
        ),
        throwsA(isA<TaskStaleException>()),
      );

      expect(
        (await readTask(scenario.id)).solutionNotes,
        'Αντικαταστάθηκε το καλώδιο.',
      );
    });

    test('closeTask: με force γράφεται η δική μου λύση', () async {
      final scenario = await staleAfterOtherClosed();

      await repo.closeTask(
        scenario.id,
        'Άν την έχει ολοκληρώσει ο Βλάσης;;',
        expected: scenario.stale,
        force: true,
      );

      expect(
        (await readTask(scenario.id)).solutionNotes,
        'Άν την έχει ολοκληρώσει ο Βλάσης;;',
      );
    });

    // Το κλείσιμο γράφει μόνο κατάσταση και λύση: μια άσχετη ξένη αλλαγή στο
    // μεταξύ δεν χάνεται, άρα δεν είναι διένεξη.
    test(
      'closeTask: άσχετη ξένη αλλαγή στο μεταξύ δεν είναι διένεξη',
      () async {
        final id = await repo.createTask(
          Task(
            title: 'Εκτυπωτής Λογιστηρίου',
            dueDate: DateTime(2026, 11, 4, 9).toIso8601String(),
            status: 'open',
          ),
        );
        final mine = await readTask(id);
        await db.update(
          'tasks',
          {
            'title': 'Εκτυπωτής Λογιστηρίου (2ος όροφος)',
            'updated_at': DateTime(2026, 11, 4, 10).toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [id],
        );

        await repo.closeTask(id, 'Άλλαξε το τύμπανο.', expected: mine);

        final row = await readTask(id);
        expect(row.status, TaskStatus.closed.toDbValue);
        expect(row.solutionNotes, 'Άλλαξε το τύμπανο.');
        expect(row.title, 'Εκτυπωτής Λογιστηρίου (2ος όροφος)');
      },
    );

    test('closeTask: χωρίς αναμενόμενη σφραγίδα δεν μπλοκάρει', () async {
      // Fail-open: ροή ή εγγραφή που δεν κουβαλά αφετηρία δεν γίνεται άσωστη.
      final scenario = await staleAfterOtherClosed();

      await repo.closeTask(scenario.id, 'Χωρίς σφραγίδα.');

      expect((await readTask(scenario.id)).solutionNotes, 'Χωρίς σφραγίδα.');
    });

    // Η σφραγίδα λέει «κάτι άγγιξε τη γραμμή», όχι «κάποιος άλλαξε κάτι που
    // πάω να γράψω». Όσο ο φρουρός έκρινε μόνο τη σφραγίδα, μια εγγραφή που
    // δεν άλλαξε τίποτα ουσιαστικό — ή που την έκανε ο ίδιος ο χρήστης από
    // άλλη ροή — εμφανιζόταν ως ξένη διένεξη, με τον διάλογο να ομολογεί ότι
    // δεν έχει τι να αναφέρει ως χαμένο.
    test('updateTask: σφραγίδα αλλαγμένη χωρίς διαφορά περιεχομένου δεν είναι διένεξη', () async {
      final id = await repo.createTask(
        Task(
          title: 'Ήσυχη εκκρεμότητα',
          dueDate: DateTime(2026, 8, 22, 16, 31).toIso8601String(),
          status: 'open',
        ),
      );
      final mine = await readTask(id);

      // Κάτι άγγιξε τη γραμμή χωρίς να αλλάξει καμία τιμή της.
      await db.update(
        'tasks',
        {'updated_at': DateTime(2026, 8, 26, 9, 15).toIso8601String()},
        where: 'id = ?',
        whereArgs: [id],
      );
      expect(
        (await readTask(id)).updatedAt,
        isNot(mine.updatedAt),
        reason: 'Χωρίς αλλαγή σφραγίδας το σενάριο δεν στήθηκε',
      );

      await repo.updateTask(
        mine.copyWith(title: 'Δικός μου νέος τίτλος'),
        expected: mine,
      );

      expect((await readTask(id)).title, 'Δικός μου νέος τίτλος');
    });

    test(
      'updateTask: με αφετηρία, η ξένη αλλαγή εξακολουθεί να μπλοκάρει',
      () async {
        final scenario = await staleAfterOtherClosed();

        await expectLater(
          () => repo.updateTask(
            scenario.stale.copyWith(status: TaskStatus.snoozed.toDbValue),
            expected: scenario.stale,
          ),
          throwsA(isA<TaskStaleException>()),
        );

        expect(
          (await readTask(scenario.id)).status,
          TaskStatus.closed.toDbValue,
          reason: 'Η ολοκλήρωση του άλλου πρέπει να έχει μείνει ακέραιη',
        );
      },
    );

    // Δύο σταθμοί: ο Α διαγράφει, ο Β κλείνει με την παλιά εικόνα. Το
    // κλείσιμο δεν περνά σιωπηλά πάνω σε διαγραμμένη εκκρεμότητα.
    test(
      'closeTask: διαγραμμένη από άλλον σταθμό δεν κλείνει σιωπηλά',
      () async {
        final id = await repo.createTask(
          Task(
            title: 'Οθόνη Ακτινολογικού',
            dueDate: DateTime(2026, 11, 4, 9).toIso8601String(),
            status: 'open',
          ),
        );
        final stale = await readTask(id);
        await repo.deleteTask(id);

        await expectLater(
          () => repo.closeTask(id, 'Αλλάχτηκε η οθόνη.', expected: stale),
          throwsA(isA<TaskDeletedElsewhereException>()),
        );

        final row = await readTask(id);
        expect(row.status, TaskStatus.open.toDbValue);
        expect(row.isDeleted, isTrue);
      },
    );

    // Αντίστροφα: ο Α κλείνει, ο Β διαγράφει με την παλιά εικόνα. Ο Β
    // ενημερώνεται ότι τον πρόλαβαν και αποφασίζει.
    test(
      'deleteTask: ξένο κλείσιμο στο μεταξύ → διένεξη, όχι σιωπηλή διαγραφή',
      () async {
        final scenario = await staleAfterOtherClosed();

        await expectLater(
          () => repo.deleteTask(scenario.id, expected: scenario.stale),
          throwsA(isA<TaskStaleException>()),
        );
        expect((await readTask(scenario.id)).isDeleted, isFalse);

        // «Διαγραφή ούτως ή άλλως»: εν γνώσει του.
        await repo.deleteTask(
          scenario.id,
          expected: scenario.stale,
          force: true,
        );
        expect((await readTask(scenario.id)).isDeleted, isTrue);
      },
    );

    test('deleteTask: χωρίς διένεξη διαγράφει κανονικά', () async {
      final id = await repo.createTask(
        Task(
          title: 'Ήσυχη διαγραφή',
          dueDate: DateTime(2026, 11, 4, 9).toIso8601String(),
          status: 'open',
        ),
      );
      final fresh = await readTask(id);

      await repo.deleteTask(id, expected: fresh);

      expect((await readTask(id)).isDeleted, isTrue);
    });
  });
}
