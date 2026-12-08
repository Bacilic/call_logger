// Η εισαγωγή αρχείου αναφοράς: απόρριψη λάθος αρχείου, όχι διπλή εισαγωγή,
// σύγκριση με την προηγούμενη αναφορά.
//
//   flutter test test/features/lansweeper_inventory/services/lansweeper_inventory_importer_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/lansweeper_inventory_repository.dart';
import 'package:call_logger/features/lansweeper_inventory/services/lansweeper_inventory_importer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../test_setup.dart';

const String _header = '"Αριθμός AssetID";"Όνομα";"Διεύθυνση IP";"Κατάσταση"';

void main() {
  late Database db;
  late Directory files;
  late LansweeperInventoryImporter importer;

  setUpAll(() async {
    initSqfliteFfiForTests();
    final dir = await Directory.systemTemp.createTemp('lansweeper_importer_');
    await DatabaseHelper.bindTestDatabaseFile('${dir.path}/importer.db');
    db = await DatabaseHelper.instance.database;
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.closeConnection();
    DatabaseHelper.releaseTestDatabaseBinding();
  });

  setUp(() async {
    await db.delete('lansweeper_inventory_reports');
    await db.delete('lansweeper_inventory_assets');
    files = await Directory.systemTemp.createTemp('lansweeper_csv_');
    importer = LansweeperInventoryImporter(LansweeperInventoryRepository(db));
  });

  tearDown(() async {
    if (await files.exists()) await files.delete(recursive: true);
  });

  Future<String> writeCsv(String name, List<String> rows, DateTime when) async {
    final file = File(p.join(files.path, name));
    await file.writeAsBytes([
      0xEF, 0xBB, 0xBF, // BOM, όπως το εξάγει το Lansweeper.
      ...utf8.encode([_header, ...rows].join('\r\n')),
    ]);
    await file.setLastModified(when);
    return file.path;
  }

  test('πρώτη αναφορά: γράφεται, με ημερομηνία την ώρα του αρχείου, χωρίς '
      'σύγκριση', () async {
    final path = await writeCsv('first.csv', [
      '"290";"PC3438";"10.10.223.24";"Active"',
    ], DateTime(2026, 9, 7, 10));
    final outcome = await importer.importFile(path, importedBy: 'Δοκιμή');
    expect(outcome, isA<LansweeperImportDone>());
    final done = outcome as LansweeperImportDone;
    expect(done.report.exportedAt, DateTime(2026, 9, 7, 10));
    expect(done.report.importedBy, 'Δοκιμή');
    expect(done.comparison, isNull);
    // Το αρχείο δεν αγγίζεται· τη διαγραφή του την προτείνει η οθόνη.
    expect(File(path).existsSync(), isTrue);
  });

  test('το ίδιο αρχείο δεύτερη φορά δεν γράφεται', () async {
    final path = await writeCsv('same.csv', [
      '"290";"PC3438";"10.10.223.24";"Active"',
    ], DateTime(2026, 9, 7));
    await importer.importFile(path, importedBy: null);
    final again = await importer.importFile(path, importedBy: null);
    expect(again, isA<LansweeperImportDuplicate>());
    expect(await db.query('lansweeper_inventory_reports'), hasLength(1));
  });

  test('η επόμενη αναφορά συγκρίνεται με την προηγούμενη', () async {
    await importer.importFile(
      await writeCsv('sep.csv', [
        '"290";"PC3438";"10.10.223.24";"Active"',
        '"7";"PC3569";"10.10.201.12";"Active"',
      ], DateTime(2026, 9, 7)),
      importedBy: null,
    );
    final outcome = await importer.importFile(
      await writeCsv('dec.csv', [
        '"290";"PC3438";"10.10.223.99";"Active"',
        '"603";"SWT3529";"10.10.32.11";"Active"',
      ], DateTime(2026, 12, 8)),
      importedBy: null,
    );
    final comparison = (outcome as LansweeperImportDone).comparison!;
    expect(comparison.previous.exportedAt, DateTime(2026, 9, 7));
    expect(comparison.diff.added.map((a) => a.assetId), [603]);
    expect(comparison.diff.removed.map((a) => a.assetId), [7]);
    expect(comparison.diff.ipChanged.single.after.ip, '10.10.223.99');

    // Η ίδια σύγκριση ξαναβλέπεται αργότερα από τη λίστα των αναφορών.
    final later = await importer.compareWithPrevious(outcome.report.id);
    expect(later!.diff.added.map((a) => a.assetId), [603]);
  });

  test(
    'αρχείο που δεν είναι η αναφορά απορρίπτεται και δεν γράφεται',
    () async {
      final file = File(p.join(files.path, 'other.csv'));
      await file.writeAsString('"Όνομα";"Τηλέφωνο"\r\n"Κάποιος";"2345"');
      final outcome = await importer.importFile(file.path, importedBy: null);
      expect(outcome, isA<LansweeperImportInvalid>());
      expect(await db.query('lansweeper_inventory_reports'), isEmpty);
    },
  );
}
