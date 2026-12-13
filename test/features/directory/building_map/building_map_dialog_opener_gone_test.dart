// Ο χάρτης κτιρίου κλείνει ομαλά ακόμη κι όταν η οθόνη που τον άνοιξε έχει
// ήδη φύγει (π.χ. ο χρήστης πήγε στις Κλήσεις ενώ ο χάρτης ήταν ανοιχτός).
//
// Πριν από τη διόρθωση, το κλείσιμο έριχνε την εφαρμογή στην οθόνη σφάλματος
// («Using "ref" when a widget is about to or has been unmounted») και η
// Γρήγορη καταγραφή έμενε κλειδωμένη.
//
//   flutter test test/features/directory/building_map/building_map_dialog_opener_gone_test.dart

import 'dart:io';

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/providers/quick_call_providers.dart';
import 'package:call_logger/features/directory/building_map/screens/building_map_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_setup.dart';

void main() {
  setUpAll(() async {
    initSqfliteFfiForTests();
    final dir = await Directory.systemTemp.createTemp('building_map_opener_');
    await DatabaseHelper.bindTestDatabaseFile('${dir.path}/opener.db');
  });

  setUp(() async {
    await seedIsolatedTestDatabase();
  });

  tearDownAll(() async {
    await releaseCallLoggerTestDatabase();
  });

  testWidgets(
    'η οθόνη που άνοιξε τον χάρτη φεύγει όσο είναι ανοιχτός: το κλείσιμο '
    'ολοκληρώνεται χωρίς σφάλμα και ξεκλειδώνει τη Γρήγορη καταγραφή',
    (tester) async {
      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      final navigatorKey = GlobalKey<NavigatorState>();
      final showOpener = ValueNotifier<bool>(true);
      addTearDown(showOpener.dispose);
      Future<void>? opened;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navigatorKey,
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: showOpener,
                builder: (_, show, _) => show
                    ? Consumer(
                        builder: (context, ref, _) => TextButton(
                          onPressed: () {
                            opened = showBuildingMapDialog(context, ref);
                          },
                          child: const Text('Άνοιγμα χάρτη'),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Άνοιγμα χάρτη'));
      await tester.pump();
      await tester.pump();
      expect(opened, isNotNull);

      // Ενώ ο χάρτης κάθεται από πάνω, η οθόνη που τον άνοιξε φεύγει.
      container
          .read(buildingMapQuickCallBlockedProvider.notifier)
          .setBlocked(true);
      showOpener.value = false;
      await tester.pump();

      navigatorKey.currentState!.pop();
      await tester.pump();
      await tester.pump();

      await expectLater(
        opened!,
        completes,
        reason: 'το κλείσιμο του χάρτη δεν πρέπει να σκάει',
      );
      expect(
        container.read(buildingMapQuickCallBlockedProvider),
        isFalse,
        reason: 'η Γρήγορη καταγραφή ξεκλειδώνει με το κλείσιμο του χάρτη',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      // Οι χρονοδιακόπτες του χάρτη (φόρτωση ορόφων, ανανέωση) τελειώνουν.
      await tester.pump(const Duration(seconds: 10));
    },
  );
}
