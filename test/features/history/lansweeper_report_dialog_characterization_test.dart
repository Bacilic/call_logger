// Widget test: διάλογος αναφοράς Lansweeper — χαρακτηρισμός split.
//
// Ολόκληρο αρχείο:
//   flutter test test/features/history/lansweeper_report_dialog_characterization_test.dart

import 'package:call_logger/core/database/calls_repository.dart';
import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/features/calls/models/call_model.dart';
import 'package:call_logger/features/history/models/dashboard_summary_model.dart';
import 'package:call_logger/features/history/models/lansweeper_sync_state.dart';
import 'package:call_logger/features/history/providers/dashboard_provider.dart';
import 'package:call_logger/features/history/providers/lansweeper_report_scope_provider.dart';
import 'package:call_logger/features/history/providers/gemini_settings_provider.dart';
import 'package:call_logger/features/history/providers/lansweeper_connection_probe_provider.dart';
import 'package:call_logger/features/history/providers/lansweeper_settings_provider.dart';
import 'package:call_logger/features/history/providers/lansweeper_ticket_submit_config_provider.dart';
import 'package:call_logger/features/history/widgets/lansweeper_report_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;

import '../../test_reporter.dart';
import '../../test_setup.dart';
import 'lansweeper_report_test_doubles.dart';

const _kCharRenderMarkerA = 'LS_CHAR_RENDER_A';
const _kCharRenderMarkerB = 'LS_CHAR_RENDER_B';
const _kCharFilterUnsent = 'LS_UNSENT';
const _kCharFilterSent = 'LS_SENT';
const _kCharFilterFailed = 'LS_FAILED';
const _kCharSelectMarker = 'LS_CHAR_SELECT_ONE';

const _kEmptyDashboardStats = DashboardSummaryModel(
  totalCalls: 2,
  totalDurationSeconds: 0,
  avgDurationSeconds: 0,
  previousPeriodTotalCalls: 0,
  previousPeriodTotalDurationSeconds: 0,
  previousPeriodAvgDurationSeconds: 0,
  isAllDatesMode: true,
  dailyTrend: <DailyTrendPoint>[],
  sparklineLast7Days: <DailyTrendPoint>[],
  topCallers: <CallerStat>[],
  longestCalls: <LongestCallEntry>[],
  hourlyDistribution: <HourlyBucket>[],
  byDepartment: <DepartmentStat>[],
  byCategory: <CategoryStat>[],
);

List<Override> _lansweeperCharacterizationOverrides({
  required List<CallModel> reportCalls,
}) {
  return <Override>[
    ...callLoggerTestProviderOverrides(),
    lansweeperConnectionProbeProvider.overrideWith(
      AlwaysAvailableLansweeperConnectionProbe.new,
    ),
    lansweeperApiUrlProvider.overrideWith(FixedLansweeperApiUrlNotifier.new),
    lansweeperTicketFormUrlProvider.overrideWith(
      FixedLansweeperTicketFormUrlNotifier.new,
    ),
    lansweeperTicketViewUrlProvider.overrideWith(
      FixedLansweeperTicketViewUrlNotifier.new,
    ),
    lansweeperApiKeyProvider.overrideWith(FixedLansweeperApiKeyNotifier.new),
    lansweeperAgentUsernameProvider.overrideWith(
      FixedLansweeperAgentUsernameNotifier.new,
    ),
    dashboardFilterProvider.overrideWith(AllDatesDashboardFilterNotifier.new),
    dashboardStatsProvider.overrideWith((ref) async => _kEmptyDashboardStats),
    lansweeperReportCallsProvider.overrideWith((ref) async => reportCalls),
    geminiApiKeyProvider.overrideWith(FixedGeminiApiKeyNotifier.new),
    geminiPromptTemplateProvider.overrideWith(
      FixedGeminiPromptTemplateNotifier.new,
    ),
    geminiEndpointProvider.overrideWith(FixedGeminiEndpointNotifier.new),
    geminiPrimaryModelProvider.overrideWith(
      FixedGeminiPrimaryModelNotifier.new,
    ),
    geminiFallbackEnabledProvider.overrideWith(
      FixedGeminiFallbackEnabledNotifier.new,
    ),
    geminiFallbackModelProvider.overrideWith(
      FixedGeminiFallbackModelNotifier.new,
    ),
    lansweeperTicketSubmitConfigProvider.overrideWith(
      FixedLansweeperTicketSubmitConfigNotifier.new,
    ),
  ];
}

Future<void> _deleteCharacterizationCalls() async {
  final db = await DatabaseHelper.instance.database;
  await db.delete(
    'calls',
    where: 'issue LIKE ?',
    whereArgs: <Object>['%LS_CHAR_%'],
  );
}

Future<List<CallModel>> _seedRenderCalls() async {
  final db = await DatabaseHelper.instance.database;
  final repo = CallsRepository(db);
  final id1 = await repo.insertCall(
    CallModel(
      phoneText: kTestPhoneDigits,
      issue: _kCharRenderMarkerA,
      status: 'completed',
      lansweeperState: LansweeperSyncState.unsent,
    ),
  );
  final id2 = await repo.insertCall(
    CallModel(
      phoneText: kTestPhoneDigits,
      issue: _kCharRenderMarkerB,
      status: 'completed',
      lansweeperState: LansweeperSyncState.unsent,
    ),
  );
  return _loadCallsByIds(<int>[id1, id2]);
}

Future<List<CallModel>> _seedFilterCalls() async {
  final db = await DatabaseHelper.instance.database;
  final repo = CallsRepository(db);
  final unsentId = await repo.insertCall(
    CallModel(
      phoneText: kTestPhoneDigits,
      issue: _kCharFilterUnsent,
      status: 'completed',
      lansweeperState: LansweeperSyncState.unsent,
    ),
  );
  final sentId = await repo.insertCall(
    CallModel(
      phoneText: kTestPhoneDigits,
      issue: _kCharFilterSent,
      status: 'completed',
      lansweeperState: LansweeperSyncState.sent,
    ),
  );
  final failedId = await repo.insertCall(
    CallModel(
      phoneText: kTestPhoneDigits,
      issue: _kCharFilterFailed,
      status: 'completed',
      lansweeperState: LansweeperSyncState.failed,
    ),
  );
  return _loadCallsByIds(<int>[unsentId, sentId, failedId]);
}

Future<List<CallModel>> _seedSelectCall() async {
  final db = await DatabaseHelper.instance.database;
  final repo = CallsRepository(db);
  final id = await repo.insertCall(
    CallModel(
      phoneText: kTestPhoneDigits,
      issue: _kCharSelectMarker,
      status: 'completed',
      lansweeperState: LansweeperSyncState.unsent,
    ),
  );
  return _loadCallsByIds(<int>[id]);
}

Future<List<CallModel>> _loadCallsByIds(List<int> ids) async {
  final db = await DatabaseHelper.instance.database;
  final repo = CallsRepository(db);
  final calls = <CallModel>[];
  for (final id in ids) {
    final call = await repo.getCallById(id);
    if (call != null) calls.add(call);
  }
  return calls;
}

Future<void> _pumpLansweeperReportDialog(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: LansweeperReportDialog())),
    ),
  );
  await tester.pump();
  await pumpUntilSettled(
    tester,
    steps: 45,
    step: const Duration(milliseconds: 60),
  );
}

Finder _immediateSubmitButton() {
  return find.widgetWithText(FilledButton, 'Άμεση Καταχώρηση');
}

Finder _itemCheckboxes() {
  return find.byWidgetPredicate(
    (widget) => widget is Checkbox && widget.tristate != true,
  );
}

void main() {
  registerCallLoggerIsolatedDatabaseHooks();

  group('Lansweeper αναφορά — χαρακτηρισμός (widget)', () {
    tearDown(() async {
      await _deleteCharacterizationCalls();
    });

    testWidgets('απόδοση: εμφανίζει κλήσεις από τη βάση στη λίστα', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final reportCalls =
          await tester.runAsync(_seedRenderCalls) ?? <CallModel>[];
      expect(reportCalls, hasLength(2));

      final container = ProviderContainer(
        overrides: _lansweeperCharacterizationOverrides(
          reportCalls: reportCalls,
        ),
      );
      addTearDown(container.dispose);

      await _pumpLansweeperReportDialog(tester, container);

      expect(find.textContaining('Αναφορά Lansweeper'), findsOneWidget);
      expect(
        find.textContaining('Εκκρεμούν 2 καταχωρήσεις από 2 κλήσεις'),
        findsOneWidget,
      );
      expect(find.textContaining(_kCharRenderMarkerA), findsOneWidget);
      expect(find.textContaining(_kCharRenderMarkerB), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
    }, semanticsEnabled: false);

    testWidgets('επιλογή: η αλλαγή επιλογής ενεργοποιεί την Άμεση Καταχώρηση', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final reportCalls =
          await tester.runAsync(_seedSelectCall) ?? <CallModel>[];
      expect(reportCalls, hasLength(1));

      final container = ProviderContainer(
        overrides: _lansweeperCharacterizationOverrides(
          reportCalls: reportCalls,
        ),
      );
      addTearDown(container.dispose);

      await _pumpLansweeperReportDialog(tester, container);

      final submitButton = _immediateSubmitButton();
      expect(submitButton, findsOneWidget);
      expect(
        tester.widget<FilledButton>(submitButton).onPressed,
        isNull,
        reason: greekExpectMsg(
          'Χωρίς επιλογή η Άμεση Καταχώρηση είναι απενεργοποιημένη',
        ),
      );

      final itemBoxes = _itemCheckboxes();
      expect(itemBoxes, findsWidgets);
      await tester.tap(itemBoxes.first);
      await pumpUntilSettled(tester);

      expect(
        tester.widget<FilledButton>(submitButton).onPressed,
        isNotNull,
        reason: greekExpectMsg(
          'Με επιλεγμένη κλήση η Άμεση Καταχώρηση ενεργοποιείται',
        ),
      );
      expect(find.textContaining('Επιλεγμένες: 1'), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
    }, semanticsEnabled: false);

    testWidgets(
      'αλλαγή προβολής: οι επιλεγμένες κλήσεις και ο γραμμένος τίτλος μένουν',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final reportCalls =
            await tester.runAsync(_seedRenderCalls) ?? <CallModel>[];
        expect(reportCalls, hasLength(2));

        final container = ProviderContainer(
          overrides: _lansweeperCharacterizationOverrides(
            reportCalls: reportCalls,
          ),
        );
        addTearDown(container.dispose);

        await _pumpLansweeperReportDialog(tester, container);

        final itemBoxes = _itemCheckboxes();
        expect(itemBoxes, findsNWidgets(2));
        await tester.tap(itemBoxes.at(0));
        await pumpUntilSettled(tester);
        await tester.tap(itemBoxes.at(1));
        await pumpUntilSettled(tester);
        expect(find.textContaining('Επιλεγμένες: 2'), findsOneWidget);

        final titleField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Τίτλος',
        );
        await tester.enterText(titleField, 'Δικός μου τίτλος');
        await pumpUntilSettled(tester);

        await tester.tap(find.text('Ανά ημέρα'));
        await pumpUntilSettled(tester);

        expect(
          find.textContaining('Επιλεγμένες: 2'),
          findsOneWidget,
          reason: greekExpectMsg(
            'Η αλλαγή προβολής δεν αλλάζει ποιες κλήσεις είναι επιλεγμένες',
          ),
        );
        expect(
          tester
              .widgetList<Checkbox>(_itemCheckboxes())
              .where((box) => box.value == true),
          hasLength(2),
        );
        expect(
          find.byWidgetPredicate(
            (widget) => widget is Checkbox && widget.tristate == true,
          ),
          findsNothing,
          reason: greekExpectMsg(
            'Η ημέρα δεν έχει τικ που επιλέγει όλη την ομάδα',
          ),
        );
        expect(
          tester.widget<TextField>(titleField).controller?.text,
          'Δικός μου τίτλος',
          reason: greekExpectMsg(
            'Η αλλαγή προβολής δεν ξαναγεμίζει τη φόρμα — μένει ό,τι γράφτηκε',
          ),
        );

        // Η επιλογή προβολής είναι προσωπική ρύθμιση: επιστροφή στην
        // αφετηρία, για να μην αλλάξει την αφετηρία του επόμενου τεστ.
        await tester.tap(find.text('Ανά υπάλληλο'));
        await pumpUntilSettled(tester);
        await tester.pump(const Duration(seconds: 11));
      },
      semanticsEnabled: false,
    );

    testWidgets('η αναφορά δείχνει την ουρά, όχι τις τακτοποιημένες', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final reportCalls =
          await tester.runAsync(_seedFilterCalls) ?? <CallModel>[];
      expect(reportCalls, hasLength(3));

      final container = ProviderContainer(
        overrides: _lansweeperCharacterizationOverrides(
          reportCalls: reportCalls,
        ),
      );
      addTearDown(container.dispose);

      await _pumpLansweeperReportDialog(tester, container);

      expect(
        find.textContaining(_kCharFilterUnsent),
        findsOneWidget,
        reason: greekExpectMsg('Η ακαταχώρητη μένει να γίνει'),
      );
      expect(
        find.textContaining(_kCharFilterFailed),
        findsOneWidget,
        reason: greekExpectMsg(
          'Η αποτυχημένη θέλει την ίδια ενέργεια — μένει στην ουρά',
        ),
      );
      expect(
        find.textContaining(_kCharFilterSent),
        findsNothing,
        reason: greekExpectMsg('Η καταχωρημένη έχει τακτοποιηθεί'),
      );
      expect(
        find.textContaining('Εκκρεμούν 2 καταχωρήσεις από 3 κλήσεις'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 11));
    }, semanticsEnabled: false);

    testWidgets('δεν προσφέρεται πια σήμανση «Ακαταχώρητη» μέσα στην αναφορά', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final reportCalls =
          await tester.runAsync(_seedSelectCall) ?? <CallModel>[];

      final container = ProviderContainer(
        overrides: _lansweeperCharacterizationOverrides(
          reportCalls: reportCalls,
        ),
      );
      addTearDown(container.dispose);

      await _pumpLansweeperReportDialog(tester, container);

      // Κάθε κλήση της αναφοράς είναι ήδη ακαταχώρητη — το κουμπί θα ήταν
      // μονίμως ανενεργό. Η επαναφορά γίνεται από το Ιστορικό.
      expect(find.widgetWithText(OutlinedButton, 'Ακαταχώρητη'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Εξαίρεση'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Καταχωρημένη'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 11));
    }, semanticsEnabled: false);
  });

  // Με μία κλήση στο διάστημα η κεφαλίδα έγραφε «από 1 κλήσεις».
  test('μία κλήση σε εκκρεμότητα: «από 1 κλήση»', () {
    expect(
      lansweeperQueueSummary(queued: 1, inRange: 1, rangeTitle: 'Σήμερα'),
      'Εκκρεμεί 1 καταχώρηση από 1 κλήση',
    );
    expect(
      lansweeperQueueSummary(queued: 1, inRange: 4, rangeTitle: 'Σήμερα'),
      'Εκκρεμεί 1 καταχώρηση από 4 κλήσεις',
    );
  });
}
