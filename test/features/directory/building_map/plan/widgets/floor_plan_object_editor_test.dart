// Το πλαίσιο στοιχείων μιας συσκευής του χάρτη: ό,τι δεν στέκει δεν
// αποθηκεύεται, και το διαχωριστικό θυρών ακολουθεί το όνομα ώσπου να το
// γράψει ο χρήστης.
//
//   flutter test test/features/directory/building_map/plan/widgets/floor_plan_object_editor_test.dart

import 'package:call_logger/core/widgets/lexicon_spell_text_form_field.dart';
import 'package:call_logger/features/directory/building_map/plan/widgets/floor_plan_object_editor.dart';
import 'package:call_logger/features/lansweeper_inventory/models/lansweeper_inventory_asset.dart';
import 'package:call_logger/features/lansweeper_inventory/services/lansweeper_inventory_hints.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../../helpers/spell_check_test_overrides.dart';

const FloorPlanObjectDetails _empty = (
  name: '',
  model: '',
  ip: '',
  lansweeperName: '',
  lansweeperAssetId: '',
  notes: '',
  portGroups: [],
  portSeparator: null,
  heightU: '',
);

void main() {
  final saved = <FloorPlanObjectDetails>[];

  setUp(saved.clear);

  Future<void> pumpEditor(
    WidgetTester tester, {
    FloorPlanObjectDetails initial = _empty,
    bool network = true,
    bool portSeparator = false,
    bool portGroups = false,
    int? cabinetUnits,
    String? Function(String ip)? ipClashOf,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: spellCheckTestOverrides(),
        child: MaterialApp(
          home: Scaffold(
            body: FloorPlanObjectEditor(
              title: 'Patch panel',
              initial: initial,
              network: network,
              portSeparator: portSeparator,
              portCount: true,
              portGroups: portGroups,
              cabinetName: 'MC.2.S',
              cabinetUnits: cabinetUnits,
              onCommit: saved.add,
              onCancel: () {},
              ipClashOf: ipClashOf,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Finder field(String label) =>
      find.widgetWithText(TextField, label, skipOffstage: false);

  testWidgets('λάθος IP: η αποθήκευση δεν γίνεται και φαίνεται το μήνυμα', (
    tester,
  ) async {
    await pumpEditor(tester);

    await tester.enterText(field('IP'), '10.10.300.1');
    await tester.pump();
    await tester.tap(find.byTooltip('Αποθήκευση (Enter)'));
    await tester.pump();

    expect(saved, isEmpty);
    expect(find.textContaining('255'), findsOneWidget);

    await tester.enterText(field('IP'), '10,10,30,1');
    await tester.pump();
    await tester.tap(find.byTooltip('Αποθήκευση (Enter)'));
    await tester.pump();

    expect(saved.single.ip, '10.10.30.1');
  });

  testWidgets('οι σημειώσεις έχουν τον ορθογράφο του Λεξικού, τα ονόματα '
      'και οι κωδικοί όχι', (tester) async {
    await pumpEditor(tester);

    Finder spell(String label) => find.widgetWithText(
      LexiconSpellTextFormField,
      label,
      skipOffstage: false,
    );
    expect(spell('Σημειώσεις'), findsOneWidget);
    expect(spell('Όνομα'), findsNothing);
    expect(spell('IP'), findsNothing);
  });

  testWidgets('είδος χωρίς δίκτυο: δεν υπάρχουν IP και Lansweeper', (
    tester,
  ) async {
    await pumpEditor(tester, network: false);

    expect(field('IP'), findsNothing);
    expect(field('Όνομα Lansweeper'), findsNothing);
  });

  testWidgets('«+ Ομάδα θυρών»: η νέα ομάδα αποθηκεύεται με πλήθος, πρόθεμα '
      'και ταχύτητα', (tester) async {
    await pumpEditor(tester, network: false, portGroups: true);
    await tester.enterText(field('Θύρες'), '8');

    await tester.tap(find.text('Ομάδα θυρών'));
    await tester.pump();
    expect(find.text('Ομάδα 2'), findsOneWidget);
    await tester.enterText(field('Θύρες').last, '2');
    await tester.enterText(field('Πρόθεμα').last, 'SFP');
    await tester.enterText(field('Ταχύτητα').last, '10G SFP+');
    await tester.pump();
    await tester.tap(find.byTooltip('Αποθήκευση (Enter)'));
    await tester.pump();

    final groups = saved.single.portGroups;
    expect([for (final g in groups) g.count], ['8', '2']);
    expect(groups.last.source, isNull);
    expect((groups.last.prefix, groups.last.speed), ('SFP', '10G SFP+'));
  });

  testWidgets('θύρες πάνω από το όριο: η αποθήκευση δεν γίνεται', (
    tester,
  ) async {
    await pumpEditor(tester);

    await tester.enterText(field('Θύρες (πλήθος)'), '480');
    await tester.pump();
    await tester.tap(find.byTooltip('Αποθήκευση (Enter)'));
    await tester.pump();

    expect(saved, isEmpty);
  });

  testWidgets(
    'σελίδα Lansweeper: η επικολλημένη διεύθυνση περνά, το λάθος κείμενο όχι',
    (tester) async {
      await pumpEditor(tester);

      await tester.enterText(field('Σελίδα Lansweeper (AssetID)'), 'AP5087');
      await tester.pump();
      await tester.tap(find.byTooltip('Αποθήκευση (Enter)'));
      await tester.pump();
      expect(saved, isEmpty);

      await tester.enterText(
        field('Σελίδα Lansweeper (AssetID)'),
        'http://10.10.201.22:81/asset.aspx?AssetID=1084',
      );
      await tester.enterText(field('Μοντέλο'), 'NWA130BE');
      await tester.pump();
      expect(find.byIcon(Icons.open_in_new), findsOneWidget);
      await tester.tap(find.byTooltip('Αποθήκευση (Enter)'));
      await tester.pump();

      expect(saved.single.lansweeperAssetId, contains('1084'));
      expect(saved.single.model, 'NWA130BE');
    },
  );

  testWidgets('το ύψος σε U φαίνεται μόνο μέσα σε καμπίνα', (tester) async {
    await pumpEditor(tester);
    expect(field('Ύψος (U)'), findsNothing);

    await pumpEditor(
      tester,
      initial: (
        name: '',
        model: '',
        ip: '',
        lansweeperName: '',
        lansweeperAssetId: '',
        notes: '',
        portGroups: [],
        portSeparator: null,
        heightU: '1',
      ),
      cabinetUnits: 42,
    );
    await tester.enterText(field('Ύψος (U)'), '2');
    await tester.pump();
    await tester.tap(find.byTooltip('Αποθήκευση (Enter)'));
    await tester.pump();

    expect(saved.single.heightU, '2');
  });

  testWidgets('διαχωριστικό: η πρόταση ακολουθεί το όνομα και μένει '
      '«αυτόματο» όσο δεν το αγγίζει ο χρήστης', (tester) async {
    await pumpEditor(tester, portSeparator: true);

    await tester.enterText(field('Όνομα'), 'Molex 1');
    await tester.pump();
    expect(find.text('Θύρα 1 → MC.2.S.Molex 1.1'), findsOneWidget);

    await tester.tap(find.byTooltip('Αποθήκευση (Enter)'));
    await tester.pump();
    expect(saved.single.portSeparator, isNull);
  });

  testWidgets('διαχωριστικό που γράφει ο χρήστης κρατιέται — και το κενό '
      'σημαίνει «χωρίς διαχωριστικό»', (tester) async {
    await pumpEditor(tester, portSeparator: true);
    await tester.enterText(field('Όνομα'), 'Molex 1');
    await tester.pump();

    await tester.enterText(field('Διαχωριστικό θύρας'), '');
    await tester.pump();
    expect(find.text('Θύρα 1 → MC.2.S.Molex 11'), findsOneWidget);

    await tester.tap(find.byTooltip('Αποθήκευση (Enter)'));
    await tester.pump();
    expect(saved.single.portSeparator, '');
  });

  testWidgets('με αναφορά Lansweeper: η διαφορετική IP φαίνεται, και η '
      '«Συμπλήρωση» τη γράφει στο πεδίο', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: spellCheckTestOverrides(),
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FloorPlanObjectEditor(
                title: 'Switch',
                initial: (
                  name: 'SWT3529',
                  model: '',
                  ip: '10.10.32.99',
                  lansweeperName: 'SWT3529',
                  lansweeperAssetId: '603',
                  notes: '',
                  portGroups: const [],
                  portSeparator: null,
                  heightU: '',
                ),
                lansweeper: LansweeperInventorySnapshot(
                  report: LansweeperInventoryReport(
                    id: 1,
                    exportedAt: DateTime(2026, 12, 8),
                    importedAt: DateTime(2026, 12, 8),
                    importedBy: null,
                    fileName: 'report.csv',
                    assetCount: 1,
                  ),
                  assets: const [
                    LansweeperInventoryAsset(
                      assetId: 603,
                      name: 'SWT3529',
                      ip: '10.10.32.11',
                    ),
                  ],
                ),
                onCommit: saved.add,
                onCancel: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('η IP είναι 10.10.32.11'), findsOneWidget);
    await tester.tap(find.text('Συμπλήρωση'));
    await tester.pump();
    expect(find.textContaining('η IP είναι 10.10.32.11'), findsNothing);

    await tester.tap(find.byTooltip('Αποθήκευση (Enter)'));
    await tester.pump();
    expect(saved.single.ip, '10.10.32.11');
    // Το κουμπί της σελίδας Lansweeper διαβάζει τη ρύθμισή του με χρονόμετρο.
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('IP που έχει ήδη άλλο μηχάνημα: φαίνεται ποιο, και η '
      'αποθήκευση γίνεται κανονικά', (tester) async {
    await pumpEditor(
      tester,
      ipClashOf: (ip) => ip == '10.0.0.5' ? 'ΗΔΗ ΣΤΟ 3703' : null,
    );

    await tester.enterText(field('IP'), '10.0.0.4');
    await tester.pump();
    expect(find.text('ΗΔΗ ΣΤΟ 3703'), findsNothing);

    await tester.enterText(field('IP'), '10.0.0.5');
    await tester.pump();
    expect(find.text('ΗΔΗ ΣΤΟ 3703'), findsOneWidget);

    await tester.tap(find.byTooltip('Αποθήκευση (Enter)'));
    await tester.pump();
    expect(saved.single.ip, '10.0.0.5');
  });
}
