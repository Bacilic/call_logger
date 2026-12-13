// Ακύρωση διαλόγου του «+» (κουμπί ή κλικ έξω) = τίποτα δεν γράφεται.
//
// Χρειάζεται πραγματική οθόνη (οι διάλογοι ανοίγουν) ΚΑΙ πραγματική βάση — γι'
// αυτό ζει σε δικό του αρχείο, με τη βάση πάντα μέσα σε `runAsync`.
//
//   flutter test test/features/calls/quick_add_dismiss_writes_nothing_test.dart

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/services/lookup_service.dart';
import 'package:call_logger/core/utils/search_text_normalizer.dart';
import 'package:call_logger/features/calls/provider/lookup_provider.dart';
import 'package:call_logger/features/calls/provider/smart_entity_selector_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/association_two_step_runner.dart';
import '../../test_setup.dart';

typedef _Seeded = ({ProviderContainer container, int koika});

/// Κόικα στις Άδειες με προσωπικό 2519· το 2858 και το 5067 είναι κοινά του
/// Χρηματικού.
Future<_Seeded> _seed() async {
  await AssociationTwoStepRunner.resetCatalog();
  final db = await DatabaseHelper.instance.database;
  Future<int> department(String name) => db.insert('departments', {
    'name': name,
    'name_key': SearchTextNormalizer.normalizeForSearch(name),
    'is_deleted': 0,
  });
  final leaves = await department('Άδειες');
  final biochemistry = await department('Βιοχημικό');
  // 2700: κοινό τηλέφωνο του Βιοχημικού — τρίτο τμήμα στις μετακινήσεις.
  await db.insert('phones', {'number': '2700', 'department_id': biochemistry});
  final treasury = await department('Χρηματικό');
  await db.insert('phones', {'number': '2858', 'department_id': treasury});
  // 5067: κοινόχρηστος εξοπλισμός του Χρηματικού.
  await db.insert('equipment', {
    'code_equipment': '5067',
    'department_id': treasury,
    'is_deleted': 0,
  });
  final koika = await db.insert('users', {
    'first_name': 'Βασιλική',
    'last_name': 'Κόικα',
    'department_id': leaves,
    'is_deleted': 0,
  });
  final personal = await db.insert('phones', {'number': '2519'});
  await db.insert('user_phones', {'user_id': koika, 'phone_id': personal});
  // 3248: προσωπικός εξοπλισμός της Πλακογιάννη, σε άλλο τμήμα.
  final biomedical = await department('Βιοϊατρική');
  final plakogianni = await db.insert('users', {
    'first_name': 'Ελένη',
    'last_name': 'Πλακογιάννη',
    'department_id': biomedical,
    'is_deleted': 0,
  });
  final equipment = await db.insert('equipment', {
    'code_equipment': '3248',
    'is_deleted': 0,
  });
  await db.insert('user_equipment', {
    'user_id': plakogianni,
    'equipment_id': equipment,
  });
  LookupService.instance.resetForReload();
  await LookupService.instance.loadFromDatabase();
  final container = ProviderContainer(
    overrides: callLoggerTestProviderOverrides(),
  );
  await container.read(lookupServiceProvider.future);
  return (container: container, koika: koika);
}

/// «Ακύρωση» — για όσους δεν κλείνουν με κλικ έξω.
Future<void> _tapCancel(WidgetTester tester) =>
    tester.tap(find.widgetWithText(TextButton, 'Ακύρωση'));

/// Τρέχει το «+», περιμένει τον διάλογο, του απαντά με [answer], και
/// επιστρέφει το μήνυμα της καταχώρησης.
Future<String?> _associateAndAnswer(
  WidgetTester tester,
  _Seeded seeded, {
  required Future<void> Function(WidgetTester) answer,
  bool updatePrimaryDepartment = false,
}) async {
  late BuildContext screen;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: seeded.container,
      child: MaterialApp(
        home: Builder(
          builder: (context) {
            screen = context;
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    ),
  );

  late Future<String?> pending;
  await tester.runAsync(() async {
    pending = seeded.container
        .read(callSmartEntityProvider.notifier)
        .associateCurrentIfNeeded(
          updatePrimaryDepartment: updatePrimaryDepartment,
          context: screen,
        );
    for (var i = 0; i < 100; i++) {
      await tester.pump();
      if (find.byType(Dialog).evaluate().isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  });
  expect(find.byType(Dialog), findsOneWidget, reason: 'ο διάλογος άνοιξε');

  await answer(tester);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));

  String? message;
  await tester.runAsync(() async {
    message = await pending;
  });
  return message;
}

Future<List<Object?>> _equipmentOf(int userId) async {
  final db = await DatabaseHelper.instance.database;
  final rows = await db.rawQuery(
    'SELECT e.code_equipment FROM user_equipment ue '
    'JOIN equipment e ON e.id = ue.equipment_id WHERE ue.user_id = ?',
    [userId],
  );
  return rows.map((r) => r['code_equipment']).toList();
}

void main() {
  registerCallLoggerIsolatedDatabaseHooks();

  testWidgets('«Ακύρωση» στη σύγκρουση τηλεφώνου: ούτε ο εξοπλισμός γράφεται', (
    tester,
  ) async {
    final seeded = (await tester.runAsync(_seed))!;
    final notifier = seeded.container.read(callSmartEntityProvider.notifier);
    final lookup = LookupService.instance;
    notifier.updatePhone('2858');
    notifier.checkContent(phoneText: '2858');
    notifier.setCaller(lookup.findUserById(seeded.koika));
    notifier.checkContent(equipmentText: '3000');

    final message = await _associateAndAnswer(
      tester,
      seeded,
      answer: _tapCancel,
    );

    expect(message, isNull);
    await tester.runAsync(() async {
      expect(await _equipmentOf(seeded.koika), isEmpty);
      final db = await DatabaseHelper.instance.database;
      expect(await db.query('tasks'), isEmpty);
      expect(
        await db.query('equipment', where: "code_equipment = '3000'"),
        isEmpty,
        reason: 'Ο νέος εξοπλισμός δεν δημιουργείται καν',
      );
    });
    seeded.container.dispose();
  });

  testWidgets(
    '«Ακύρωση» στο «τι απογίνονται όσα κουβαλά»: τίποτα δεν γράφεται',
    (tester) async {
      final seeded = (await tester.runAsync(_seed))!;
      final notifier = seeded.container.read(callSmartEntityProvider.notifier);
      final lookup = LookupService.instance;
      notifier.setCaller(lookup.findUserById(seeded.koika));
      notifier.selectDepartment(lookup.findDepartmentByName('Βιοχημικό')!);
      notifier.checkContent(equipmentText: '3000');

      final message = await _associateAndAnswer(
        tester,
        seeded,
        answer: _tapCancel,
        updatePrimaryDepartment: true,
      );

      expect(message, isNull);
      await tester.runAsync(() async {
        expect(await _equipmentOf(seeded.koika), isEmpty);
        final db = await DatabaseHelper.instance.database;
        final department = (await db.rawQuery(
          'SELECT d.name FROM users u JOIN departments d '
          'ON d.id = u.department_id WHERE u.id = ?',
          [seeded.koika],
        )).single['name'];
        expect(department, 'Άδειες');
        expect(await db.query('tasks'), isEmpty);
      });
      seeded.container.dispose();
    },
  );

  testWidgets(
    '«Μένει στο τμήμα»: ο υπάλληλος μετακινείται, το τηλέφωνό του μένει πίσω',
    (tester) async {
      final seeded = (await tester.runAsync(_seed))!;
      final notifier = seeded.container.read(callSmartEntityProvider.notifier);
      final lookup = LookupService.instance;
      notifier.setCaller(lookup.findUserById(seeded.koika));
      notifier.selectDepartment(lookup.findDepartmentByName('Βιοχημικό')!);
      notifier.checkContent(equipmentText: '3000');

      final message = await _associateAndAnswer(
        tester,
        seeded,
        answer: (tester) => tester.tap(find.textContaining('Μένει στο')),
        updatePrimaryDepartment: true,
      );

      expect(message, contains('3000'));
      expect(message, contains('Αλλαγή τμήματος'));
      await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        Future<Object?> departmentOf(String sql, List<Object?> args) async =>
            (await db.rawQuery(sql, args)).single['name'];
        expect(
          await departmentOf(
            'SELECT d.name FROM users u JOIN departments d '
            'ON d.id = u.department_id WHERE u.id = ?',
            [seeded.koika],
          ),
          'Βιοχημικό',
        );
        expect(
          await departmentOf(
            'SELECT d.name FROM phones p JOIN departments d '
            "ON d.id = p.department_id WHERE p.number = '2519'",
            [],
          ),
          'Άδειες',
          reason: 'Μένει κοινόχρηστο του τμήματος που αφήνει',
        );
        expect(
          await db.rawQuery(
            'SELECT 1 FROM user_phones up JOIN phones p ON p.id = up.phone_id '
            "WHERE up.user_id = ? AND p.number = '2519'",
            [seeded.koika],
          ),
          isEmpty,
        );
        expect(await _equipmentOf(seeded.koika), ['3000']);
      });
      seeded.container.dispose();
    },
  );

  group('νέος καλών σε νέο τμήμα, με κοινό τηλέφωνο άλλου τμήματος', () {
    void fillNewCaller(_Seeded seeded) {
      final notifier = seeded.container.read(callSmartEntityProvider.notifier);
      notifier.updatePhone('2858');
      notifier.checkContent(phoneText: '2858');
      notifier.updateDepartmentText('Νέο Τμήμα');
      notifier.checkContent(departmentText: 'Νέο Τμήμα');
      notifier.updateCallerDisplayText('Νέα Υπάλληλος');
      notifier.checkContent(callerText: 'Νέα Υπάλληλος');
    }

    testWidgets('«Ακύρωση»: ούτε υπάλληλος ούτε τμήμα δημιουργούνται', (
      tester,
    ) async {
      final seeded = (await tester.runAsync(_seed))!;
      fillNewCaller(seeded);
      expect(
        seeded.container.read(callSmartEntityProvider).needsNewCallerCreation,
        isTrue,
      );

      final message = await _associateAndAnswer(
        tester,
        seeded,
        answer: _tapCancel,
      );

      expect(message, isNull);
      await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        expect(await db.query('users', where: "first_name = 'Νέα'"), isEmpty);
        expect(
          await db.query('departments', where: "name = 'Νέο Τμήμα'"),
          isEmpty,
          reason: 'Το τμήμα δημιουργείται μόνο αφού απαντηθεί η ερώτηση',
        );
        expect(await db.query('tasks'), isEmpty);
      });
      seeded.container.dispose();
    });

    testWidgets('«μεταφορά στο τμήμα του» φέρνει το τηλέφωνο στο νέο τμήμα', (
      tester,
    ) async {
      final seeded = (await tester.runAsync(_seed))!;
      fillNewCaller(seeded);

      final message = await _associateAndAnswer(
        tester,
        seeded,
        answer: (tester) async {
          final options = find.descendant(
            of: find.byType(Dialog),
            matching: find.byWidgetPredicate((w) => w is RadioListTile),
          );
          expect(
            options,
            findsNWidgets(2),
            reason: 'Παραμονή ΚΑΙ μεταφορά, παρότι το τμήμα δεν υπάρχει ακόμη',
          );
          await tester.tap(options.last);
          await tester.pump();
          await tester.tap(find.text('Επιβεβαίωση'));
        },
      );

      expect(message, isNotNull);
      await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        final department = (await db.query(
          'departments',
          where: "name = 'Νέο Τμήμα'",
        )).single;
        final phone = (await db.query(
          'phones',
          where: "number = '2858'",
        )).single;
        expect(phone['department_id'], department['id']);
        final user = (await db.query(
          'users',
          where: "first_name = 'Νέα' OR last_name = 'Νέα'",
        )).single;
        final linked = await db.query(
          'user_phones',
          where: 'user_id = ? AND phone_id = ?',
          whereArgs: [user['id'], phone['id']],
        );
        expect(linked, hasLength(1));
      });
      seeded.container.dispose();
    });

    testWidgets('«μένει στο τμήμα του»: το μήνυμα δεν λέει ότι συνδέθηκε', (
      tester,
    ) async {
      final seeded = (await tester.runAsync(_seed))!;
      fillNewCaller(seeded);

      final message = await _associateAndAnswer(
        tester,
        seeded,
        answer: (tester) async {
          final options = find.descendant(
            of: find.byType(Dialog),
            matching: find.byWidgetPredicate((w) => w is RadioListTile),
          );
          await tester.tap(options.first);
          await tester.pump();
          await tester.tap(find.text('Επιβεβαίωση'));
        },
      );

      expect(message, contains('Δημιουργήθηκε νέος υπάλληλος'));
      expect(
        message,
        isNot(contains('2858')),
        reason: 'Το τηλέφωνο έμεινε στο Χρηματικό — το μήνυμα λέει ό,τι έγινε',
      );
      await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        final user = (await db.query(
          'users',
          where: "first_name = 'Νέα' OR last_name = 'Νέα'",
        )).single;
        expect(
          await db.query(
            'user_phones',
            where: 'user_id = ?',
            whereArgs: [user['id']],
          ),
          isEmpty,
        );
        final task = (await db.query('tasks')).single;
        expect(task['description'] as String, isNot(contains('2858')));
      });
      seeded.container.dispose();
    });
  });

  testWidgets(
    '«Ναι, μεταφορά»: ο εξοπλισμός φεύγει από το άλλο τμήμα και πάει στον νέο καλούντα',
    (tester) async {
      final seeded = (await tester.runAsync(_seed))!;
      final notifier = seeded.container.read(callSmartEntityProvider.notifier);
      final lookup = LookupService.instance;
      notifier.updateCallerDisplayText('Νέα Υπάλληλος');
      notifier.checkContent(callerText: 'Νέα Υπάλληλος');
      notifier.selectDepartment(lookup.findDepartmentByName('Άδειες')!);
      notifier.checkContent(equipmentText: '3248');

      final message = await _associateAndAnswer(
        tester,
        seeded,
        answer: (tester) async {
          expect(find.textContaining('Πλακογιάννη'), findsOneWidget);
          await tester.tap(find.text('Ναι, Μεταφορά'));
        },
      );

      expect(message, contains('3248'));
      await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        final newUser = (await db.query(
          'users',
          where: "first_name = 'Νέα' OR last_name = 'Νέα'",
        )).single;
        final owners = await db.rawQuery(
          'SELECT ue.user_id FROM user_equipment ue '
          'JOIN equipment e ON e.id = ue.equipment_id '
          "WHERE e.code_equipment = '3248'",
        );
        expect(owners.map((r) => r['user_id']), [
          newUser['id'],
        ], reason: 'Μεταφορά, όχι μοιρασιά ανάμεσα σε δύο τμήματα');
      });
      seeded.container.dispose();
    },
  );

  testWidgets('νέος καλών στο Χρηματικό: το κοινό 2858 και ο κοινόχρηστος '
      '5067 μένουν μόνο του τμήματος', (tester) async {
    final seeded = (await tester.runAsync(_seed))!;
    final notifier = seeded.container.read(callSmartEntityProvider.notifier);
    final lookup = LookupService.instance;
    notifier.updateCallerDisplayText('Νέα Υπάλληλος');
    notifier.checkContent(callerText: 'Νέα Υπάλληλος');
    notifier.selectDepartment(lookup.findDepartmentByName('Χρηματικό')!);
    notifier.updatePhone('2858');
    notifier.checkContent(phoneText: '2858');
    notifier.checkContent(equipmentText: '5067');

    String? message;
    await tester.runAsync(() async {
      message = await notifier.associateCurrentIfNeeded();
    });

    expect(message, contains('Δημιουργήθηκε νέος υπάλληλος'));
    await tester.runAsync(() async {
      final db = await DatabaseHelper.instance.database;
      final user = (await db.query(
        'users',
        where: "first_name = 'Νέα' OR last_name = 'Νέα'",
      )).single;
      expect(
        await db.query(
          'user_phones',
          where: 'user_id = ?',
          whereArgs: [user['id']],
        ),
        isEmpty,
        reason: 'Το 2858 είναι ήδη δικό της μέσω του τμήματος',
      );
      expect(await _equipmentOf(user['id']! as int), isEmpty);
      final treasury = lookup.findDepartmentByName('Χρηματικό')!.id;
      expect(
        (await db.query(
          'phones',
          where: "number = '2858'",
        )).single['department_id'],
        treasury,
      );
      expect(
        (await db.query(
          'equipment',
          where: "code_equipment = '5067'",
        )).single['department_id'],
        treasury,
      );
    });
    seeded.container.dispose();
  });

  testWidgets('μετακίνηση στο Χρηματικό με «+»: το κοινό 2858 και ο '
      'κοινόχρηστος 5067 μένουν μόνο του τμήματος', (tester) async {
    final seeded = (await tester.runAsync(_seed))!;
    final notifier = seeded.container.read(callSmartEntityProvider.notifier);
    final lookup = LookupService.instance;
    notifier.setCaller(lookup.findUserById(seeded.koika));
    notifier.selectDepartment(lookup.findDepartmentByName('Χρηματικό')!);
    notifier.updatePhone('2858');
    notifier.checkContent(phoneText: '2858');
    notifier.checkContent(equipmentText: '5067');

    await _associateAndAnswer(
      tester,
      seeded,
      answer: (tester) async {
        await tester.tap(find.textContaining('Μένει στο'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 500)),
        );
        await tester.pump();
        expect(
          find.text('Σύγκρουση τοποθεσίας τηλεφώνου'),
          findsNothing,
          reason: 'Το 2858 είναι κοινό του τμήματος όπου πηγαίνει',
        );
      },
      updatePrimaryDepartment: true,
    );

    await tester.runAsync(() async {
      final db = await DatabaseHelper.instance.database;
      final treasury = lookup.findDepartmentByName('Χρηματικό')!.id;
      expect(
        (await db.query(
          'users',
          where: 'id = ?',
          whereArgs: [seeded.koika],
        )).single['department_id'],
        treasury,
        reason: 'Η μετακίνηση έγινε',
      );
      expect(
        await db.rawQuery(
          'SELECT 1 FROM user_phones up JOIN phones p ON p.id = up.phone_id '
          "WHERE up.user_id = ? AND p.number = '2858'",
          [seeded.koika],
        ),
        isEmpty,
        reason: 'Το 2858 το έχει ήδη μέσω του νέου της τμήματος',
      );
      expect(await _equipmentOf(seeded.koika), isEmpty);
    });
    expect(
      seeded.container.read(callSmartEntityProvider).conflicts,
      isEmpty,
      reason: 'Μετά το «+» η φόρμα δεν κρατά μπαγιάτικα κόκκινα «!»',
    );
    seeded.container.dispose();
  });

  testWidgets('μετακίνηση στο Χρηματικό με τηλέφωνο τρίτου τμήματος: η '
      'ερώτηση και η μεταφορά λογαριάζουν το Χρηματικό', (tester) async {
    final seeded = (await tester.runAsync(_seed))!;
    final notifier = seeded.container.read(callSmartEntityProvider.notifier);
    final lookup = LookupService.instance;
    notifier.updatePhone('2700');
    notifier.checkContent(phoneText: '2700');
    notifier.setCaller(lookup.findUserById(seeded.koika));
    notifier.selectDepartment(lookup.findDepartmentByName('Χρηματικό')!);
    expect(
      seeded.container.read(callSmartEntityProvider).selectedCaller?.id,
      seeded.koika,
    );

    await _associateAndAnswer(
      tester,
      seeded,
      answer: (tester) async {
        // «Μένει στο τμήμα»: το 2519 αποδεσμεύεται — και αυτό δεν πρέπει
        // να σβήσει το 2700 που συνδέεται στο ίδιο «+».
        await tester.tap(find.textContaining('Μένει στο'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 500)),
        );
        await tester.pump();
        expect(
          find.textContaining('Το τμήμα του υπαλλήλου είναι «Χρηματικό»'),
          findsOneWidget,
          reason: 'Η ερώτηση λέει το τμήμα όπου πηγαίνει, όχι τις Άδειες',
        );
        final options = find.descendant(
          of: find.byType(Dialog),
          matching: find.byWidgetPredicate((w) => w is RadioListTile),
        );
        await tester.tap(options.last);
        await tester.pump();
        await tester.tap(find.text('Επιβεβαίωση'));
      },
      updatePrimaryDepartment: true,
    );

    await tester.runAsync(() async {
      final db = await DatabaseHelper.instance.database;
      final treasury = lookup.findDepartmentByName('Χρηματικό')!.id;
      final phone = (await db.query('phones', where: "number = '2700'")).single;
      expect(
        phone['department_id'],
        treasury,
        reason: 'Η μεταφορά πάει στο τμήμα όπου πηγαίνει, όχι στις Άδειες',
      );
      expect(
        await db.query(
          'user_phones',
          where: 'user_id = ? AND phone_id = ?',
          whereArgs: [seeded.koika, phone['id']],
        ),
        hasLength(1),
      );
      expect(
        await db.rawQuery(
          'SELECT 1 FROM user_phones up JOIN phones p ON p.id = up.phone_id '
          "WHERE up.user_id = ? AND p.number = '2519'",
          [seeded.koika],
        ),
        isEmpty,
        reason: 'Το 2519 έμεινε στις Άδειες',
      );
    });
    seeded.container.dispose();
  });

  testWidgets(
    'αναίρεση νέου καλούντα που πήρε μηχάνημα άλλου τμήματος: το μηχάνημα '
    'γυρίζει στον προηγούμενο κάτοχό του',
    (tester) async {
      final seeded = (await tester.runAsync(_seed))!;
      final notifier = seeded.container.read(callSmartEntityProvider.notifier);
      notifier.updateDepartmentText('Τμήμα Αναίρεσης');
      notifier.checkContent(departmentText: 'Τμήμα Αναίρεσης');
      notifier.updateCallerDisplayText('Νίκος Δοκιμαστικός');
      notifier.checkContent(callerText: 'Νίκος Δοκιμαστικός');
      notifier.checkContent(equipmentText: '3248');

      final message = await _associateAndAnswer(
        tester,
        seeded,
        answer: (tester) =>
            tester.tap(find.widgetWithText(FilledButton, 'Ναι, Μεταφορά')),
      );
      expect(message, isNotNull, reason: 'η καταχώρηση έγινε');

      await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        Future<List<Object?>> ownersOf3248() async => (await db.rawQuery(
          'SELECT u.last_name FROM user_equipment ue '
          'JOIN users u ON u.id = ue.user_id '
          'JOIN equipment e ON e.id = ue.equipment_id '
          "WHERE e.code_equipment = '3248' AND u.is_deleted = 0",
        )).map((r) => r['last_name']).toList();
        expect(await ownersOf3248(), ['Δοκιμαστικός'], reason: 'μεταφέρθηκε');

        final summary = await notifier.undoLastQuickAdd();

        expect(
          summary,
          contains('3248'),
          reason: 'το μήνυμα λέει την επιστροφή',
        );
        expect(await ownersOf3248(), [
          'Πλακογιάννη',
        ], reason: 'η αναίρεση επαναφέρει ό,τι μετακίνησε');
      });
      seeded.container.dispose();
    },
  );
}
