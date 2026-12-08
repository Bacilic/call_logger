// Η «Αναμονή βάσης δεδομένων» ζει στις ρυθμίσεις της βάσης (καρτέλα
// «Αρχείο»): εκεί οδηγεί η κόκκινη λωρίδα όταν η βάση δεν ανοίγει.
//
//   flutter test test/features/database/widgets/database_open_wait_setting_section_test.dart

import 'package:call_logger/core/services/settings_service.dart';
import 'package:call_logger/features/database/widgets/database_open_wait_setting_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<void> pumpSection(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DatabaseOpenWaitSettingSection())),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openDialog(WidgetTester tester) async {
    await tester.tap(find.text('Αναμονή και Προσπάθειες'));
    await tester.pumpAndSettle();
  }

  testWidgets('αποθήκευση γράφει αναμονή και προσπάθειες', (tester) async {
    await pumpSection(tester);
    await openDialog(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'Αναμονή σε δευτερόλεπτα'),
      '30',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Μέγιστες προσπάθειες'),
      '4',
    );
    await tester.pump();
    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();

    final catalogs = SettingsService().catalogs;
    expect(await catalogs.getDatabaseOpenTimeoutSeconds(), 30);
    expect(await catalogs.getDatabaseOpenMaxAttempts(), 4);
    expect(find.textContaining('Προσπάθειες: 4'), findsOneWidget);
    expect(
      find.text('Οι ρυθμίσεις ανοίγματος βάσης αποθηκεύτηκαν.'),
      findsOneWidget,
    );
  });

  testWidgets('τιμή εκτός ορίων δεν αποθηκεύεται και το λέει', (tester) async {
    await pumpSection(tester);
    await openDialog(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'Μέγιστες προσπάθειες'),
      '9',
    );
    await tester.pump();
    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();

    expect(find.text('Δώστε έγκυρο πλήθος 1-5.'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  });
}
