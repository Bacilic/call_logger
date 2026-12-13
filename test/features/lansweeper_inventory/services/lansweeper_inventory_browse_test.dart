// Η αναζήτηση και τα φίλτρα της οθόνης «Εξοπλισμός LANSweeper».
//
//   flutter test test/features/lansweeper_inventory/services/lansweeper_inventory_browse_test.dart

import 'package:call_logger/features/lansweeper_inventory/models/lansweeper_inventory_asset.dart';
import 'package:call_logger/features/lansweeper_inventory/models/lansweeper_inventory_finding.dart';
import 'package:call_logger/features/lansweeper_inventory/services/lansweeper_inventory_browse.dart';
import 'package:call_logger/features/lansweeper_inventory/services/lansweeper_inventory_crosscheck.dart';
import 'package:flutter_test/flutter_test.dart';

const _assets = [
  LansweeperInventoryAsset(
    assetId: 290,
    name: 'PC3438',
    type: 'Windows',
    ip: '10.10.223.24',
    mac: '3C:52:82:1A:0F:11',
    serial: 'CZC1234ABC',
  ),
  LansweeperInventoryAsset(assetId: 673, name: 'PC2828', type: 'Windows'),
  LansweeperInventoryAsset(assetId: 1341, name: 'PC5195', type: 'windows'),
  LansweeperInventoryAsset(assetId: 1342, name: 'PC5195', type: 'Printer'),
  LansweeperInventoryAsset(assetId: 800, name: 'PRN-ΓΡΑΜ', type: 'Printer'),
];

LansweeperCheckSubject _eq(int id, String code, {int? assetId}) =>
    LansweeperCheckSubject(
      kind: LansweeperSubjectKind.equipment,
      id: id,
      label: code,
      lansweeperName: equipmentLansweeperName(code: code),
      assetId: assetId,
    );

List<LansweeperBrowseRow> _rows(List<LansweeperCheckSubject> subjects) =>
    buildLansweeperBrowseRows(
      assets: _assets,
      subjects: subjects,
      findings: crossCheckLansweeperInventory(
        subjects: subjects,
        index: LansweeperInventoryIndex(_assets),
      ),
    );

List<String> _titles(
  List<LansweeperBrowseRow> rows,
  LansweeperBrowseFilter filter, {
  String? type,
  String query = '',
}) => [
  for (final r in filterLansweeperBrowseRows(
    rows,
    filter: filter,
    type: type,
    query: query,
  ))
    r.asset == null ? r.title : '${r.asset!.assetId}',
];

void main() {
  final rows = _rows([
    _eq(1, '3438', assetId: 290), // σωστά συνδεδεμένο
    _eq(2, '2828'), // για συμπλήρωση → 673
    _eq(3, '5195'), // διπλό όνομα → 1341, 1342
    _eq(4, '2412'), // δεν υπάρχει στο Lansweeper
  ]);

  test(
    '«Όλες» δείχνει κάθε συσκευή της αναφοράς, όχι όσα λείπουν από αυτήν',
    () {
      expect(_titles(rows, LansweeperBrowseFilter.all), [
        '673',
        '290',
        '1341',
        '1342',
        '800',
      ]);
    },
  );

  test('κάθε φίλτρο ευρημάτων δείχνει τη σωστή γραμμή', () {
    expect(_titles(rows, LansweeperBrowseFilter.fill), ['673']);
    expect(_titles(rows, LansweeperBrowseFilter.decision), ['1341', '1342']);
    expect(_titles(rows, LansweeperBrowseFilter.unknown), ['2412']);
  });

  test('«Χωρίς αντιστοίχιση»: συσκευές που δεν αγγίζει κανένα δικό μας '
      'αντικείμενο', () {
    expect(_titles(rows, LansweeperBrowseFilter.unlinked), ['800']);
  });

  test('η συνδεδεμένη συσκευή ξέρει ποιος εξοπλισμός της αντιστοιχεί', () {
    final row = rows.firstWhere((r) => r.asset?.assetId == 290);
    expect(row.linked.single.label, '3438');
  });

  test('η συσκευή που περιμένει συμπλήρωση ή απόφαση δείχνει τον εξοπλισμό '
      'που της ταιριάζει, όχι «κανένα»', () {
    final fill = rows.firstWhere((r) => r.asset?.assetId == 673);
    expect(fill.linked, isEmpty);
    expect([for (final s in fill.related) s.label], ['2828']);
    final twin = rows.firstWhere((r) => r.asset?.assetId == 1342);
    expect([for (final s in twin.related) s.label], ['5195']);
  });

  test('αναζήτηση σε IP, σειριακό, MAC χωρίς διαχωριστικά, AssetID και '
      'κωδικό εξοπλισμού', () {
    final all = LansweeperBrowseFilter.all;
    expect(_titles(rows, all, query: '10.10.223'), ['290']);
    expect(_titles(rows, all, query: 'czc1234'), ['290']);
    expect(_titles(rows, all, query: '3c52821a'), ['290']);
    expect(_titles(rows, all, query: '800'), ['800']);
    expect(_titles(rows, all, query: '3438'), ['290']);
  });

  test('αναζήτηση χωρίς τόνους και με πολλές λέξεις', () {
    expect(
      _titles(rows, LansweeperBrowseFilter.all, query: 'πρν γράμ'),
      isEmpty,
    );
    expect(_titles(rows, LansweeperBrowseFilter.all, query: 'prn γραμ'), [
      '800',
    ]);
  });

  test('τύποι: χωρίς διπλά λόγω κεφαλαίων, και το φίλτρο τύπου στενεύει', () {
    expect(lansweeperAssetTypes(_assets), ['Printer', 'Windows']);
    expect(_titles(rows, LansweeperBrowseFilter.all, type: 'Printer'), [
      '1342',
      '800',
    ]);
  });

  test('αναφορά χωρίς τύπους: κανένα φίλτρο τύπου', () {
    expect(
      lansweeperAssetTypes(const [LansweeperInventoryAsset(assetId: 1)]),
      isEmpty,
    );
  });
}
