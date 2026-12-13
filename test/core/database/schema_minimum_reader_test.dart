// Η ένδειξη «ελάχιστη έκδοση σχήματος που διαβάζει σωστά τη βάση».
//
//   flutter test test/core/database/schema_minimum_reader_test.dart

import 'package:call_logger/core/database/schema_minimum_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

void main() {
  late Database db;

  setUp(() async {
    initSqfliteFfiForTests();
    db = await openDatabase(inMemoryDatabasePath, singleInstance: false);
    await db.execute(
      'CREATE TABLE app_settings (key TEXT PRIMARY KEY, value TEXT)',
    );
  });

  tearDown(() async => db.close());

  test('βάση χωρίς ένδειξη: καμία', () async {
    expect(await readMinimumReaderSchema(db), isNull);
  });

  test('η ένδειξη γράφεται και ξαναδιαβάζεται με τον λόγο της', () async {
    await raiseMinimumReaderSchema(
      db,
      version: 3,
      reason: 'τα κλειδιά API σφραγίστηκαν',
    );

    final floor = await readMinimumReaderSchema(db);
    expect(floor!.version, 3);
    expect(floor.reason, 'τα κλειδιά API σφραγίστηκαν');
  });

  test('η ένδειξη μόνο ανεβαίνει — παλαιότερη αλλαγή ισχύει ακόμη', () async {
    await raiseMinimumReaderSchema(db, version: 5, reason: 'αλλαγή της 5');
    await raiseMinimumReaderSchema(db, version: 3, reason: 'αλλαγή της 3');

    final floor = await readMinimumReaderSchema(db);
    expect(floor!.version, 5);
    expect(floor.reason, 'αλλαγή της 5');
  });

  test(
    'δύο αλλαγές στην ίδια έκδοση: λέγονται και οι δύο, μία φορά η καθεμία',
    () async {
      await raiseMinimumReaderSchema(db, version: 4, reason: 'πρώτη');
      await raiseMinimumReaderSchema(db, version: 4, reason: 'δεύτερη');
      await raiseMinimumReaderSchema(db, version: 4, reason: 'δεύτερη');

      final floor = await readMinimumReaderSchema(db);
      expect(floor!.reason, 'πρώτη · δεύτερη');
    },
  );

  test('αλλοιωμένη τιμή δεν ρίχνει τίποτα — λογαριάζεται ως καμία', () async {
    await db.insert('app_settings', {
      'key': kMinimumReaderSchemaSettingKey,
      'value': '{όχι json',
    });
    expect(await readMinimumReaderSchema(db), isNull);
  });

  test('βάση χωρίς πίνακα ρυθμίσεων: καμία ένδειξη, κανένα σφάλμα', () async {
    final bare = await openDatabase(
      inMemoryDatabasePath,
      singleInstance: false,
    );
    addTearDown(bare.close);
    expect(await readMinimumReaderSchema(bare), isNull);
  });

  group('εμπόδιο υποβάθμισης', () {
    const floor = MinimumReaderSchema(
      version: 3,
      reason: 'τα κλειδιά API σφραγίστηκαν',
    );

    test('εφαρμογή κάτω από την ένδειξη: εμπόδιο που λέει τι θα χαλούσε', () {
      final blocker = minimumReaderBlocker(floor, appSchemaVersion: 2);
      expect(blocker, contains('3'));
      expect(blocker, contains('τα κλειδιά API σφραγίστηκαν'));
    });

    test('εφαρμογή στην ένδειξη ή πάνω: κανένα εμπόδιο', () {
      expect(minimumReaderBlocker(floor, appSchemaVersion: 3), isNull);
      expect(minimumReaderBlocker(null, appSchemaVersion: 1), isNull);
    });
  });
}
