import 'dart:io';

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/department_repository.dart';
import 'package:call_logger/core/utils/search_text_normalizer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_setup.dart';

void main() {
  group('DirectoryRepository.getOrCreateDepartmentIdByName', () {
    late DepartmentRepository repo;

    setUpAll(() async {
      initSqfliteFfiForTests();
      final dir = await Directory.systemTemp.createTemp('dept_name_key_test_');
      await DatabaseHelper.bindTestDatabaseFile('${dir.path}/dept_name_key.db');
      await DatabaseHelper.instance.database;
    });

    setUp(() async {
      await seedIsolatedTestDatabase();
      final db = await DatabaseHelper.instance.database;
      await db.delete('departments');
      repo = DepartmentRepository(db);
    });

    tearDownAll(() async {
      await releaseCallLoggerTestDatabase();
    });

    test(
      'reuses existing department when only final sigma differs (ς vs σ)',
      () async {
        const typedName = 'Τμήμα Πληροφορικής';
        const uppercaseName = 'ΤΜΗΜΑ ΠΛΗΡΟΦΟΡΙΚΗΣ';

        final firstId = await repo.getOrCreateDepartmentIdByName(
          typedName,
          recordAudit: false,
        );
        final secondId = await repo.getOrCreateDepartmentIdByName(
          uppercaseName,
          recordAudit: false,
        );

        expect(firstId, isNotNull);
        expect(secondId, equals(firstId));

        final db = await DatabaseHelper.instance.database;
        final rows = await db.query('departments');
        expect(rows, hasLength(1));
        expect(
          rows.single['name_key'],
          SearchTextNormalizer.normalizeForSearch(typedName),
        );
      },
    );
  });
}
