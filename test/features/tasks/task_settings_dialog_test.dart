// Οι Ρυθμίσεις εκκρεμοτήτων: οι προσωπικές επιλογές εμφάνισης γράφονται, και
// άκυρες ώρες προθεσμίας δεν αποθηκεύονται.
//
//   flutter test test/features/tasks/task_settings_dialog_test.dart

import 'package:call_logger/core/services/settings_service.dart';
import 'package:call_logger/features/tasks/models/task_settings_config.dart';
import 'package:call_logger/features/tasks/providers/task_settings_config_provider.dart';
import 'package:call_logger/features/tasks/screens/task_settings_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_setup.dart';

class _FixedConfig extends TaskSettingsConfigNotifier {
  _FixedConfig(this.config);

  final TaskSettingsConfig config;

  @override
  Future<TaskSettingsConfig> build() async => config;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  });
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _open(WidgetTester tester, TaskSettingsConfig config) async {
  tester.view.physicalSize = const Size(1400, 2800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        taskSettingsConfigProvider.overrideWith(() => _FixedConfig(config)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const TaskSettingsDialog(),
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

FilledButton _saveButton(WidgetTester tester) => tester.widget<FilledButton>(
  find.widgetWithText(FilledButton, 'Αποθήκευση'),
);

void main() {
  registerCallLoggerIsolatedDatabaseHooks();

  testWidgets('παλέτα και όριο γράφονται μόνο με «Αποθήκευση»', (tester) async {
    await _open(tester, TaskSettingsConfig.defaultConfig());
    final ui = SettingsService().windowUi;

    await tester.tap(find.text('Αχρωματοψία'));
    await tester.pump();
    await tester.tap(find.text('Τελευταίες 2 ώρες'));
    await tester.pump();
    expect(await tester.runAsync(ui.getTaskColorPalette), isNull);

    await tester.tap(find.text('Αποθήκευση'));
    await _settle(tester);

    expect(await tester.runAsync(ui.getTaskColorPalette), 'color_blind_safe');
    expect(await tester.runAsync(ui.getTaskDueSoonThreshold), 'two_hours');
    expect(find.byType(TaskSettingsDialog), findsNothing);
  });

  testWidgets('στη «Ουδέτερη» δεν προσφέρεται όριο', (tester) async {
    await _open(tester, TaskSettingsConfig.defaultConfig());
    expect(find.text('Τελευταίες 2 ώρες'), findsOneWidget);

    await tester.tap(find.text('Ουδέτερη'));
    await tester.pump();

    expect(find.text('Τελευταίες 2 ώρες'), findsNothing);
  });

  testWidgets('άκυρες ώρες: φαίνεται το γιατί, τα υπόλοιπα αποθηκεύονται', (
    tester,
  ) async {
    await _open(
      tester,
      TaskSettingsConfig.defaultConfig().copyWith(
        nextBusinessHour: const TimeOfDay(hour: 14, minute: 0),
      ),
    );

    expect(
      find.text('Η νωρίτερη ώρα πρέπει να είναι πριν από την αργότερη.'),
      findsOneWidget,
    );
    expect(_saveButton(tester).onPressed, isNull);

    await tester.tap(find.text('Διακριτική'));
    await tester.pump();
    expect(
      _saveButton(tester).onPressed,
      isNotNull,
      reason: 'οι ώρες ήταν ήδη άκυρες και δεν αγγίχτηκαν',
    );
  });

  testWidgets('ώρες που γίνονται άκυρες τώρα δεν αποθηκεύονται', (
    tester,
  ) async {
    await _open(tester, TaskSettingsConfig.defaultConfig());

    // Νωρίτερη 08:00 → 08:00 μ.μ. (μετά τις 13:00).
    await tester.tap(find.text('Νωρίτερη ώρα προθεσμίας'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('PM'));
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.text('Η νωρίτερη ώρα πρέπει να είναι πριν από την αργότερη.'),
      findsOneWidget,
    );
    expect(_saveButton(tester).onPressed, isNull);
  });

  testWidgets('επικολλημένες αργίες γράφονται με «Αποθήκευση»', (tester) async {
    await _open(tester, TaskSettingsConfig.defaultConfig());
    final year = DateTime.now().year;

    await tester.enterText(
      find.byKey(const ValueKey('holidayPasteField')),
      '* 25/3Ευαγγελισμός της Θεοτόκου\nάσχετη γραμμή',
    );
    await tester.pump();
    expect(find.text('Δεν διαβάστηκαν: άσχετη γραμμή'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('holidayLocalField')),
      '29/6 Πέτρου και Παύλου',
    );
    await tester.pump();
    await tester.tap(find.text('Αποθήκευση'));
    await _settle(tester);

    expect(find.byType(TaskSettingsDialog), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.text('Άνοιγμα')),
    );
    final saved = container.read(taskSettingsConfigProvider).requireValue;
    expect(
      saved.holidays.pastedByYear[year]!.single.label,
      '25/3 Ευαγγελισμός της Θεοτόκου',
    );
    expect(saved.holidays.isHoliday(DateTime(year + 1, 6, 29)), isTrue);
  });

  testWidgets(
    'η ένδειξη αργιών Σαββατοκύριακου φαίνεται μόνο με κλειστό διακόπτη',
    (tester) async {
      await _open(tester, TaskSettingsConfig.defaultConfig());
      final note = find.byKey(const ValueKey('weekendHolidaysNote'));
      expect(note, findsNothing);

      await tester.tap(find.text('Παράλειψη Σαββατοκύριακων'));
      await tester.pump();
      expect(note, findsOneWidget);
    },
  );

  testWidgets('τα βελάκια αλλάζουν το έτος των αργιών, από το τρέχον', (
    tester,
  ) async {
    await _open(tester, TaskSettingsConfig.defaultConfig());
    final year = DateTime.now().year;
    expect(find.text('Έτος $year'), findsOneWidget);

    await tester.tap(find.byTooltip('Επόμενο έτος'));
    await tester.pump();
    await tester.tap(find.byTooltip('Επόμενο έτος'));
    await tester.pump();
    expect(find.text('Έτος ${year + 2}'), findsOneWidget);
    expect(find.text('Επικόλληση αργιών του ${year + 2}'), findsOneWidget);

    await tester.tap(find.byTooltip('Προηγούμενο έτος'));
    await tester.pump();
    expect(find.text('Έτος ${year + 1}'), findsOneWidget);
  });
}
