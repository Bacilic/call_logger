import 'package:call_logger/features/directory/models/category_model.dart';
import 'package:call_logger/features/directory/providers/category_directory_provider.dart';
import 'package:call_logger/features/directory/screens/widgets/category_form_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:call_logger/features/directory/screens/widgets/category_undo_snackbar.dart';

/// Η αποθήκευση «βρίσκει» πάντα διαγραμμένη κατηγορία με το ίδιο όνομα και την
/// επαναφέρει — χωρίς βάση.
class _RestoringNotifier extends CategoryDirectoryNotifier {
  @override
  Future<bool> addCategory(String name) async => true;
}

/// Η αποθήκευση απορρίπτεται — όπως όταν η κατηγορία υπάρχει ήδη.
class _RejectingNotifier extends CategoryDirectoryNotifier {
  @override
  Future<bool> addCategory(String name) async =>
      throw StateError('Υπάρχει ήδη κατηγορία «$name».');
}

Future<void> _openDialog(
  WidgetTester tester,
  CategoryModel? initial, {
  CategoryDirectoryNotifier? notifier,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => CategoryFormDialog.show(
              context,
              initialCategory: initial,
              notifier: notifier ?? _RestoringNotifier(),
            ),
            child: const Text('Άνοιγμα'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Άνοιγμα'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'νέα κατηγορία που επαναφέρει διαγραμμένη: το παράθυρο κλείνει και το μήνυμα φαίνεται στην οθόνη από κάτω',
    (tester) async {
      await _openDialog(tester, null);

      await tester.enterText(find.byType(TextField), 'Εκτυπωτές');
      await tester.pump();
      await tester.tap(find.text('Αποθήκευση'));
      await tester.pumpAndSettle();

      expect(find.byType(CategoryFormDialog), findsNothing);
      expect(
        find.text(kCategoryRestoredFromDeletedUserMessage),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'επεξεργασία με «Νέα κατηγορία» που επαναφέρει διαγραμμένη: το παράθυρο κλείνει και το μήνυμα φαίνεται στην οθόνη από κάτω',
    (tester) async {
      await _openDialog(tester, CategoryModel(id: 7, name: 'Δίκτυο'));

      await tester.enterText(find.byType(TextField), 'Εκτυπωτές');
      await tester.pump();
      await tester.tap(find.text('Αποθήκευση'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Νέα κατηγορία'));
      await tester.pumpAndSettle();

      expect(find.byType(CategoryFormDialog), findsNothing);
      expect(
        find.text(kCategoryRestoredFromDeletedUserMessage),
        findsOneWidget,
      );
    },
  );
  // Το Δ4 (Esc που ρωτά) έβγαλε το μήνυμα απόρριψης πίσω από το σκούρο φόντο.
  testWidgets(
    'απόρριψη αποθήκευσης: το μήνυμα φαίνεται μέσα στο παράθυρο, που μένει ανοιχτό',
    (tester) async {
      await _openDialog(tester, null, notifier: _RejectingNotifier());
      await tester.enterText(find.byType(TextField), 'Δίκτυο');
      await tester.pump();

      await tester.tap(find.text('Αποθήκευση'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(CategoryFormDialog),
          matching: find.textContaining('Υπάρχει ήδη κατηγορία'),
        ),
        findsOneWidget,
      );
    },
  );

  group('έξοδος με γραμμένο όνομα (ανοίγοντας όπως η καρτέλα Κατηγορίες)', () {
    testWidgets('το Esc ρωτά πριν κλείσει', (tester) async {
      await _openDialog(tester, null);
      await tester.enterText(find.byType(TextField), 'ZT Δοκιμή');
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.text('Μη αποθηκευμένες αλλαγές'), findsOneWidget);
      expect(find.byType(CategoryFormDialog), findsOneWidget);
    });

    testWidgets('το κλικ έξω ρωτά πριν κλείσει', (tester) async {
      await _openDialog(tester, null);
      await tester.enterText(find.byType(TextField), 'ZT Δοκιμή');
      await tester.pump();

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(find.text('Μη αποθηκευμένες αλλαγές'), findsOneWidget);
      expect(find.byType(CategoryFormDialog), findsOneWidget);
    });

    testWidgets('χωρίς γραμμένο όνομα, το Esc κλείνει χωρίς ερώτηση', (
      tester,
    ) async {
      await _openDialog(tester, null);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.text('Μη αποθηκευμένες αλλαγές'), findsNothing);
      expect(find.byType(CategoryFormDialog), findsNothing);
    });
  });
}
