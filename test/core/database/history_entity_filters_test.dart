// Το Ιστορικό φιλτράρει σε τμήμα, καλούντα και εξοπλισμό — όπως τα Στατιστικά.
//
// Χωρίς αυτά, το «Προβολή όλων» των Στατιστικών δεν έχει πού να ακουμπήσει τα
// φίλτρα του Πίνακα Ελέγχου και τα πετάει: ο χρήστης κοιτάζει ένα τμήμα, πατά
// «Προβολή όλων» και βλέπει ολόκληρο το νοσοκομείο.
//
// Ο μετρητής «Χ από Υ» μετρά με τα ΙΔΙΑ κριτήρια — αλλιώς λέει «12 από 340»
// ενώ το φίλτρο περιορίζει σε 40.
//
//   flutter test test/core/database/history_entity_filters_test.dart

import 'dart:io';

import 'package:call_logger/core/database/calls_dashboard_repository.dart';
import 'package:call_logger/core/database/calls_repository.dart';
import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/features/calls/models/call_model.dart';
import 'package:call_logger/features/history/models/dashboard_filter_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

void main() {
  late CallsRepository repo;
  late Database db;

  setUpAll(() async {
    initSqfliteFfiForTests();
    await initializeDateFormatting('el');
    final dir = await Directory.systemTemp.createTemp(
      'history_entity_filters_',
    );
    await DatabaseHelper.bindTestDatabaseFile('${dir.path}/history_filters.db');
    db = await DatabaseHelper.instance.database;
  });

  setUp(() async {
    await seedIsolatedTestDatabase();
    await db.delete('audit_log');
    await db.delete('calls');
    resetTestOperator();
    repo = CallsRepository(db);
  });

  tearDown(resetTestOperator);

  tearDownAll(() async {
    await releaseCallLoggerTestDatabase();
  });

  /// Κλήσεις με ελεύθερο κείμενο — η συνηθισμένη παλιά εγγραφή, χωρίς σύνδεση
  /// με τον κατάλογο. Αν το φίλτρο δουλεύει εδώ, δουλεύει και στη σύνδεση.
  Future<void> seedCalls() async {
    await repo.insertCall(
      CallModel(
        callerText: 'Βαρβάρα Ψαρρά',
        phoneText: '2517',
        departmentText: 'Αιματολογικό',
        equipmentText: '5010',
        issue: 'Δεν ανοίγει',
        status: 'completed',
      ),
    );
    await repo.insertCall(
      CallModel(
        callerText: 'Γεωργία Παπαγεωργίου',
        phoneText: '2540',
        departmentText: 'Γραφείο Κίνησης',
        equipmentText: '3495',
        issue: 'Αργεί',
        status: 'completed',
      ),
    );
  }

  Future<List<String>> issuesWhere({
    String? department,
    String? userName,
    String? equipmentCode,
  }) async {
    final rows = await repo.getHistoryCalls(
      department: department,
      userName: userName,
      equipmentCode: equipmentCode,
    );
    return rows.map((r) => (r['issue'] as String?) ?? '').toList()..sort();
  }

  group('Φίλτρα οντότητας στο Ιστορικό', () {
    test('χωρίς φίλτρο επιστρέφονται όλες', () async {
      await seedCalls();
      expect(await issuesWhere(), ['Αργεί', 'Δεν ανοίγει']);
    });

    test('το τμήμα κρατά μόνο τις δικές του κλήσεις', () async {
      await seedCalls();
      expect(await issuesWhere(department: 'Αιματολογικό'), ['Δεν ανοίγει']);
    });

    test('ο καλών βρίσκεται από το όνομα που δείχνει η κλήση', () async {
      await seedCalls();
      expect(await issuesWhere(userName: 'Βαρβάρα Ψαρρά'), ['Δεν ανοίγει']);
    });

    test('ο καλών είναι φίλτρο προσώπου, όχι αναζήτηση κειμένου', () async {
      await seedCalls();

      // Μέρος ονόματος: η τιμή βγαίνει από κλειστή λίστα, οπότε δεν υπάρχει
      // «μισό όνομα» — το πεδίο προτείνει ολόκληρο τον άνθρωπο.
      expect(await issuesWhere(userName: 'Ψαρρά'), isEmpty);

      // Το τηλέφωνο ψάχνεται μέσα στη λίστα προτάσεων και φεύγει ως όνομα.
      expect(await issuesWhere(userName: '2540'), isEmpty);

      // Και το σοβαρό: λέξη που δεν είναι άνθρωπος δεν φιλτράρει ποτέ.
      expect(
        await issuesWhere(userName: 'Αιματολογικό'),
        isEmpty,
        reason:
            'Το τμήμα ζει στο ίδιο κείμενο αναζήτησης με τον καλούντα· αν το '
            'φίλτρο προσώπου το δεχόταν, θα έφερνε ξένες κλήσεις.',
      );
    });

    test('ο εξοπλισμός βρίσκεται και με μέρος του κωδικού', () async {
      await seedCalls();
      expect(await issuesWhere(equipmentCode: '5010'), ['Δεν ανοίγει']);
      expect(await issuesWhere(equipmentCode: '349'), ['Αργεί']);
    });

    // Η SQLite εξομοιώνει πεζά με κεφαλαία μόνο στα λατινικά: το «pc2500»
    // έβρισκε το «PC2500», το «εκτ-12» όμως όχι το «ΕΚΤ-12».
    test(
      'ο ελληνικός κωδικός βρίσκεται με πεζά, κεφαλαία και τόνους',
      () async {
        await repo.insertCall(
          CallModel(
            callerText: 'Άγνωστος',
            equipmentText: 'ΕΚΤ-12',
            issue: 'Μπλοκάρει',
            status: 'completed',
          ),
        );
        await repo.insertCall(
          CallModel(
            callerText: 'Άγνωστος',
            equipmentText: 'Ψυγείο-3',
            issue: 'Ζεσταίνεται',
            status: 'completed',
          ),
        );

        for (final typed in ['ΕΚΤ-12', 'εκτ-12', 'Εκτ-12', 'κτ-1']) {
          expect(await issuesWhere(equipmentCode: typed), [
            'Μπλοκάρει',
          ], reason: '«$typed»');
        }
        for (final typed in ['ψυγειο', 'ΨΥΓΕΙΟ', 'ψυγείο-3']) {
          expect(await issuesWhere(equipmentCode: typed), [
            'Ζεσταίνεται',
          ], reason: '«$typed»');
        }
        expect(await repo.getHistoryCallCount(equipmentCode: 'εκτ'), 1);
      },
    );

    test('τα σύμβολα του κωδικού ψάχνονται κατά λέξη', () async {
      await seedCalls();
      for (final typed in ['%', '_', '*', '?', '[', '50*']) {
        expect(
          await issuesWhere(equipmentCode: typed),
          isEmpty,
          reason: '«$typed» δεν είναι μπαλαντέρ',
        );
      }
    });

    test('δύο φίλτρα στενεύουν μαζί, δεν προσθέτουν', () async {
      await seedCalls();
      expect(
        await issuesWhere(department: 'Αιματολογικό', equipmentCode: '3495'),
        isEmpty,
        reason:
            'Τα φίλτρα ενώνονται με ΚΑΙ — αλλιώς ο χρήστης βλέπει κλήσεις που '
            'δεν ζήτησε.',
      );
    });

    test('ο μετρητής μετρά με τα ίδια κριτήρια', () async {
      await seedCalls();

      expect(await repo.getHistoryCallCount(), 2);
      expect(
        await repo.getHistoryCallCount(department: 'Αιματολογικό'),
        1,
        reason:
            'Ο μετρητής τροφοδοτεί το «Χ από Υ»· αν αγνοεί τα φίλτρα, το Υ '
            'μετρά άλλο σύνολο από αυτό που βλέπει ο χρήστης.',
      );
    });
  });

  // Το Ιστορικό, τα Στατιστικά και η λίστα της Αναφοράς Lansweeper ψάχνουν τις
  // ίδιες κλήσεις: ό,τι βρίσκει η μία πόρτα το βρίσκουν και οι άλλες.
  group('Αναζήτηση κλήσεων: κάθε λέξη χωριστά', () {
    setUp(() async {
      await repo.insertCall(
        CallModel(
          callerText: 'Βασίλης Δρόσος',
          departmentText: 'Φαρμακείο',
          equipmentText: '5010',
          issue: 'Ο εκτυπωτής δεν τυπώνει',
          status: 'completed',
        ),
      );
      await repo.insertCall(
        CallModel(
          callerText: 'Βασίλης Ράπτης',
          departmentText: 'Χρηματικό',
          issue: 'Αργεί το δίκτυο',
          status: 'completed',
        ),
      );
    });

    Future<Map<String, int>> countsFor(String keyword) async {
      final dashboard = CallsDashboardRepository(db);
      final filter = DashboardFilterModel(keyword: keyword);
      return {
        'Ιστορικό': (await repo.getHistoryCalls(keyword: keyword)).length,
        'Στατιστικά': (await dashboard.getDashboardStatistics(filter))
            .totalCalls,
        'Αναφορά': (await dashboard.getDashboardCalls(filter)).length,
      };
    }

    Map<String, int> all(int n) => {
      'Ιστορικό': n,
      'Στατιστικά': n,
      'Αναφορά': n,
    };

    for (final keyword in [
      'Βασίλης Δρόσος',
      'Δρόσος Βασίλης',
      'βα δρο',
      'εκτυπωτής δρόσος',
      '5010   ΦΑΡΜΑΚΕΙΟ',
    ]) {
      test('«$keyword» βρίσκει την κλήση του Δρόσου', () async {
        expect(await countsFor(keyword), all(1));
      });
    }

    test('τα σύμβολα αγνοούνται και στις δύο πλευρές', () async {
      await repo.insertCall(
        CallModel(
          callerText: 'Άγνωστος',
          equipmentText: 'ΕΚΤ-12',
          issue: 'Π.Χ. δεν ανοίγει το RIS-PACS',
          status: 'completed',
        ),
      );
      expect(await countsFor('ΕΚΤ12'), all(1));
      expect(await countsFor('πχ rispacs'), all(1));
      expect(await countsFor('ΕΚΤ-12'), all(1));
      expect(await countsFor('50-10'), all(1), reason: 'το 5010 του Δρόσου');
      expect(await countsFor('-'), all(1), reason: 'σκέτο σύμβολο, κατά λέξη');
    });

    test('μία λέξη βρίσκει όσες την έχουν', () async {
      expect(await countsFor('Βασίλης'), all(2));
    });

    test('αρκεί μία λέξη που λείπει για να μη βρεθεί τίποτα', () async {
      expect(await countsFor('Δρόσος δίκτυο'), all(0));
    });

    test('μόνο κενά: δεν φιλτράρει', () async {
      expect(await countsFor('   '), all(2));
    });
  });
}
