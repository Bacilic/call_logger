// Ρυθμίσεις λεξικού: ό,τι πληκτρολογήθηκε και δεν αποθηκεύτηκε δεν χάνεται
// σιωπηλά στο «Κλείσιμο», και η εξαγωγή πάει στη διαδρομή που δείχνει το πεδίο.
//
//   flutter test test/features/dictionary/widgets/dictionary_settings_dialog_test.dart

import 'package:call_logger/core/services/settings_service.dart';
import 'package:call_logger/features/dictionary/widgets/dictionary_settings_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_setup.dart';

const _exportLabel = 'Διαδρομή εξαγωγής Compile (TXT)';
const _oldPath = r'C:\Λεξικά\παλιό.txt';
const _newPath = r'C:\Λεξικά\νέο.txt';

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  });
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _open(
  WidgetTester tester, {
  Future<void> Function()? onCompile,
}) async {
  tester.view.physicalSize = const Size(1400, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.runAsync(
    () => SettingsService().catalogs.setDictionaryExportPath(_oldPath),
  );
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => DictionarySettingsDialog(
                  onImportTxt: () async {},
                  onCompile: onCompile ?? () async {},
                ),
              ),
              child: const Text('Άνοιγμα'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Άνοιγμα'));
  await tester.pump();
  await _settle(tester);
}

Future<void> _typeExportPath(WidgetTester tester) async {
  await tester.enterText(
    find.widgetWithText(TextField, _exportLabel),
    _newPath,
  );
  await tester.pump();
}

Future<String?> _storedExportPath(WidgetTester tester) =>
    tester.runAsync<String?>(
      () => SettingsService().catalogs.getDictionaryExportPath(),
    );

void main() {
  registerCallLoggerIsolatedDatabaseHooks();

  setUp(() async {
    await bindCallLoggerIsolatedTestDatabase();
  });

  testWidgets(
    '«Κλείσιμο» με πληκτρολογημένη διαδρομή ρωτά· «Απόρριψη» κλείνει χωρίς '
    'να γράψει',
    (tester) async {
      await _open(tester);
      await _typeExportPath(tester);

      await tester.tap(find.text('Κλείσιμο'));
      await _settle(tester);
      expect(find.text('Μη αποθηκευμένες αλλαγές'), findsOneWidget);
      expect(find.text('• Διαδρομή εξαγωγής'), findsOneWidget);

      await tester.tap(find.text('Απόρριψη αλλαγών'));
      await _settle(tester);
      expect(find.text('Ρυθμίσεις λεξικού'), findsNothing);
      expect(await _storedExportPath(tester), _oldPath);
    },
  );

  testWidgets('«Αποθήκευση» στην ερώτηση γράφει και κλείνει', (tester) async {
    await _open(tester);
    await _typeExportPath(tester);

    await tester.tap(find.text('Κλείσιμο'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Αποθήκευση'));
    await _settle(tester);

    expect(find.text('Ρυθμίσεις λεξικού'), findsNothing);
    expect(await _storedExportPath(tester), _newPath);
  });

  testWidgets('«Κλείσιμο» χωρίς αλλαγές κλείνει χωρίς ερώτηση', (tester) async {
    await _open(tester);

    await tester.tap(find.text('Κλείσιμο'));
    await _settle(tester);

    expect(find.text('Μη αποθηκευμένες αλλαγές'), findsNothing);
    expect(find.text('Ρυθμίσεις λεξικού'), findsNothing);
  });

  testWidgets(
    '«Εξαγωγή / Δημιουργία» με πληκτρολογημένη διαδρομή εξάγει εκεί, όχι '
    'στην παλιά',
    (tester) async {
      String? pathSeenByCompile;
      await _open(
        tester,
        onCompile: () async {
          pathSeenByCompile = await SettingsService().catalogs
              .getDictionaryExportPath();
        },
      );
      await _typeExportPath(tester);

      await tester.tap(find.text('Εξαγωγή / Δημιουργία'));
      await _settle(tester);

      expect(pathSeenByCompile, _newPath);
    },
  );
}
