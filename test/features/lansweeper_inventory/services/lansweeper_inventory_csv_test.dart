// Η ανάγνωση του CSV της αναφοράς εξοπλισμού του Lansweeper.
//
//   flutter test test/features/lansweeper_inventory/services/lansweeper_inventory_csv_test.dart

import 'package:call_logger/features/lansweeper_inventory/services/lansweeper_inventory_csv.dart';
import 'package:flutter_test/flutter_test.dart';

/// Οι τίτλοι όπως τους εξάγει η αναφορά του νοσοκομείου, με το `;` στο τέλος.
const String _header =
    '"Αριθμός AssetID";"Σύνδεσμος";"Όνομα";"Τύπος";"Διεύθυνση IP";'
    '"Διεύθυνση MAC";"Κατασκευαστής";"Μοντέλο";"Σειριακός αριθμός";'
    '"Λειτουργικό σύστημα";"Τομέας";"Τοποθεσία IP";"Κατάσταση";"Περιγραφή";'
    '"Πρώτη καταγραφή";"Τελευταία επιτυχής σάρωση";';

String _row(String id, String name, String ip, {String description = ''}) =>
    '"$id";"http://lansweeper.test/asset.aspx?AssetID=$id";"$name";"Windows";'
    '"$ip";"";"Dell Inc.";"Vostro";"";"Win 11";"GNK";"Undefined";"Active";'
    '"$description";"11/10/2024 10:58:20";"07/12/2026 14:48:20"';

void main() {
  test('διαβάζει τις συσκευές με όλες τις στήλες, παρά το BOM', () {
    final result = parseLansweeperInventoryCsv(
      '﻿$_header\r\n${_row('290', 'PC3438', '10.10.223.24')}\r\n',
    );
    expect(result.isFailure, isFalse);
    final asset = result.assets.single;
    expect(asset.assetId, 290);
    expect(asset.name, 'PC3438');
    expect(asset.ip, '10.10.223.24');
    expect(asset.model, 'Vostro');
    expect(asset.status, 'Active');
    expect(asset.lastScan, '07/12/2026 14:48:20');
  });

  test('περιγραφή σε πολλές γραμμές και με εισαγωγικά μένει ένα πεδίο', () {
    final result = parseLansweeperInventoryCsv(
      '$_header\r\n'
      '${_row('7', 'PC3569', '10.10.201.12', description: 'Γραμμή 1\r\nΓραμμή 2 με ""εισαγωγικά""; και ερωτηματικό')}\r\n'
      '${_row('10', 'PC5004', '10.10.201.20')}\r\n',
    );
    expect(result.assets.map((a) => a.assetId), [7, 10]);
    expect(
      result.assets.first.description,
      'Γραμμή 1\r\nΓραμμή 2 με "εισαγωγικά"; και ερωτηματικό',
    );
  });

  test('ο αριθμός διαβάζεται από τον σύνδεσμο όταν λείπει η στήλη του', () {
    final result = parseLansweeperInventoryCsv(
      '"Σύνδεσμος";"Όνομα";"Διεύθυνση IP";"AssetID"\n'
      '"http://x/asset.aspx?AssetID=603";"SWT3529";"10.10.32.11";""\n',
    );
    expect(result.assets.single.assetId, 603);
  });

  test('γραμμή χωρίς αριθμό ή με αριθμό που επαναλαμβάνεται μετριέται', () {
    final result = parseLansweeperInventoryCsv(
      '$_header\n'
      '${_row('5', 'PC1', '1.1.1.1')}\n'
      '${_row('5', 'PC1-ΞΑΝΑ', '1.1.1.2')}\n'
      '"";"";"ΧΩΡΙΣ";"";"";"";"";"";"";"";"";"";"";"";"";""\n',
    );
    expect(result.assets.single.name, 'PC1');
    expect(result.skippedRows, 2);
  });

  test('αρχείο χωρίς τη στήλη IP απορρίπτεται με εξήγηση', () {
    final result = parseLansweeperInventoryCsv(
      '"Αριθμός AssetID";"Όνομα"\n"1";"PC1"\n',
    );
    expect(result.isFailure, isTrue);
    expect(result.error, contains('«Διεύθυνση IP»'));
    expect(result.assets, isEmpty);
  });

  test('κενό αρχείο απορρίπτεται', () {
    expect(parseLansweeperInventoryCsv('﻿  \r\n').isFailure, isTrue);
  });
}
