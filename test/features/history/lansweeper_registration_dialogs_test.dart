// Widget test: dialogs απόφασης καταχώρησης Lansweeper.
//
//   flutter test test/features/history/lansweeper_registration_dialogs_test.dart

import 'package:call_logger/features/history/widgets/lansweeper/lansweeper_registration_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_reporter.dart';
import '../../test_setup.dart';
import 'lansweeper_ticket_link_finders.dart';

Future<void> _pumpDialogHost(
  WidgetTester tester, {
  required Future<void> Function(BuildContext context) onOpen,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) {
            return FilledButton(
              onPressed: () => onOpen(context),
              child: const Text('Άνοιγμα'),
            );
          },
        ),
      ),
    ),
  );
}

Finder _dialogButton(String label) {
  return find.descendant(
    of: find.byType(AlertDialog),
    matching: find.text(label),
  );
}

Future<void> _openDialog(WidgetTester tester) async {
  await tester.tap(find.text('Άνοιγμα'));
  await pumpUntilSettled(tester);
}

Future<void> _closeDialogAction(WidgetTester tester, String label) async {
  await tester.tap(_dialogButton(label));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  group('showLansweeperResubmitConfirmDialog', () {
    testWidgets('«Συνέχεια» δίνει true', (tester) async {
      bool? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperResubmitConfirmDialog(context);
        },
      );
      await _openDialog(tester);

      expect(find.text('Επαναϋποβολή'), findsOneWidget);
      await tester.tap(find.text('Συνέχεια'));
      await pumpUntilSettled(tester);

      expect(result, isTrue);
    });

    testWidgets('«Άκυρο» δίνει false', (tester) async {
      bool? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperResubmitConfirmDialog(context);
        },
      );
      await _openDialog(tester);

      await tester.tap(find.text('Άκυρο'));
      await pumpUntilSettled(tester);

      expect(result, isFalse);
    });
  });

  group('showLansweeperTicketNotFoundDialog', () {
    testWidgets('«Νέο αίτημα» δίνει true', (tester) async {
      bool? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperTicketNotFoundDialog(
            context,
            ticketId: '18151',
          );
        },
      );
      await _openDialog(tester);

      expect(find.text('Το αίτημα δεν βρέθηκε'), findsOneWidget);
      await tester.tap(find.text('Νέο αίτημα'));
      await pumpUntilSettled(tester);

      expect(result, isTrue);
    });

    testWidgets('«Όχι» δίνει false', (tester) async {
      bool? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperTicketNotFoundDialog(
            context,
            ticketId: '18151',
          );
        },
      );
      await _openDialog(tester);

      await tester.tap(find.text('Όχι'));
      await pumpUntilSettled(tester);

      expect(result, isFalse);
    });
  });

  group('σύνδεσμος ticket στους διαλόγους απόφασης', () {
    // Και στους δύο ο χρήστης καλείται να αποφασίσει ΓΙΑ αυτό το ticket, οπότε
    // ο αριθμός πρέπει να το ανοίγει: αλλιώς αποφασίζει στα τυφλά.
    const template = 'https://lansweeper.local/ticket.aspx?tid={tid}';

    testWidgets('«Ακαταχώρητη κλήση»: ο αριθμός ανοίγει το ticket', (
      tester,
    ) async {
      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          await showLansweeperUnsentTicketChoiceDialog(
            context,
            storedTicket: '17132',
            ticketViewUrlTemplate: template,
          );
        },
      );
      await _openDialog(tester);

      expect(
        ticketRendersAsTappableLink(tester, '#17132'),
        isTrue,
        reason: greekExpectMsg(
          'Ο χρήστης αποφασίζει ΓΙΑ αυτό το ticket — πρέπει να το ανοίγει',
        ),
      );
      expect(find.textContaining('#17132'), findsOneWidget);

      await _closeDialogAction(tester, 'Άκυρο');
    });

    testWidgets('«Ίδιο Ticket ID»: ο αριθμός ανοίγει το ticket', (
      tester,
    ) async {
      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          await showLansweeperDuplicateTicketDialog(
            context,
            count: 2,
            ticketId: '17132',
            ticketViewUrlTemplate: template,
          );
        },
      );
      await _openDialog(tester);

      expect(
        ticketRendersAsTappableLink(tester, '#17132'),
        isTrue,
        reason: greekExpectMsg(
          'Ο χρήστης αποφασίζει ΓΙΑ αυτό το ticket — πρέπει να το ανοίγει',
        ),
      );
      expect(
        find.textContaining('Υπάρχουν 2 άλλες κλήσεις'),
        findsOneWidget,
        reason: greekExpectMsg('Το υπόλοιπο κείμενο μένει ανέπαφο'),
      );

      await _closeDialogAction(tester, 'Άκυρο');
    });

    testWidgets('χωρίς ρυθμισμένο URL, ο αριθμός μένει ορατός χωρίς σύνδεσμο', (
      tester,
    ) async {
      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          await showLansweeperDuplicateTicketDialog(
            context,
            count: 1,
            ticketId: '17132',
          );
        },
      );
      await _openDialog(tester);

      expect(ticketRendersAsTappableLink(tester, '#17132'), isFalse);
      expect(
        find.textContaining('#17132'),
        findsOneWidget,
        reason: greekExpectMsg(
          'Χωρίς ρύθμιση URL ο αριθμός παραμένει η χρήσιμη πληροφορία',
        ),
      );

      await _closeDialogAction(tester, 'Άκυρο');
    });
  });

  group('showLansweeperUnsentTicketChoiceDialog', () {
    testWidgets('εμφανίζει storedTicket και το «Νέο αίτημα» δίνει clear', (
      tester,
    ) async {
      UnsentTicketChoice? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperUnsentTicketChoiceDialog(
            context,
            storedTicket: '17132',
          );
        },
      );
      await _openDialog(tester);

      expect(find.text('Ακαταχώρητη κλήση'), findsOneWidget);
      expect(find.textContaining('#17132'), findsOneWidget);

      await tester.tap(find.text('Νέο αίτημα'));
      await pumpUntilSettled(tester);

      expect(result, UnsentTicketChoice.clear);
    });

    testWidgets('«Ίδιο αίτημα» δίνει retain', (tester) async {
      UnsentTicketChoice? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperUnsentTicketChoiceDialog(
            context,
            storedTicket: '999',
          );
        },
      );
      await _openDialog(tester);

      await tester.tap(find.text('Ίδιο αίτημα (999)'));
      await pumpUntilSettled(tester);

      expect(result, UnsentTicketChoice.retain);
    });

    testWidgets('«Άκυρο» δίνει cancel', (tester) async {
      UnsentTicketChoice? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperUnsentTicketChoiceDialog(
            context,
            storedTicket: '999',
          );
        },
      );
      await _openDialog(tester);

      await tester.tap(find.text('Άκυρο'));
      await pumpUntilSettled(tester);

      expect(result, UnsentTicketChoice.cancel);
    });
  });

  group('showLansweeperDuplicateTicketDialog', () {
    testWidgets('count=1: «άλλη κλήση» και «Πρόσθεση» -> proceed', (
      tester,
    ) async {
      DuplicateTicketAction? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperDuplicateTicketDialog(
            context,
            count: 1,
            ticketId: '555',
          );
        },
      );
      await _openDialog(tester);

      expect(find.text('Ίδιο Ticket ID'), findsOneWidget);
      expect(find.textContaining('1 άλλη κλήση'), findsOneWidget);
      expect(find.textContaining('#555'), findsOneWidget);

      await tester.tap(find.text('Πρόσθεση'));
      await pumpUntilSettled(tester);

      expect(result, DuplicateTicketAction.proceed);
    });

    testWidgets('count=3: «άλλες κλήσεις» και «Αλλαγή id» -> changeId', (
      tester,
    ) async {
      DuplicateTicketAction? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperDuplicateTicketDialog(
            context,
            count: 3,
            ticketId: '777',
          );
        },
      );
      await _openDialog(tester);

      expect(find.textContaining('3 άλλες κλήσεις'), findsOneWidget);

      await tester.tap(find.text('Αλλαγή id'));
      await pumpUntilSettled(tester);

      expect(result, DuplicateTicketAction.changeId);
    });

    testWidgets('«Άκυρο» δίνει cancel', (tester) async {
      DuplicateTicketAction? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperDuplicateTicketDialog(
            context,
            count: 2,
            ticketId: '888',
          );
        },
      );
      await _openDialog(tester);

      await tester.tap(find.text('Άκυρο'));
      await pumpUntilSettled(tester);

      expect(result, DuplicateTicketAction.cancel);
    });
  });

  group('showLansweeperOptionalTicketIdDialog', () {
    testWidgets('εμφανίζει prefilled και subtitle όταν δοθεί', (tester) async {
      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          await showLansweeperOptionalTicketIdDialog(
            context,
            prefilled: '17132',
            title: 'Ticket Lansweeper',
            subtitle: 'Υπότιτλος δοκιμής',
          );
        },
      );
      await _openDialog(tester);

      expect(find.text('Ticket Lansweeper'), findsOneWidget);
      expect(find.text('Υπότιτλος δοκιμής'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        '17132',
      );

      await _closeDialogAction(tester, 'Άκυρο');
    });

    testWidgets('ο αριθμός αιτήματος δέχεται μόνο ψηφία', (tester) async {
      String? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperOptionalTicketIdDialog(
            context,
            prefilled: '',
            title: 'Ticket Lansweeper',
          );
        },
      );
      await _openDialog(tester);

      await tester.enterText(find.byType(TextField), '17.132abc');
      await _closeDialogAction(tester, 'Αποθήκευση');

      expect(result, '17132');
    });

    testWidgets('«Αποθήκευση» επιστρέφει trimmed ticketId', (tester) async {
      String? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperOptionalTicketIdDialog(
            context,
            prefilled: '',
            title: 'Ticket Lansweeper',
          );
        },
      );
      await _openDialog(tester);

      await tester.enterText(find.byType(TextField), '  17132  ');
      await _closeDialogAction(tester, 'Αποθήκευση');

      expect(result, '17132');
    });

    testWidgets('«Άκυρο» επιστρέφει null', (tester) async {
      String? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperOptionalTicketIdDialog(
            context,
            prefilled: '999',
            title: 'Ticket Lansweeper',
          );
        },
      );
      await _openDialog(tester);

      await _closeDialogAction(tester, 'Άκυρο');

      expect(result, isNull);
    });
  });

  group('showLansweeperManualMarkDialog', () {
    testWidgets('ο αριθμός αιτήματος δέχεται μόνο ψηφία', (tester) async {
      ({String ticketId, String comment})? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperManualMarkDialog(
            context,
            initialTicket: '',
          );
        },
      );
      await _openDialog(tester);

      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), 'abc');
      await _closeDialogAction(tester, 'Αποθήκευση');

      expect(result?.ticketId, '', reason: 'το κενό μένει δεκτό');
    });

    testWidgets('«Αποθήκευση» δίνει trimmed ticketId και raw comment', (
      tester,
    ) async {
      ({String ticketId, String comment})? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperManualMarkDialog(
            context,
            initialTicket: '100',
          );
        },
      );
      await _openDialog(tester);

      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '  555  ');
      await tester.enterText(fields.at(1), '  σχόλιο με κενά  ');
      await _closeDialogAction(tester, 'Αποθήκευση');

      expect(result?.ticketId, '555');
      expect(result?.comment, '  σχόλιο με κενά  ');
    });

    testWidgets('«Άκυρο» επιστρέφει null', (tester) async {
      ({String ticketId, String comment})? result;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showLansweeperManualMarkDialog(
            context,
            initialTicket: '100',
          );
        },
      );
      await _openDialog(tester);

      await _closeDialogAction(tester, 'Άκυρο');

      expect(result, isNull);
    });
  });

  group('showLansweeperFailureReportDialog', () {
    testWidgets(
      'εμφανίζει reportText και «Αντιγραφή αναφοράς» καλεί onCopied',
      (tester) async {
        var copied = false;
        var completed = false;

        await _pumpDialogHost(
          tester,
          onOpen: (context) async {
            await showLansweeperFailureReportDialog(
              context,
              reportText: 'Αναλυτική αναφορά σφάλματος',
              onCopied: () => copied = true,
            );
            completed = true;
          },
        );
        await _openDialog(tester);

        expect(
          find.textContaining('Αναλυτική αναφορά σφάλματος'),
          findsOneWidget,
        );

        await tester.runAsync(() async {
          await tester.tap(_dialogButton('Αντιγραφή αναφοράς'));
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await tester.pump();

        expect(copied, isTrue);
        expect(completed, isFalse);
      },
    );

    testWidgets('«Κλείσιμο» ολοκληρώνει το Future', (tester) async {
      var completed = false;

      await _pumpDialogHost(
        tester,
        onOpen: (context) async {
          await showLansweeperFailureReportDialog(
            context,
            reportText: 'Σφάλμα API',
            onCopied: () {},
          );
          completed = true;
        },
      );
      await _openDialog(tester);

      await _closeDialogAction(tester, 'Κλείσιμο');

      expect(completed, isTrue);
    });
  });
}
