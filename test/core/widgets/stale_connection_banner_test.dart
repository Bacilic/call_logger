// Η λωρίδα της νεκρής σύνδεσης: η λέξη «Επανεκκινήστε» κάνει την επανεκκίνηση,
// η λέξη «Επανασύνδεση» την επανασύνδεση.
//
//   flutter test test/core/widgets/stale_connection_banner_test.dart

import 'package:call_logger/core/widgets/stale_connection_banner.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(
  Future<void> Function() onRestart, {
  Future<bool> Function()? onReconnect,
}) => ProviderScope(
  child: MaterialApp(
    home: Scaffold(
      body: StaleConnectionBanner(
        onRestart: onRestart,
        onReconnect: onReconnect,
      ),
    ),
  ),
);

void main() {
  testWidgets('το κλικ στο «Επανεκκινήστε» επανεκκινεί την εφαρμογή', (
    tester,
  ) async {
    var restarts = 0;
    await tester.pumpWidget(_host(() async => restarts++));

    await tester.tapOnText(find.textRange.ofSubstring('Επανεκκινήστε'));
    await tester.pump();

    expect(restarts, 1);
  });

  testWidgets('το κλικ αλλού στη λωρίδα δεν επανεκκινεί', (tester) async {
    var restarts = 0;
    await tester.pumpWidget(_host(() async => restarts++));

    await tester.tapOnText(find.textRange.ofSubstring('φταίει η σύνδεση'));
    await tester.pump();

    expect(restarts, 0);
  });

  testWidgets('αποτυχημένη επανεκκίνηση λέει τι να κάνει ο χειριστής', (
    tester,
  ) async {
    // Αν η νέα εφαρμογή δεν ξεκινήσει, η τρέχουσα δεν κλείνει — και ο
    // χειριστής πρέπει να μάθει ότι το κλικ δεν έπιασε.
    await tester.pumpWidget(
      _host(() async => throw StateError('δεν ξεκίνησε')),
    );

    await tester.tapOnText(find.textRange.ofSubstring('Επανεκκινήστε'));
    await tester.pump();

    expect(
      find.textContaining('Η αυτόματη επανεκκίνηση δεν ήταν δυνατή'),
      findsOneWidget,
    );
  });

  group('Επανασύνδεση', () {
    Future<void> tapReconnect(WidgetTester tester) async {
      await tester.tapOnText(find.textRange.ofSubstring('Επανασύνδεση'));
      await tester.pump();
    }

    testWidgets('επιτυχία: το λέει, χωρίς επανεκκίνηση', (tester) async {
      var restarts = 0;
      await tester.pumpWidget(
        _host(() async => restarts++, onReconnect: () async => true),
      );

      await tapReconnect(tester);
      await tester.pump();

      expect(find.text('Η σύνδεση με τη βάση αποκαταστάθηκε.'), findsOneWidget);
      expect(restarts, 0);
    });

    testWidgets('αποτυχία: ζητά επανεκκίνηση', (tester) async {
      await tester.pumpWidget(
        _host(() async {}, onReconnect: () async => false),
      );

      await tapReconnect(tester);
      await tester.pump();

      expect(
        find.text('Η επανασύνδεση δεν πέτυχε — επανεκκινήστε την εφαρμογή.'),
        findsOneWidget,
      );
    });

    testWidgets('δεύτερο κλικ όσο τρέχει δεν ξεκινά δεύτερη', (tester) async {
      var runs = 0;
      final done = Completer<bool>();
      await tester.pumpWidget(
        _host(
          () async {},
          onReconnect: () {
            runs++;
            return done.future;
          },
        ),
      );

      await tapReconnect(tester);
      expect(find.textContaining('Επανασύνδεση…'), findsOneWidget);
      await tapReconnect(tester);
      expect(runs, 1);

      done.complete(true);
      await tester.pump();
    });
  });
}
