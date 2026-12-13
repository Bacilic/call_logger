// Το ερώτημα της λίστας ενώνεται με τις κλήσεις, που έχουν ΟΜΩΝΥΜΕΣ στήλες
// (`status`, `search_index`, `created_at`). Κάθε φίλτρο και κάθε ταξινόμηση
// πρέπει να γράφει `tasks.<στήλη>` — αλλιώς η βάση απαντά «ambiguous column
// name» και η οθόνη μένει για πάντα στο «Φόρτωση εκκρεμοτήτων…».
//
//   flutter test test/core/database/tasks_filtered_query_join_test.dart

import 'dart:io';

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/tasks_lansweeper_repository.dart';
import 'package:call_logger/core/database/tasks_repository.dart';
import 'package:call_logger/core/models/owner_filter.dart';
import 'package:call_logger/features/tasks/models/task.dart';
import 'package:call_logger/features/tasks/models/task_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

void main() {
  group('η λίστα εκκρεμοτήτων με ένωση προς τις κλήσεις', () {
    late TasksRepository repo;
    late Database db;
    late int callId;

    setUpAll(() async {
      initSqfliteFfiForTests();
      final dir = await Directory.systemTemp.createTemp('tasks_join_');
      await DatabaseHelper.bindTestDatabaseFile('${dir.path}/join.db');
      db = await DatabaseHelper.instance.database;
    });

    setUp(() async {
      await seedIsolatedTestDatabase();
      await db.delete('tasks');
      await db.delete('calls');
      repo = TasksRepository();
      callId = await db.insert('calls', {
        'issue': 'Δεν τυπώνει',
        'status': 'completed',
        'lansweeper_main_ticket_id': '6005',
      });
      await repo.createTask(
        Task(
          callId: callId,
          title: 'Από κλήση με αίτημα',
          dueDate: DateTime.now().toIso8601String(),
          status: 'open',
        ),
      );
      await repo.createTask(
        Task(
          title: 'Αυτόνομη',
          dueDate: DateTime.now().toIso8601String(),
          status: 'open',
        ),
      );
    });

    tearDownAll(() async {
      await releaseCallLoggerTestDatabase();
    });

    test('φιλτράρισμα κατάστασης δεν γίνεται ασαφές', () async {
      final tasks = await repo.getFilteredTasks(
        const TaskFilter(statuses: [TaskStatus.open]),
      );

      expect(tasks, hasLength(2));
    });

    test('αναζήτηση κειμένου δεν γίνεται ασαφής', () async {
      final tasks = await repo.getFilteredTasks(
        const TaskFilter(statuses: [TaskStatus.open], searchQuery: 'αυτόνομη'),
      );

      expect(tasks, hasLength(1));
      expect(tasks.single.title, 'Αυτόνομη');
    });

    test('η αναζήτηση αγνοεί παύλες, τελείες και αποστρόφους', () async {
      await repo.createTask(
        Task(
          title: 'Έλεγχος MX-B427W',
          dueDate: DateTime.now().toIso8601String(),
          status: 'open',
        ),
      );
      Future<List<String>> found(String query) async =>
          (await repo.getFilteredTasks(
            TaskFilter(statuses: const [TaskStatus.open], searchQuery: query),
          )).map((t) => t.title).toList();

      expect(await found('mxb427w'), ['Έλεγχος MX-B427W']);
      expect(await found('MX.B427W ελεγχος'), ['Έλεγχος MX-B427W']);
      expect(await found('mxb428'), isEmpty);
    });

    test('κάθε ταξινόμηση δουλεύει πάνω στην ένωση', () async {
      for (final option in TaskSortOption.values) {
        final tasks = await repo.getFilteredTasks(
          TaskFilter(statuses: const [TaskStatus.open], sortBy: option),
        );
        expect(tasks, hasLength(2), reason: 'ταξινόμηση ${option.name}');
      }
    });

    test('φίλτρο ευθύνης δουλεύει πάνω στην ένωση', () async {
      final tasks = await repo.getFilteredTasks(
        const TaskFilter(
          statuses: [TaskStatus.open],
          owner: OwnerFilter.unassigned,
        ),
      );

      expect(tasks, isNotEmpty);
    });

    test('η εκκρεμότητα φέρνει μαζί το αίτημα ΤΗΣ ΚΛΗΣΗΣ της', () async {
      final tasks = await repo.getFilteredTasks(
        const TaskFilter(statuses: [TaskStatus.open]),
      );

      final linked = tasks.firstWhere((t) => t.callId == callId);
      final standalone = tasks.firstWhere((t) => t.callId == null);
      expect(linked.linkedCallTicketId, '6005');
      expect(standalone.linkedCallTicketId, isNull);
    });

    test('το αίτημα της κλήσης ΔΕΝ μπερδεύεται με το δικό της', () async {
      final tasks = await repo.getFilteredTasks(
        const TaskFilter(statuses: [TaskStatus.open]),
      );
      final linked = tasks.firstWhere((t) => t.callId == callId);

      expect(linked.lansweeperMainTicketId, isNull);
      await TasksLansweeperRepository(db)
          .markSubmitted(taskId: linked.id!, ticketId: '7100');

      final after = (await repo.getFilteredTasks(
        const TaskFilter(statuses: [TaskStatus.open]),
      )).firstWhere((t) => t.callId == callId);
      expect(after.lansweeperMainTicketId, '7100');
      expect(after.linkedCallTicketId, '6005');
    });

    // Το ημερολόγιο δίνει σκέτες μέρες (μεσάνυχτα)· η λήξη έχει και ώρα.
    group('το εύρος ημερομηνιών είναι ολόκληρες μέρες', () {
      Future<void> seedDueAt(List<String> dueDates) async {
        await db.delete('tasks');
        for (final due in dueDates) {
          await repo.createTask(
            Task(
              title: due,
              dueDate: DateTime.parse(due).toIso8601String(),
              status: 'open',
            ),
          );
        }
      }

      TaskFilter range(DateTime start, DateTime end) => TaskFilter(
        statuses: const [TaskStatus.open],
        startDate: start,
        endDate: end,
        sortBy: TaskSortOption.dueAt,
        sortAscending: true,
      );

      Future<List<String>> listed(TaskFilter filter) async =>
          (await repo.getFilteredTasks(filter)).map((t) => t.title).toList();

      const november = [
        '2026-11-03 23:59',
        '2026-11-04 00:00',
        '2026-11-04 08:00',
        '2026-11-04 23:59',
        '2026-11-05 08:00',
        '2026-11-06 08:00',
        '2026-11-06 23:59',
        '2026-11-07 00:00',
        '2026-11-07 08:00',
      ];

      test('η τελευταία μέρα του εύρους περιλαμβάνεται ολόκληρη', () async {
        await seedDueAt(november);

        expect(
          await listed(range(DateTime(2026, 11, 4), DateTime(2026, 11, 6))),
          november.sublist(1, 7),
        );
      });

      test('εύρος μίας μέρας δείχνει όλη τη μέρα', () async {
        await seedDueAt(november);

        expect(
          await listed(range(DateTime(2026, 11, 4), DateTime(2026, 11, 4))),
          november.sublist(1, 4),
        );
      });

      test('τα πλήθη συμφωνούν με τη λίστα', () async {
        await seedDueAt(november);
        final filter = range(DateTime(2026, 11, 4), DateTime(2026, 11, 6));

        expect(await repo.countFilteredTasks(filter), 6);
        expect((await repo.getTaskCounts(filter))[TaskStatus.open], 6);
      });

      test('η μέρα των 25 ωρών δεν χάνει την τελευταία', () async {
        await seedDueAt(['2026-10-25 23:30', '2026-10-26 00:00']);

        expect(
          await listed(range(DateTime(2026, 10, 25), DateTime(2026, 10, 25))),
          ['2026-10-25 23:30'],
        );
      });

      test('η 31/12 δεν παίρνει μαζί την Πρωτοχρονιά', () async {
        await seedDueAt(['2026-12-31 23:59', '2027-01-01 00:00']);

        expect(
          await listed(range(DateTime(2026, 12, 31), DateTime(2026, 12, 31))),
          ['2026-12-31 23:59'],
        );
      });
    });

    test('μία εκκρεμότητα διαβάζεται με τη σημαία διαγραμμένου καλούντα, '
        'όπως στη λίστα', () async {
      final userId = await db.insert('users', {
        'first_name': 'Βαρβάρα',
        'last_name': 'Ψαρρά',
        'is_deleted': 1,
      });
      final taskId = await repo.createTask(
        Task(
          callId: callId,
          callerId: userId,
          userText: 'Βαρβάρα Ψαρρά',
          title: 'Με διαγραμμένο καλούντα',
          dueDate: DateTime.now().toIso8601String(),
          status: 'open',
        ),
      );

      final byId = await repo.getTaskById(taskId);
      final row = await repo.getTaskRowById(taskId);
      final forCall = await repo.getTasksForCall(callId);

      expect(byId!.callerLinkedDeleted, isTrue, reason: 'getTaskById');
      expect(
        Task.fromMap(row!).callerLinkedDeleted,
        isTrue,
        reason: 'getTaskRowById',
      );
      expect(
        forCall.singleWhere((t) => t.id == taskId).callerLinkedDeleted,
        isTrue,
        reason: 'getTasksForCall',
      );
    });

    // Φίλτρο κατηγορίας (απόφαση Διευθυντή 09/12/2026): πολλές μαζί, και
    // «Χωρίς κατηγορία». Οι κλήσεις έχουν ομώνυμη στήλη `category_id`.
    group('φίλτρο κατηγορίας', () {
      Future<int> withCategory(String title, int? id, String? name) =>
          repo.createTask(
            Task(
              title: title,
              dueDate: DateTime.now().toIso8601String(),
              status: 'open',
              categoryId: id,
              categoryText: name,
            ),
          );

      Future<Set<String>> titlesFor(TaskCategoryFilter category) async => {
        for (final t in await repo.getFilteredTasks(
          TaskFilter(category: category),
        ))
          t.title,
      };

      setUp(() async {
        await withCategory('Medico 1', 901, 'Medico');
        await withCategory('Nexus 1', 902, 'Nexus');
        await withCategory('Word 1', 903, 'Word');
      });

      test('μία κατηγορία δείχνει μόνο τις δικές της', () async {
        expect(await titlesFor(const TaskCategoryFilter(ids: {901})), {
          'Medico 1',
        });
      });

      test('πολλές μαζί δείχνουν όλες όσες ταιριάζουν', () async {
        expect(await titlesFor(const TaskCategoryFilter(ids: {901, 902})), {
          'Medico 1',
          'Nexus 1',
        });
      });

      test(
        '«Χωρίς κατηγορία» δείχνει όσες δεν έχουν, και συνδυάζεται',
        () async {
          expect(
            await titlesFor(const TaskCategoryFilter(uncategorized: true)),
            {'Από κλήση με αίτημα', 'Αυτόνομη'},
          );
          expect(
            await titlesFor(
              const TaskCategoryFilter(ids: {903}, uncategorized: true),
            ),
            {'Από κλήση με αίτημα', 'Αυτόνομη', 'Word 1'},
          );
        },
      );

      test(
        'οι επιλογές του φίλτρου είναι οι κατηγορίες που έχουν εκκρεμότητες',
        () async {
          final options = await repo.getTaskCategoryOptions();
          expect(options.map((o) => o.name), ['Medico', 'Nexus', 'Word']);
          expect(await repo.hasUncategorizedTasks(), isTrue);
        },
      );

      test('η εκκρεμότητα από κλήση κρατά την κατηγορία της κλήσης', () async {
        final id = await repo.createFromCall(
          callerName: null,
          description: 'Δεν ανοίγει το Nexus',
          callDate: DateTime.now(),
          categoryName: 'Nexus',
          categoryId: 902,
          categoryText: 'Nexus',
        );

        final task = await repo.getTaskById(id);
        expect(task!.categoryId, 902);
        expect(task.categoryLabel, 'Nexus');
      });

      test('η αφαίρεση κατηγορίας από τη φόρμα γράφεται', () async {
        final id = await withCategory('Θα αδειάσει', 901, 'Medico');
        final stored = (await repo.getTaskById(id))!;

        await repo.updateTask(
          stored.withFormValues(
            title: stored.title,
            description: stored.description,
            dueDate: stored.dueDate,
            priority: stored.priority,
            callerId: stored.callerId,
            userText: stored.userText,
            phoneText: stored.phoneText,
            departmentText: stored.departmentText,
            equipmentText: stored.equipmentText,
            categoryId: null,
            categoryText: null,
          ),
        );

        final after = (await repo.getTaskById(id))!;
        expect(after.categoryId, isNull);
        expect(after.categoryLabel, isNull);
      });
    });
  });
}
