// Η γραμμή «Στο ticket — Αιτών:» της φόρμας Lansweeper δεν παρουσιάζει πια
// προβληματικό αιτούντα «σαν να ήταν μια χαρά»: κόκκινο = λάθος μορφή με το
// στοχευμένο λάθος και τη συνέπεια στο tooltip, πορτοκαλί = ύποπτος τομέας.
// Ποτέ φραγμός — τον τελικό λόγο τον έχει το SearchUsers στην καταχώρηση.
//
//   flutter test test/features/history/lansweeper_sync_form_requester_marking_test.dart

import 'package:call_logger/core/services/lansweeper_requester_directory_search.dart';
import 'package:call_logger/core/widgets/spell_check_controller.dart';
import 'package:call_logger/features/history/widgets/lansweeper/lansweeper_sync_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late SpellCheckController titleController;
  late SpellCheckController notesController;
  late SpellCheckController solutionController;

  setUp(() {
    titleController = SpellCheckController();
    notesController = SpellCheckController();
    solutionController = SpellCheckController();
  });

  tearDown(() {
    titleController.dispose();
    notesController.dispose();
    solutionController.dispose();
  });

  Future<void> pumpForm(
    WidgetTester tester, {
    required String? requester,
    String? referenceDomain,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: LansweeperSyncForm(
              titleController: titleController,
              notesController: notesController,
              solutionController: solutionController,
              autoParties: (requester: requester, asset: 'PC3879'),
              referenceDomain: referenceDomain,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Tooltip lineTooltip(WidgetTester tester) {
    return tester.widget<Tooltip>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('lansweeper_auto_parties_line')),
            matching: find.byType(Tooltip),
          )
          .first,
    );
  }

  testWidgets('άκυρος αιτών → το στοχευμένο λάθος και η συνέπεια στο tooltip', (
    tester,
  ) async {
    await pumpForm(tester, requester: r'Γραφείο Λοιμώξεων gnk\loimokseis1');

    final tooltip = lineTooltip(tester);
    expect(tooltip.message, contains('λείπει το «=»'));
    expect(tooltip.message, contains('θα καταχωρηθεί χωρίς αιτούντα'));
  });

  testWidgets('έγκυρος αιτών με ύποπτο τομέα → η υποψία στο tooltip', (
    tester,
  ) async {
    await pumpForm(tester, requester: r'3gnk\TepPath1', referenceDomain: 'gnk');

    final tooltip = lineTooltip(tester);
    expect(tooltip.message, contains('«3gnk»'));
    expect(tooltip.message, contains('πιθανό τυπογραφικό'));
  });

  testWidgets('καθαρός αιτών → κανένα σήμα κινδύνου στο tooltip', (
    tester,
  ) async {
    await pumpForm(
      tester,
      requester: r'gnk\loimokseis1',
      referenceDomain: 'gnk',
    );

    final tooltip = lineTooltip(tester);
    expect(tooltip.message, isNot(contains('⚠')));
    expect(tooltip.message, contains('Συμπληρώνονται αυτόματα'));
  });

  testWidgets('χωρίς αιτούντα («—») → καμία διάγνωση, καμία σήμανση', (
    tester,
  ) async {
    await pumpForm(tester, requester: null);

    final tooltip = lineTooltip(tester);
    expect(tooltip.message, isNot(contains('⚠')));
    expect(
      find.text(
        'Στο ticket — Αιτών: — · Εξοπλισμός: PC3879',
        findRichText: true,
      ),
      findsOneWidget,
    );
  });

  group('«Χρέωση σε…» για ticket χωρίς αιτούντα', () {
    const psarra = LansweeperDirectoryMatch(
      username: r'gnk\epsarra',
      label: 'Ψαρρά Ελένη',
      departmentName: 'Πληροφορική',
      isPerson: true,
    );

    Future<List<String>> pumpWithSearch(
      WidgetTester tester, {
      String initialRequester = '',
    }) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final chosen = <String>[];
      var selected = initialRequester;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => SingleChildScrollView(
                  child: LansweeperSyncForm(
                    titleController: titleController,
                    notesController: notesController,
                    solutionController: solutionController,
                    autoParties: (
                      requester: selected.isEmpty ? null : selected,
                      asset: null,
                    ),
                    selectedRequesterUsername: selected,
                    onRequesterChanged: (value) {
                      chosen.add(value);
                      setState(() => selected = value);
                    },
                    requesterSearch: (query) =>
                        query.contains('psar') ? const [psarra] : const [],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return chosen;
    }

    testWidgets('γράφω «psar», διαλέγω την Ψαρρά → γίνεται αιτών', (
      tester,
    ) async {
      final chosen = await pumpWithSearch(tester);

      await tester.enterText(
        find.byKey(const ValueKey('lansweeper_requester_search')),
        'psar',
      );
      await tester.pump();
      await tester.tap(find.text('Ψαρρά Ελένη · Πληροφορική'));
      await tester.pumpAndSettle();

      expect(chosen, [r'gnk\epsarra']);
      expect(
        find.byKey(const ValueKey('lansweeper_requester_search')),
        findsNothing,
      );
      expect(find.text('Χρέωση σε: Ψαρρά Ελένη · Πληροφορική'), findsOneWidget);
    });

    testWidgets('το ✕ αφαιρεί τη χρέωση και φέρνει πίσω την αναζήτηση', (
      tester,
    ) async {
      final chosen = await pumpWithSearch(tester);
      await tester.enterText(
        find.byKey(const ValueKey('lansweeper_requester_search')),
        'psar',
      );
      await tester.pump();
      await tester.tap(find.text('Ψαρρά Ελένη · Πληροφορική'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Αφαίρεση — το ticket χωρίς αιτούντα'));
      await tester.pumpAndSettle();

      expect(chosen, [r'gnk\epsarra', '']);
      expect(
        find.byKey(const ValueKey('lansweeper_requester_search')),
        findsOneWidget,
      );
    });

    testWidgets('χωρίς αποτέλεσμα → το λέει, δεν αλλάζει τίποτα', (
      tester,
    ) async {
      final chosen = await pumpWithSearch(tester);
      await tester.enterText(
        find.byKey(const ValueKey('lansweeper_requester_search')),
        'zzz',
      );
      await tester.pump();

      expect(
        find.text('Κανένας με αναγνωριστικό Lansweeper δεν ταιριάζει.'),
        findsOneWidget,
      );
      expect(chosen, isEmpty);
    });

    testWidgets('ο καλών έχει ήδη αιτούντα → καμία αναζήτηση', (tester) async {
      await pumpWithSearch(tester, initialRequester: r'gnk\bio1');

      expect(
        find.byKey(const ValueKey('lansweeper_requester_search')),
        findsNothing,
      );
    });
  });
}
