// Οι ζωντανές υποδείξεις του Lansweeper κάτω από τα πεδία των φορμών
// εξοπλισμού και χάρτη.
//
//   flutter test test/features/lansweeper_inventory/services/lansweeper_inventory_hints_test.dart

import 'package:call_logger/features/lansweeper_inventory/models/lansweeper_inventory_asset.dart';
import 'package:call_logger/features/lansweeper_inventory/services/lansweeper_inventory_hints.dart';
import 'package:flutter_test/flutter_test.dart';

final LansweeperInventorySnapshot _snapshot = LansweeperInventorySnapshot(
  report: LansweeperInventoryReport(
    id: 1,
    exportedAt: DateTime(2026, 12, 8),
    importedAt: DateTime(2026, 12, 8, 15),
    importedBy: null,
    fileName: 'report.csv',
    assetCount: 4,
  ),
  assets: const [
    LansweeperInventoryAsset(assetId: 290, name: 'PC3438', ip: '10.10.223.24'),
    LansweeperInventoryAsset(assetId: 1341, name: 'PC5195'),
    LansweeperInventoryAsset(assetId: 1342, name: 'PC5195'),
    LansweeperInventoryAsset(
      assetId: 603,
      name: 'SWT3529',
      ip: '10.10.32.11',
      lastScan: '07/12/2026 10:00:00',
    ),
  ],
);

LansweeperFormHints _hints(String name, String assetId, {String? ip}) =>
    lansweeperFormHints(
      snapshot: _snapshot,
      lookupName: name,
      assetIdText: assetId,
      ip: ip,
    );

void main() {
  test('κενός αριθμός με μοναδικό όνομα: προτείνεται ο αριθμός', () {
    final hint = _hints('PC3438', '').assetId!;
    expect(hint.fillValue, '290');
    expect(hint.message, contains('290'));
  });

  test(
    'ο αριθμός 25369 που δεν υπάρχει: λέει ότι λείπει και προτείνει το 290',
    () {
      final hint = _hints('PC3438', '25369').assetId!;
      expect(hint.message, contains('25369 δεν υπάρχει'));
      expect(hint.fillValue, '290');
    },
  );

  test('η διεύθυνση της σελίδας μετράει όπως ο αριθμός', () {
    final hints = _hints(
      'PC3438',
      'http://10.10.201.22:81/asset.aspx?AssetID=290',
    );
    expect(hints.assetId, isNull);
    expect(hints.name, isNull);
  });

  test('αριθμός άλλης συσκευής: λέει σε ποια ανήκει', () {
    final hint = _hints('PC3438', '603').assetId!;
    expect(hint.message, contains('«SWT3529»'));
    expect(hint.fillValue, '290');
  });

  test('όνομα που δεν υπάρχει ή υπάρχει δύο φορές: υπόδειξη χωρίς '
      'συμπλήρωση', () {
    expect(_hints('PC9999', '').name!.message, contains('δεν υπάρχει'));
    final twice = _hints('PC5195', '');
    expect(twice.name!.message, contains('1341, 1342'));
    expect(twice.name!.fillValue, isNull);
    expect(twice.assetId, isNull);
  });

  test('IP του χάρτη: διαφορετική ή κενή προτείνει του Lansweeper, ίδια '
      'τίποτα', () {
    expect(
      _hints('SWT3529', '603', ip: '10.10.32.99').ip!.fillValue,
      '10.10.32.11',
    );
    expect(_hints('SWT3529', '', ip: '').ip!.fillValue, '10.10.32.11');
    expect(_hints('SWT3529', '603', ip: '10.10.32.11').ip, isNull);
  });

  test('η φόρμα του εξοπλισμού δεν έχει IP: καμία υπόδειξη IP', () {
    expect(_hints('SWT3529', '603').ip, isNull);
  });

  test('η συσκευή της αναφοράς: του αριθμού, ή του μοναδικού ονόματος — '
      'όχι όταν ο αριθμός ανήκει αλλού', () {
    expect(_hints('PC3438', '').device?.assetId, 290);
    expect(_hints('SWT3529', '603').device?.assetId, 603);
    expect(_hints('PC5195', '').device, isNull);
  });

  test('IP σύνδεσης: διαφορετική IP προτείνει του Lansweeper· όνομα '
      'υπολογιστή, κενό ή ίδια IP τίποτα', () {
    final device = _hints('PC3438', '').device;
    final hint = lansweeperRemoteAddressHint(
      device: device,
      value: '10.10.223.99',
    )!;
    expect(hint.fillValue, '10.10.223.24');
    for (final value in ['PC3438', '', '10.10.223.24']) {
      expect(
        lansweeperRemoteAddressHint(device: device, value: value),
        isNull,
        reason: value,
      );
    }
  });

  test('η γραμμή κατάστασης λέει όνομα, κατάσταση, σάρωση και αναφορά', () {
    const device = LansweeperInventoryAsset(
      assetId: 290,
      name: 'PC3438',
      status: 'Active',
      lastScan: '07/12/2026 10:00:00',
    );
    expect(
      lansweeperDeviceStatusLine(_snapshot, device),
      'Στο Lansweeper: «PC3438» · κατάσταση Active · τελευταία σάρωση '
      '07/12/2026 (αναφορά 08/12/2026)',
    );
  });
}
