// Η σύγκριση εξοπλισμού και χάρτη με την αναφορά του Lansweeper.
//
//   flutter test test/features/lansweeper_inventory/services/lansweeper_inventory_crosscheck_test.dart

import 'package:call_logger/features/lansweeper_inventory/models/lansweeper_inventory_asset.dart';
import 'package:call_logger/features/lansweeper_inventory/models/lansweeper_inventory_finding.dart';
import 'package:call_logger/features/lansweeper_inventory/services/lansweeper_inventory_crosscheck.dart';
import 'package:flutter_test/flutter_test.dart';

final LansweeperInventoryIndex _index = LansweeperInventoryIndex(const [
  LansweeperInventoryAsset(assetId: 290, name: 'PC3438', ip: '10.10.223.24'),
  LansweeperInventoryAsset(assetId: 673, name: 'PC2828', ip: '10.10.207.24'),
  LansweeperInventoryAsset(assetId: 1341, name: 'PC5195'),
  LansweeperInventoryAsset(assetId: 1342, name: 'PC5195'),
  LansweeperInventoryAsset(
    assetId: 603,
    name: 'Cisco-C9300L-24-3529-IP11.gnk.local',
    ip: '10.10.32.11',
    model: 'C9300L-24UXG-4X',
  ),
]);

LansweeperCheckSubject _equipment(String code, {int? assetId, String? name}) =>
    LansweeperCheckSubject(
      kind: LansweeperSubjectKind.equipment,
      id: 1,
      label: code,
      lansweeperName: equipmentLansweeperName(storedName: name, code: code),
      assetId: assetId,
    );

LansweeperCheckSubject _switch({
  int? assetId,
  String ip = '',
  String model = '',
}) => LansweeperCheckSubject(
  kind: LansweeperSubjectKind.mapObject,
  id: 9,
  label: 'SWT3529',
  lansweeperName: 'cisco-c9300l-24-3529-ip11.gnk.local',
  assetId: assetId,
  ip: ip,
  model: model,
);

List<LansweeperFinding> _check(LansweeperCheckSubject subject) =>
    crossCheckLansweeperInventory(subjects: [subject], index: _index);

void main() {
  test('κωδικός εξοπλισμού ψάχνεται ως «PC» + κωδικός, και ο κενός αριθμός '
      'προτείνεται για συμπλήρωση', () {
    final finding = _check(_equipment('2828')).single;
    expect(finding.kind, LansweeperFindingKind.assetIdToFill);
    expect(finding.proposal!.value, 673);
    expect(finding.proposal!.expected, isNull);
  });

  test('αριθμός που δεν υπάρχει στο Lansweeper: προτείνεται ο αριθμός του '
      'ονόματος', () {
    final finding = _check(_equipment('3438', assetId: 25369)).single;
    expect(finding.kind, LansweeperFindingKind.assetIdNotInReport);
    expect(finding.proposal!.value, 290);
    expect(finding.proposal!.expected, 25369);
  });

  test('αριθμός που ανήκει σε άλλη συσκευή χρειάζεται απόφαση', () {
    final finding = _check(_equipment('3438', assetId: 673)).single;
    expect(finding.kind, LansweeperFindingKind.assetIdOtherName);
    expect(finding.reportAsset!.name, 'PC2828');
    expect(finding.proposal!.value, 290);
  });

  test('σωστός αριθμός δεν βγάζει εύρημα', () {
    expect(_check(_equipment('3438', assetId: 290)), isEmpty);
  });

  test('όνομα που υπάρχει δύο φορές: δεν προτείνεται τίποτα, διαλέγει ο '
      'χρήστης', () {
    final finding = _check(_equipment('5195')).single;
    expect(finding.kind, LansweeperFindingKind.ambiguousName);
    expect(finding.candidates.map((a) => a.assetId), [1341, 1342]);
    expect(finding.proposal, isNull);
  });

  test('όνομα που δεν υπάρχει είναι «άγνωστο», χωρίς πρόταση', () {
    final finding = _check(_equipment('2412')).single;
    expect(finding.kind, LansweeperFindingKind.unknownName);
    expect(finding.proposal, isNull);
  });

  test('εξοπλισμός εταιρείας ή εξωτερικής μονάδας που λείπει από την '
      'αναφορά δεν είναι «άγνωστο»· αν υπάρχει, ελέγχεται κανονικά', () {
    LansweeperCheckSubject outside(String code, {int? assetId}) =>
        LansweeperCheckSubject(
          kind: LansweeperSubjectKind.equipment,
          id: 1,
          label: code,
          lansweeperName: equipmentLansweeperName(code: code),
          assetId: assetId,
          outsideHospital: true,
        );
    expect(_check(outside('2412')), isEmpty);
    expect(
      _check(outside('2828')).single.kind,
      LansweeperFindingKind.assetIdToFill,
    );
    expect(
      _check(outside('3438', assetId: 25369)).single.kind,
      LansweeperFindingKind.assetIdNotInReport,
    );
  });

  test('το «Αναγνωριστικό Lansweeper» νικά τον κωδικό', () {
    final finding = _check(_equipment('9999', name: 'PC2828')).single;
    expect(finding.proposal!.value, 673);
  });

  test('συσκευή χάρτη: κενά αριθμός, IP και μοντέλο προτείνονται, χωρίς '
      'διάκριση κεφαλαίων στο όνομα', () {
    final kinds = _check(_switch()).map((f) => f.kind);
    expect(kinds, [
      LansweeperFindingKind.assetIdToFill,
      LansweeperFindingKind.ipToFill,
      LansweeperFindingKind.modelToFill,
    ]);
  });

  test('συσκευή χάρτη: διαφορετική IP χρειάζεται απόφαση, ίδια IP τίποτα', () {
    final differs = _check(_switch(assetId: 603, ip: '10.10.32.99'));
    expect(differs.map((f) => f.kind), [
      LansweeperFindingKind.ipDiffers,
      LansweeperFindingKind.modelToFill,
    ]);
    expect(differs.first.proposal!.expected, '10.10.32.99');
    expect(differs.first.proposal!.value, '10.10.32.11');

    expect(
      _check(
        _switch(assetId: 603, ip: '10.10.32.11', model: 'C9300L-24UXG-4X'),
      ),
      isEmpty,
    );
  });

  test('ο εξοπλισμός δεν παίρνει ευρήματα IP — δεν έχει τέτοιο πεδίο', () {
    final kinds = _check(_equipment('3438')).map((f) => f.kind);
    expect(kinds, [LansweeperFindingKind.assetIdToFill]);
  });

  group('«Κράτα τη δική μου τιμή»', () {
    const switchModel = 'C9300L-24UXG-4X';
    LansweeperKeptValue keep(LansweeperFinding finding) =>
        lansweeperKeptValueFor(finding)!;

    test('η κρατημένη διαφορά δεν χάνεται: πάει στη λίστα «κράτησες»', () {
      final subject = _switch(
        assetId: 603,
        ip: '10.10.32.99',
        model: switchModel,
      );
      final kept = keep(_check(subject).single);
      final finding = crossCheckLansweeperInventory(
        subjects: [subject],
        index: _index,
        kept: [kept],
      ).single;
      expect(finding.kind, LansweeperFindingKind.ipDiffers);
      expect(finding.group, LansweeperFindingGroup.kept);
    });

    test('αλλάζει η δική μας τιμή: η διαφορά ξαναζητά απόφαση', () {
      final kept = keep(
        _check(_switch(assetId: 603, ip: '10.10.32.99', model: switchModel))
            .single,
      );
      final finding = crossCheckLansweeperInventory(
        subjects: [
          _switch(assetId: 603, ip: '10.10.32.50', model: switchModel),
        ],
        index: _index,
        kept: [kept],
      ).single;
      expect(finding.group, LansweeperFindingGroup.decision);
    });

    test('αλλάζει η τιμή του Lansweeper σε νέα αναφορά: ξαναζητά απόφαση', () {
      final subject = _switch(
        assetId: 603,
        ip: '10.10.32.99',
        model: switchModel,
      );
      final kept = keep(_check(subject).single);
      final newer = LansweeperInventoryIndex(const [
        LansweeperInventoryAsset(
          assetId: 603,
          name: 'Cisco-C9300L-24-3529-IP11.gnk.local',
          ip: '10.10.32.12',
        ),
      ]);
      final finding = crossCheckLansweeperInventory(
        subjects: [subject],
        index: newer,
        kept: [kept],
      ).single;
      expect(finding.group, LansweeperFindingGroup.decision);
    });

    test('ο λάθος αριθμός κρατιέται κι αυτός· το διπλό όνομα όχι', () {
      final wrong = _check(_equipment('3438', assetId: 25369)).single;
      expect(lansweeperKeptValueFor(wrong), isNotNull);
      final ambiguous = _check(_equipment('5195')).single;
      expect(lansweeperKeptValueFor(ambiguous), isNull);
    });
  });
}
