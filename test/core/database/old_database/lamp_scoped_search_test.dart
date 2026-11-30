import 'dart:io';

import 'package:call_logger/core/database/old_database/lamp_database_provider.dart';
import 'package:call_logger/core/database/old_database/old_database_schema.dart';
import 'package:call_logger/core/database/old_database/old_equipment_repository.dart';
import 'package:call_logger/features/lamp/controllers/lamp_search_query_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late String dbPath;
  late OldEquipmentRepository repository;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('lamp-scoped-search-');
    dbPath = p.join(tempDir.path, 'lamp.db');
    repository = OldEquipmentRepository();
  });

  tearDown(() async {
    await LampDatabaseProvider.instance.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> seedCategoryComputers() async {
    final db = await openDatabase(dbPath, singleInstance: false);
    try {
      await createOldDatabaseSchema(db);
      await db.insert('model', <String, Object?>{
        'model': 1,
        'model_name': 'Desktop PC',
        'category_name': 'Υπολογιστής',
      });
      await db.insert('model', <String, Object?>{
        'model': 2,
        'model_name': 'Laser Printer',
        'category_name': 'Εκτυπωτής',
      });
      await db.insert('equipment', <String, Object?>{
        'code': 100,
        'description': 'PC Γραφείου',
        'model': 1,
      });
      await db.insert('equipment', <String, Object?>{
        'code': 200,
        'description': 'Εκτυπωτής Α4',
        'model': 2,
      });
    } finally {
      await db.close();
    }
  }

  test('η αναζήτηση αγνοεί παύλες, τελείες και αποστρόφους', () async {
    final db = await openDatabase(dbPath, singleInstance: false);
    try {
      await createOldDatabaseSchema(db);
      await db.insert('equipment', <String, Object?>{
        'code': 300,
        'description': 'KEYB.COMPAQ',
        'serial_no': '8105761-6',
      });
      await db.insert('equipment', <String, Object?>{
        'code': 301,
        'description': 'Οθόνη',
        'serial_no': '81057617',
      });
    } finally {
      await db.close();
    }
    Future<int> global(String query) async => (await repository.globalSearch(
      dbPath,
      query,
      maxDisplay: 10,
    )).totalCount;

    expect(await global('81057616'), 1);
    expect(await global('8105761-6'), 1);
    expect(await global('keybcompaq'), 1);

    final parsed = LampSearchQueryParser.parse('σειριακός: 81057616');
    final scoped = await repository.globalSearch(
      dbPath,
      'σειριακός: 81057616',
      maxDisplay: 10,
      scopedTerms: parsed.scopedTerms,
      freeText: parsed.freeText,
    );
    expect(scoped.totalCount, 1);
  });

  test(
    'κατηγορια: υπολογιστης χωρίς στοχευμένους όρους επιστρέφει 0',
    () async {
      await seedCategoryComputers();

      final result = await repository.globalSearch(
        dbPath,
        'κατηγορια: υπολογιστης',
        maxDisplay: 10,
      );

      expect(result.totalCount, 0);
    },
  );

  test(
    'κατηγορια: υπολογιστης με στοχευμένους όρους επιστρέφει υπολογιστές',
    () async {
      await seedCategoryComputers();
      final parsed = LampSearchQueryParser.parse('κατηγορια: υπολογιστης');

      final result = await repository.globalSearch(
        dbPath,
        'κατηγορια: υπολογιστης',
        maxDisplay: 10,
        scopedTerms: parsed.scopedTerms,
        freeText: parsed.freeText,
      );

      expect(result.totalCount, 1);
      expect(result.rows.single['code'], 100);
      expect(result.rows.single['category_name'], 'Υπολογιστής');
    },
  );

  test('συνδυασμός στοχευμένου όρου και ελεύθερου κειμένου', () async {
    await seedCategoryComputers();
    final parsed = LampSearchQueryParser.parse(
      'κατηγορια:υπολογιστης γραφειου',
    );

    final result = await repository.globalSearch(
      dbPath,
      'κατηγορια:υπολογιστης γραφειου',
      maxDisplay: 10,
      scopedTerms: parsed.scopedTerms,
      freeText: parsed.freeText,
    );

    expect(result.totalCount, 1);
    expect(result.rows.single['code'], 100);
  });

  Future<void> seedOwnersForIdSearch() async {
    final db = await openDatabase(dbPath, singleInstance: false);
    try {
      await createOldDatabaseSchema(db);
      await db.insert('owners', <String, Object?>{
        'owner': 243,
        'last_name': 'Ψαρρά',
        'first_name': 'Βαρβάρα',
        'phones': '2534',
      });
      await db.insert('owners', <String, Object?>{
        'owner': 1243,
        'last_name': 'Παπαδόπουλος',
        'first_name': 'Νίκος',
        'phones': '25341',
      });
      await db.insert('equipment', <String, Object?>{
        'code': 100,
        'description': 'PC Γραφείου',
        'owner': 243,
      });
      await db.insert('equipment', <String, Object?>{
        'code': 200,
        'description': 'Εκτυπωτής Α4',
        'owner': 1243,
        'serial_no': '99243',
      });
    } finally {
      await db.close();
    }
  }

  test('καθολική «#243» — μόνο ο εξοπλισμός του υπαλλήλου 243', () async {
    await seedOwnersForIdSearch();

    final result = await repository.globalSearch(
      dbPath,
      '#243',
      maxDisplay: 10,
    );

    expect(result.totalCount, 1);
    expect(result.rows.single['code'], 100);
  });

  test('καθολική «243» χωρίς # — πιάνει και τον θόρυβο (substring)', () async {
    await seedOwnersForIdSearch();

    final result = await repository.globalSearch(dbPath, '243', maxDisplay: 10);

    expect(result.totalCount, 2);
  });

  test('στοχευμένο «υπαλληλος:#243» — ακριβές id, όχι το 1243', () async {
    await seedOwnersForIdSearch();
    final parsed = LampSearchQueryParser.parse('υπαλληλος:#243');

    final result = await repository.globalSearch(
      dbPath,
      'υπαλληλος:#243',
      maxDisplay: 10,
      scopedTerms: parsed.scopedTerms,
      freeText: parsed.freeText,
    );

    expect(result.totalCount, 1);
    expect(result.rows.single['code'], 100);
  });

  test('πεδίο Υπάλληλος «#243» — ακριβές id μέσω searchByFields', () async {
    await seedOwnersForIdSearch();

    final result = await repository.searchByFields(
      dbPath,
      const OldEquipmentSearchFilters(owner: '#243'),
      maxDisplay: 10,
    );

    expect(result.totalCount, 1);
    expect(result.rows.single['code'], 100);
  });

  test('πεδίο Τηλέφωνο «#2534» — ακριβής τιμή, όχι το 25341', () async {
    await seedOwnersForIdSearch();

    final exact = await repository.searchByFields(
      dbPath,
      const OldEquipmentSearchFilters(phone: '#2534'),
      maxDisplay: 10,
    );
    final loose = await repository.searchByFields(
      dbPath,
      const OldEquipmentSearchFilters(phone: '2534'),
      maxDisplay: 10,
    );

    expect(exact.totalCount, 1);
    expect(exact.rows.single['code'], 100);
    expect(loose.totalCount, 2);
  });

  test('καθολική «#αβγ» — άκυρο id δεν ταιριάζει τίποτα', () async {
    await seedOwnersForIdSearch();

    final result = await repository.globalSearch(
      dbPath,
      '#αβγ',
      maxDisplay: 10,
    );

    expect(result.totalCount, 0);
  });

  test(
    'απλό κείμενο χωρίς κλειδιά — ίδια συμπεριφορά με παλιά globalSearch',
    () async {
      await seedCategoryComputers();

      final legacy = await repository.globalSearch(
        dbPath,
        'γραφειου',
        maxDisplay: 10,
      );
      final parsed = LampSearchQueryParser.parse('γραφειου');
      final scoped = await repository.globalSearch(
        dbPath,
        'γραφειου',
        maxDisplay: 10,
        scopedTerms: parsed.scopedTerms,
        freeText: parsed.freeText,
      );

      expect(scoped.totalCount, legacy.totalCount);
      expect(
        scoped.rows.map((r) => r['code']).toList(),
        legacy.rows.map((r) => r['code']).toList(),
      );
    },
  );
}
