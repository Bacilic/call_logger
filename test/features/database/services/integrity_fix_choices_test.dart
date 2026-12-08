// Έλεγχος ακεραιότητας, «Ορφανό τηλέφωνο»: πού επιτρέπεται να δοθεί.
//
// Ένα τετραψήφιο εσωτερικό του κέντρου μας δεν προσφέρεται σε εταιρεία ή
// εξωτερική μονάδα — ούτε ως τηλέφωνο του τμήματος, ούτε ως προσωπικό
// τηλέφωνο υπαλλήλου τους. Ένας εξωτερικός αριθμός πηγαίνει παντού.
//
// Ολόκληρο αρχείο (από ρίζα έργου):
//   flutter test test/features/database/services/integrity_fix_choices_test.dart

import 'dart:io';

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/utils/search_text_normalizer.dart';
import 'package:call_logger/features/database/models/database_integrity_finding.dart';
import 'package:call_logger/features/database/services/integrity_fix_choices.dart';
import 'package:call_logger/features/directory/models/department_kind.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../test_setup.dart';

void main() {
  late Database db;

  setUpAll(() async {
    initSqfliteFfiForTests();
    final dir = await Directory.systemTemp.createTemp('integrity_choices_');
    await DatabaseHelper.bindTestDatabaseFile('${dir.path}/choices.db');
    db = await DatabaseHelper.instance.database;
  });

  setUp(() async {
    await seedIsolatedTestDatabase();
  });

  tearDownAll(() async {
    await releaseCallLoggerTestDatabase();
  });

  Future<int> insertDepartment(String name, DepartmentKind kind) {
    return db.insert('departments', {
      'name': name,
      'name_key': SearchTextNormalizer.normalizeForSearch(name),
      'kind': kind.dbValue,
      'is_deleted': 0,
    });
  }

  Future<void> insertUser(String first, String last, int? departmentId) {
    return db.insert('users', {
      'first_name': first,
      'last_name': last,
      'department_id': departmentId,
      'is_deleted': 0,
    });
  }

  Future<IntegrityFixChoices> choicesForOrphan(String number) async {
    final phoneId = await db.insert('phones', {'number': number});
    return loadIntegrityFixChoices(
      IntegrityCheckType.orphanPhone,
      affectedId: phoneId,
    );
  }

  Future<void> seedCatalog() async {
    final tep = await insertDepartment(
      'Γραμματεία ΤΕΠ',
      DepartmentKind.hospital,
    );
    final dataMed = await insertDepartment('DataMed', DepartmentKind.company);
    final ky = await insertDepartment(
      'Κέντρο Υγείας Αγίου Νικολάου',
      DepartmentKind.externalUnit,
    );
    await insertUser('Βαρβάρα', 'Ζαχαρίου', tep);
    await insertUser('Αντώνης', 'Δαμωράκης', dataMed);
    await insertUser('Ελένη', 'Μαρκάκη', ky);
    await insertUser('Νίκος', 'Παππάς', null);
  }

  test(
    'ορφανό 2534: μόνο τμήματα του νοσοκομείου και οι άνθρωποί τους',
    () async {
      await seedCatalog();

      final choices = await choicesForOrphan('2534');

      final departments = choices.departments.map((d) => d['name']).toSet();
      expect(departments, contains('Γραμματεία ΤΕΠ'));
      expect(departments, isNot(contains('DataMed')));
      expect(departments, isNot(contains('Κέντρο Υγείας Αγίου Νικολάου')));

      final users = choices.users.map((u) => u['last_name']).toSet();
      expect(
        users,
        containsAll(['Ζαχαρίου', 'Παππάς']),
        reason: 'υπάλληλος χωρίς τμήμα δεν είναι εκτός νοσοκομείου',
      );
      expect(users, isNot(contains('Δαμωράκης')));
      expect(users, isNot(contains('Μαρκάκη')));
    },
  );

  test('ορφανός εξωτερικός αριθμός: προσφέρονται όλοι', () async {
    await seedCatalog();

    final choices = await choicesForOrphan('2108056700');

    expect(
      choices.departments.map((d) => d['name']),
      containsAll(['DataMed', 'Κέντρο Υγείας Αγίου Νικολάου']),
    );
    expect(
      choices.users.map((u) => u['last_name']),
      containsAll(['Δαμωράκης', 'Μαρκάκη']),
    );
  });
}
