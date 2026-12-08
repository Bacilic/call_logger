// Η οθόνη «Διασταύρωση με Lansweeper»: δείχνει τα ευρήματα της πιο πρόσφατης
// αναφοράς και το κουμπί γράφει στη βάση· η εισαγωγή κλειδώνει για τον απλό
// χρήστη.
//
//   flutter test test/features/lansweeper_inventory/screens/lansweeper_inventory_view_test.dart

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/lansweeper_inventory_repository.dart';
import 'package:call_logger/core/models/operator.dart';
import 'package:call_logger/core/services/current_operator.dart';
import 'package:call_logger/features/lansweeper_inventory/models/lansweeper_inventory_asset.dart';
import 'package:call_logger/features/lansweeper_inventory/screens/lansweeper_inventory_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_setup.dart';

void main() {
  registerCallLoggerIsolatedDatabaseHooks();

  late int equipmentId;

  Future<void> seed(WidgetTester tester) async {
    await tester.runAsync(() async {
      final db = await DatabaseHelper.instance.database;
      await db.delete('lansweeper_inventory_reports');
      await db.delete('lansweeper_inventory_assets');
      await db.delete('building_map_objects');
      await db.delete('equipment');
      await db.delete('lansweeper_inventory_kept_values');
      equipmentId = await db.insert('equipment', {
        'code_equipment': '3438',
        'lansweeper_asset_id': 25369,
      });
      await LansweeperInventoryRepository(db).insertReport(
        LansweeperInventoryReportHeader(
          exportedAt: DateTime(2026, 12, 8),
          importedAt: DateTime(2026, 12, 8, 15),
          importedBy: 'Διαχειριστής',
          fileName: 'report.csv',
          contentHash: 'view-test',
        ),
        const [LansweeperInventoryAsset(assetId: 290, name: 'PC3438')],
      );
    });
  }

  Future<void> pumpView(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: callLoggerTestProviderOverrides(),
        child: const MaterialApp(
          home: Scaffold(body: LansweeperInventoryView()),
        ),
      ),
    );
  }

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 30));
      if (finder.evaluate().isNotEmpty) return;
    }
    fail('Δεν εμφανίστηκε: $finder');
  }

  Future<int?> storedAssetId(WidgetTester tester) async {
    return tester.runAsync<int?>(() async {
      final db = await DatabaseHelper.instance.database;
      final rows = await db.query(
        'equipment',
        where: 'id = ?',
        whereArgs: [equipmentId],
      );
      return rows.single['lansweeper_asset_id'] as int?;
    });
  }

  tearDown(CurrentOperator.reset);

  testWidgets('ο λάθος αριθμός φαίνεται και το «Γράψε 290» τον διορθώνει '
      'στη βάση', (tester) async {
    await seed(tester);
    await pumpView(tester);
    await waitFor(tester, find.text('Γράψε 290'));
    expect(
      find.textContaining('Ο αριθμός 25369 δεν υπάρχει στο Lansweeper'),
      findsOneWidget,
    );

    await tester.tap(find.text('Γράψε 290'));
    await waitFor(tester, find.textContaining('Γράφτηκε 1 αλλαγή'));
    expect(await storedAssetId(tester), 290);
    expect(find.text('Γράψε 290'), findsNothing);
  });

  testWidgets('ο απλός χρήστης δεν μπορεί να εισαγάγει αναφορά', (
    tester,
  ) async {
    CurrentOperator.activate(
      Operator(id: 2, displayName: 'Απλός', createdAt: DateTime(2026)),
    );
    await seed(tester);
    await pumpView(tester);
    await waitFor(tester, find.textContaining('Πιο πρόσφατη αναφορά'));
    final button = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Εισαγωγή αρχείου CSV'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    expect(button.onPressed, isNull);
    expect(find.text('Διεύθυνση αναφοράς'), findsNothing);
  });

  testWidgets('«Κράτα τη δική μου»: η βάση δεν αλλάζει και η διαφορά '
      'μετακινείται στο «Κράτησες τη δική σου τιμή»', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      final db = await DatabaseHelper.instance.database;
      await db.delete('lansweeper_inventory_kept_values');
    });
    await pumpView(tester);
    await waitFor(tester, find.text('Κράτα τη δική μου'));

    await tester.tap(find.text('Κράτα τη δική μου'));
    await waitFor(tester, find.text('Κράτησες τη δική σου τιμή (1)'));
    expect(find.textContaining('Χρειάζονται απόφαση'), findsNothing);
    expect(await storedAssetId(tester), 25369);
  });
}
