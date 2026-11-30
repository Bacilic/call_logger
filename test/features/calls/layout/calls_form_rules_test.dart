// Widget tests: κανόνες φόρμας κλήσης.
//
// ΚΑΝΟΝΑΣ 1: Οι σημειώσεις είναι αυτόνομο «χαρτί» — ΔΕΝ ντύνονται με
//   κάρτα/τίτλο («Στοιχεία κλήσης» δεν υπάρχει πουθενά).
// ΚΑΝΟΝΑΣ 2: Το τικ «Εκκρεμότητα» ζει ΜΟΝΙΜΑ μέσα στο χαρτί σημειώσεων.
// ΚΑΝΟΝΑΣ 3: Κατηγορία + χρονόμετρο + «Καταγραφή» = ίδια γραμμή (ένα widget).
//
//   flutter test test/features/calls/layout/calls_form_rules_test.dart

import 'package:call_logger/features/calls/provider/lookup_provider.dart';
import 'package:call_logger/features/calls/screens/widgets/call_status_bar.dart';
import 'package:call_logger/features/calls/screens/widgets/category_autocomplete_field.dart';
import 'package:call_logger/features/calls/screens/widgets/notes_sticky_field.dart';
import 'package:call_logger/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_reporter.dart';
import '../../../test_setup.dart';

Future<void> _pumpExpandedCallsScreen(WidgetTester tester) async {
  tester.view.physicalSize = const Size(2000, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.runAsync(() async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: callLoggerTestProviderOverrides(),
        child: const MyApp(showStartupScreens: false),
      ),
    );
    await tester.pump();
    await pumpUntilSettledLong(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await container.read(lookupServiceProvider.future);
  });

  final phoneField = callLoggerPhoneTextField();
  await tester.tap(phoneField);
  await pumpUntilSettled(tester);
  await tester.enterText(phoneField, kTestPhoneDigits);
  await tester.pump();
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump(const Duration(milliseconds: 300));
  await pumpUntilSettled(
    tester,
    steps: 40,
    step: const Duration(milliseconds: 60),
  );
}

void main() {
  registerCallLoggerIsolatedDatabaseHooks();

  test('προτάσεις κατηγοριών: κεφαλαία, τόνοι και σύμβολα δεν μετρούν', () {
    const all = ['Nexus', 'Εκτυπωτής', 'email', 'RIS-PACS'];
    for (final query in ['ΕΚΤΥΠΩΤΗΣ', 'εκτυπωτης', 'κτύπ']) {
      expect(categoryOptionsMatching(all, query), ['Εκτυπωτής']);
    }
    expect(categoryOptionsMatching(all, 'rispacs'), ['RIS-PACS']);
    expect(categoryOptionsMatching(all, 'xyz'), isEmpty);
    expect(categoryOptionsMatching(all, '  '), hasLength(4));
  });

  group('κανόνες φόρμας κλήσης', () {
    testWidgets(
      'το τικ Εκκρεμότητα ζει μέσα στο χαρτί σημειώσεων — χωρίς κάρτα-τίτλο',
      (tester) async {
        await _pumpExpandedCallsScreen(tester);

        expect(find.byType(NotesStickyField), findsOneWidget);

        // ΚΑΝΟΝΑΣ 2: τικ + ετικέτα μέσα στο post-it.
        expect(
          find.descendant(
            of: find.byType(NotesStickyField),
            matching: find.byType(Checkbox),
          ),
          findsOneWidget,
          reason: greekExpectMsg(
            'Το τικ Εκκρεμότητας πρέπει να βρίσκεται μέσα στο χαρτί σημειώσεων',
          ),
        );
        expect(
          find.descendant(
            of: find.byType(NotesStickyField),
            matching: find.text('Εκκρεμότητα'),
          ),
          findsOneWidget,
          reason: greekExpectMsg(
            'Η ετικέτα «Εκκρεμότητα» πρέπει να βρίσκεται μέσα στο χαρτί',
          ),
        );

        // ΚΑΝΟΝΑΣ 1: το χαρτί δεν ντύνεται με κάρτα-τίτλο.
        expect(
          find.text('Στοιχεία κλήσης'),
          findsNothing,
          reason: greekExpectMsg(
            'Οι σημειώσεις είναι αυτόνομο χαρτί — καμία κάρτα «Στοιχεία κλήσης»',
          ),
        );
        expect(
          find.ancestor(
            of: find.byType(NotesStickyField),
            matching: find.byType(Card),
          ),
          findsNothing,
          reason: greekExpectMsg(
            'Το χαρτί σημειώσεων δεν πρέπει να φιλοξενείται μέσα σε Card',
          ),
        );
        await tester.pump(const Duration(seconds: 11));
      },
      semanticsEnabled: false,
    );

    testWidgets('με άδειες σημειώσεις το τικ Εκκρεμότητας είναι ανενεργό', (
      tester,
    ) async {
      await _pumpExpandedCallsScreen(tester);

      final checkbox = tester.widget<Checkbox>(
        find.descendant(
          of: find.byType(NotesStickyField),
          matching: find.byType(Checkbox),
        ),
      );
      expect(
        checkbox.onChanged,
        isNull,
        reason: greekExpectMsg(
          'Χωρίς σημειώσεις δεν επιτρέπεται εκκρεμότητα (τικ ανενεργό)',
        ),
      );
      await tester.pump(const Duration(seconds: 11));
    }, semanticsEnabled: false);

    testWidgets(
      'κατηγορία, χρονόμετρο και Καταγραφή μοιράζονται την ίδια γραμμή',
      (tester) async {
        await _pumpExpandedCallsScreen(tester);

        expect(find.byType(CategoryAutocompleteField), findsOneWidget);

        // ΚΑΝΟΝΑΣ 3: χρονόμετρο (CallStatusBar) και κουμπί «Καταγραφή»
        // μοιράζονται την ΙΔΙΑ ΟΠΤΙΚΗ ΓΡΑΜΜΗ με την κατηγορία.
        //
        // Ελέγχεται με κατακόρυφη ευθυγράμμιση και ΟΧΙ με κοινό γονέα `Row`: η
        // διάταξη φωλιάζει σκόπιμα εσωτερική `Row` (κατηγορία + χρονόμετρο) μέσα
        // σε `Expanded`, ώστε να είναι δομικά αδύνατη η υπερχείλιση. Ο κανόνας
        // που προστατεύουμε είναι οπτικός, οπότε και ο έλεγχος οφείλει να είναι
        // οπτικός — αλλιώς κάθε αθώα αλλαγή φωλιάσματος τον σπάει.
        final submitFinder = find.widgetWithText(ElevatedButton, 'Καταγραφή');
        expect(find.byType(CallStatusBar), findsOneWidget);
        expect(submitFinder, findsOneWidget);

        final categoryY = tester
            .getCenter(find.byType(CategoryAutocompleteField))
            .dy;
        // Ανοχή αρκετά μικρή ώστε δεύτερη γραμμή (απόσταση ≈ 60 px και πάνω) να
        // κοκκινίζει, αρκετά μεγάλη ώστε να αντέχει διαφορετικά ύψη widget.
        const sameLineTolerance = 24.0;

        expect(
          tester.getCenter(find.byType(CallStatusBar)).dy,
          closeTo(categoryY, sameLineTolerance),
          reason: greekExpectMsg(
            'Το χρονόμετρο πρέπει να είναι στην ίδια γραμμή με την κατηγορία',
          ),
        );
        expect(
          tester.getCenter(submitFinder).dy,
          closeTo(categoryY, sameLineTolerance),
          reason: greekExpectMsg(
            'Το κουμπί «Καταγραφή» πρέπει να είναι στην ίδια γραμμή με την κατηγορία',
          ),
        );
        await tester.pump(const Duration(seconds: 11));
      },
      semanticsEnabled: false,
    );

    testWidgets(
      'η γραμμή κατηγορίας απλώνεται στο πλάτος του μπλοκ σημειώσεων',
      (tester) async {
        await _pumpExpandedCallsScreen(tester);

        final notesRect = tester.getRect(find.byType(NotesStickyField));
        final categoryRowRect = tester.getRect(
          find
              .ancestor(
                of: find.byType(CategoryAutocompleteField),
                matching: find.byType(Row),
              )
              .first,
        );

        // Το χαρτί παίρνει τον χώρο του με οροφή ~700px.
        expect(
          notesRect.width,
          lessThanOrEqualTo(700 + 4),
          reason: greekExpectMsg(
            'Το χαρτί σημειώσεων δεν πρέπει να ξεπερνά το όριο ~700px',
          ),
        );
        expect(
          notesRect.width,
          greaterThan(500),
          reason: greekExpectMsg(
            'Σε ευρύ viewport το χαρτί πρέπει να παίρνει τον ελεύθερο χώρο '
            '(βρέθηκε ${notesRect.width.toStringAsFixed(1)}px)',
          ),
        );

        // Η γραμμή κατηγορίας ευθυγραμμίζεται με τις άκρες του μπλοκ.
        expect(
          (categoryRowRect.left - notesRect.left).abs(),
          lessThan(4),
          reason: greekExpectMsg(
            'Η γραμμή κατηγορίας πρέπει να ξεκινά στην αριστερή άκρη του χαρτιού',
          ),
        );
        expect(
          categoryRowRect.right,
          greaterThanOrEqualTo(notesRect.right - 4),
          reason: greekExpectMsg(
            'Η γραμμή κατηγορίας πρέπει να φτάνει τουλάχιστον ως τη δεξιά '
            'άκρη του χαρτιού (κανόνας: καταλαμβάνει τον χώρο του μπλοκ)',
          ),
        );
        await tester.pump(const Duration(seconds: 11));
      },
      semanticsEnabled: false,
    );
  });
}
