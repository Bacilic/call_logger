// Δεσμευτική σειρά ολοκλήρωσης εναλλαγής βάσης.
//
//   flutter test test/core/init/database_switch_completion_test.dart

import 'package:call_logger/core/database/active_database_generation.dart';
import 'package:call_logger/core/database/database_switch_success_notice.dart';
import 'package:call_logger/core/init/database_switch_completion.dart';
import 'package:call_logger/core/services/lookup_service.dart';
import 'package:call_logger/features/calls/provider/lookup_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<WidgetRef> _pumpWidgetRef(
  WidgetTester tester,
  ProviderContainer container,
) async {
  late WidgetRef widgetRef;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) {
            widgetRef = ref;
            return const SizedBox.shrink();
          },
        ),
      ),
    ),
  );
  return widgetRef;
}

ProviderContainer _containerWithFastLookup() {
  return ProviderContainer(
    overrides: [
      lookupServiceProvider.overrideWith(
        (ref) async => LookupLoadResult(service: LookupService.instance),
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const path = r'C:\data\switched.db';

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    debugDatabaseSwitchCompletionSteps = <String>[];
  });

  tearDown(() {
    debugDatabaseSwitchCompletionSteps = null;
  });

  testWidgets(
    'σειρά βημάτων: session → lifecycle → caches → appInit → ειδοποίηση',
    (tester) async {
      final container = _containerWithFastLookup();
      addTearDown(container.dispose);
      final ref = await _pumpWidgetRef(tester, container);

      await completeDatabaseSwitch(
        ref: ref,
        path: path,
        hooks: DatabaseSwitchCompletionHooks(
          onSessionStateUpdated: (_) async {},
          onLifecycleChanged: () async {},
        ),
      );
      await tester.pump();

      expect(debugDatabaseSwitchCompletionSteps, [
        'restoreConfiguredPath',
        'onSessionStateUpdated',
        'onLifecycleChanged',
        'invalidateCaches',
        'invalidateAppInit',
        'successNotice',
      ]);
      expect(
        container.read(databaseSwitchSuccessNoticeProvider),
        databaseSwitchSuccessMessage(path),
      );
    },
  );

  testWidgets('η εκκαθάριση caches ΔΕΝ προηγείται του onLifecycleChanged', (
    tester,
  ) async {
    final container = _containerWithFastLookup();
    addTearDown(container.dispose);
    final ref = await _pumpWidgetRef(tester, container);

    await completeDatabaseSwitch(
      ref: ref,
      path: path,
      hooks: DatabaseSwitchCompletionHooks(
        onSessionStateUpdated: (_) async {},
        onLifecycleChanged: () async {},
      ),
    );
    await tester.pump();

    final steps = debugDatabaseSwitchCompletionSteps!;
    final lifecycleIndex = steps.indexOf('onLifecycleChanged');
    final cachesIndex = steps.indexOf('invalidateCaches');
    expect(lifecycleIndex, isNonNegative);
    expect(cachesIndex, isNonNegative);
    expect(
      cachesIndex,
      greaterThan(lifecycleIndex),
      reason: 'Η αντιστροφή caches→lifecycle ήταν το σφάλμα της δημιουργίας νέας βάσης',
    );

    final restoreIndex = steps.indexOf('restoreConfiguredPath');
    expect(restoreIndex, isNonNegative);
    expect(
      restoreIndex,
      lessThan(lifecycleIndex),
      reason:
          'Η αποδέσμευση της δοκιμαστικής βάσης πρέπει να προηγείται κάθε '
          'ανοίγματος· αλλιώς η νέα διαδρομή αγνοείται και το κίτρινο '
          '«ΛΕΙΤΟΥΡΓΙΑ ΑΝΑΠΤΥΞΗΣ» μένει κολλημένο',
    );
  });

  testWidgets(
    'showSuccessNotice: false — χωρίς ειδοποίηση, τα υπόλοιπα βήματα τρέχουν',
    (tester) async {
      final container = _containerWithFastLookup();
      addTearDown(container.dispose);
      final ref = await _pumpWidgetRef(tester, container);

      await completeDatabaseSwitch(
        ref: ref,
        path: path,
        showSuccessNotice: false,
        hooks: DatabaseSwitchCompletionHooks(
          onSessionStateUpdated: (_) async {},
          onLifecycleChanged: () async {},
        ),
      );
      await tester.pump();

      expect(debugDatabaseSwitchCompletionSteps, [
        'restoreConfiguredPath',
        'onSessionStateUpdated',
        'onLifecycleChanged',
        'invalidateCaches',
        'invalidateAppInit',
      ]);
      expect(container.read(databaseSwitchSuccessNoticeProvider), isNull);
    },
  );

  testWidgets('hooks: null — το συμβόλαιο τηρείται χωρίς υποχρεωτική οθόνη', (
    tester,
  ) async {
    final container = _containerWithFastLookup();
    addTearDown(container.dispose);
    final ref = await _pumpWidgetRef(tester, container);

    await completeDatabaseSwitch(ref: ref, path: path, hooks: null);
    await tester.pump();

    expect(debugDatabaseSwitchCompletionSteps, [
      'restoreConfiguredPath',
      'onSessionStateUpdated',
      'onLifecycleChanged',
      'invalidateCaches',
      'invalidateAppInit',
      'successNotice',
    ]);
    expect(
      container.read(databaseSwitchSuccessNoticeProvider),
      databaseSwitchSuccessMessage(path),
    );
  });

  testWidgets(
    'η οθόνη που ξεκίνησε την αλλαγή κλείνει όσο ανοίγει η νέα βάση: τα '
    'δεδομένα της παλιάς βάσης καθαρίζονται και η ειδοποίηση φτάνει',
    (tester) async {
      final container = _containerWithFastLookup();
      addTearDown(container.dispose);
      final screenOpen = ValueNotifier<bool>(true);
      addTearDown(screenOpen.dispose);
      late WidgetRef screenRef;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: ValueListenableBuilder<bool>(
              valueListenable: screenOpen,
              builder: (_, open, _) => open
                  ? Consumer(
                      builder: (context, ref, _) {
                        screenRef = ref;
                        return const SizedBox.shrink();
                      },
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      );
      final generationBefore = container.read(activeDatabaseGenerationProvider);

      await completeDatabaseSwitch(
        ref: screenRef,
        path: path,
        hooks: DatabaseSwitchCompletionHooks(
          onLifecycleChanged: () async {
            // Ο χρήστης κλείνει το παράθυρο όσο ξανανοίγει η βάση.
            screenOpen.value = false;
            await tester.pump();
          },
        ),
      );
      await tester.pump();

      expect(
        container.read(activeDatabaseGenerationProvider),
        greaterThan(generationBefore),
        reason: 'χωρίς καθαρισμό οι οθόνες κρατούν δεδομένα της παλιάς βάσης',
      );
      expect(
        container.read(databaseSwitchSuccessNoticeProvider),
        databaseSwitchSuccessMessage(path),
      );
    },
  );
}
