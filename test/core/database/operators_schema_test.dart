// Ο πίνακας των χρηστών της εφαρμογής (`operators`) και οι ιδιότητες που τον
// κάνουν ασφαλή για κοινόχρηστη βάση.
//
//   flutter test test/core/database/operators_schema_test.dart

import 'package:call_logger/core/database/database_v1_schema.dart';
import 'package:call_logger/core/database/operator_repository.dart';
import 'package:call_logger/core/models/operator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

void main() {
  group('Πίνακας χρηστών εφαρμογής', () {
    late Database db;

    setUp(() async {
      initSqfliteFfiForTests();
      db = await openDatabase(inMemoryDatabasePath, singleInstance: false);
      await applyDatabaseV1Schema(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('η νέα βάση γεννιέται χωρίς κανένα προφίλ', () async {
      // Η δημιουργία δεν ξέρει ποιος την τρέχει· ένα προφίλ εδώ θα έγραφε
      // λάθος όνομα στο Ιστορικό όλων.
      expect(await OperatorRepository(db).count(), 0);
    });

    test('ένας λογαριασμός Windows δεν μοιράζεται σε δύο προφίλ', () async {
      final repository = OperatorRepository(db);
      await repository.insert(
        Operator(
          displayName: 'Πρώτος',
          windowsAccount: 'vdrosos',
          createdAt: DateTime(2026, 8, 19),
        ),
      );

      await expectLater(
        repository.insert(
          Operator(
            displayName: 'Δεύτερος',
            windowsAccount: 'vdrosos',
            createdAt: DateTime(2026, 8, 19),
          ),
        ),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('τα προφίλ χωρίς λογαριασμό είναι όσα θέλει κανείς', () async {
      final repository = OperatorRepository(db);

      await repository.insert(
        Operator(displayName: 'Αυτόνομο Α', createdAt: DateTime(2026, 8, 19)),
      );
      await repository.insert(
        Operator(displayName: 'Αυτόνομο Β', createdAt: DateTime(2026, 8, 19)),
      );

      expect(await repository.count(), 2);
    });
  });
}
