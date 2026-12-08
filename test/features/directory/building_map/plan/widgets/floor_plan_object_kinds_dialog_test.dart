// Το παράθυρο «Είδη αντικειμένων» με το ποντίκι: νέο είδος → γράφεται στη
// βάση, ίδιο όνομα → μήνυμα, είδος με αντικείμενα → δεν αφαιρείται.
//
//   flutter test test/features/directory/building_map/plan/widgets/floor_plan_object_kinds_dialog_test.dart

import 'dart:io';
import 'dart:isolate';

import 'package:call_logger/core/database/database_schema_migrations.dart';
import 'package:call_logger/core/database/floor_plan_objects_repository.dart';
import 'package:call_logger/core/models/floor_plan_object_kind.dart';
import 'package:call_logger/core/widgets/lexicon_spell_text_form_field.dart';
import 'package:call_logger/features/directory/building_map/plan/widgets/floor_plan_object_kinds_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../../../helpers/spell_check_test_overrides.dart';
import '../../../../../test_setup.dart';

void main() {
  late Database db;
  late FloorPlanObjectsRepository repo;

  setUp(() async {
    initSqfliteFfiForTests();
    db = await openDatabase(inMemoryDatabasePath, singleInstance: false);
    await migrateDatabaseToV82(db);
    repo = FloorPlanObjectsRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  /// Αφήνει τη βάση να απαντήσει και την οθόνη να ηρεμήσει. Τρεις γύροι: η
  /// αποθήκευση, το κλείσιμο της φόρμας και η ανανέωση της λίστας είναι
  /// διαδοχικές αναμονές.
  ///
  /// Με [until], συνεχίζει ώσπου να εμφανιστεί ό,τι περιμένει το τεστ (ως 50
  /// γύρους): στην πλήρη σουίτα η βάση απαντά αργότερα από ό,τι μόνη της.
  ///
  /// Όσο γυρίζει ο δείκτης φόρτωσης, ο γύρος δίνει μόνο χρόνο στη βάση και
  /// ζωγραφίζει ένα καρέ: ο δείκτης δεν «ησυχάζει» ποτέ, οπότε η αναμονή για
  /// ησυχία θα έληγε με «pumpAndSettle timed out» σε φορτωμένο μηχάνημα.
  Future<void> settle(WidgetTester tester, {Finder? until}) async {
    final loading = find.byType(CircularProgressIndicator);
    var settledRounds = 0;
    for (var i = 0; i < 50; i++) {
      final waitingFor = until != null && until.evaluate().isEmpty;
      if (settledRounds >= 3 && !waitingFor) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      if (loading.evaluate().isNotEmpty) {
        await tester.pump();
        continue;
      }
      await tester.pumpAndSettle();
      settledRounds++;
    }
  }

  Future<void> pumpDialog(
    WidgetTester tester, {
    FloorPlanObjectsRepository? repository,
  }) async {
    // Το χαμηλότερο παράθυρο που επιτρέπει η εφαρμογή: το προεπιλεγμένο των
    // τεστ (600 ύψος) είναι κάτω από αυτό.
    tester.view.physicalSize = const Size(1280, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: spellCheckTestOverrides(),
        child: MaterialApp(
          home: Scaffold(
            body: FloorPlanObjectKindsDialog(
              repository: repository ?? repo,
              floorLabel: (id) => id == 1 ? 'Ισόγειο' : '1ος',
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> fillNewKind(WidgetTester tester, String name) async {
    await tester.tap(find.text('Νέο είδος'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Όνομα'), name);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Εκτυπωτής'));
    await tester.pump();
    await tester.tap(find.text('Αποθήκευση'));
    await settle(tester);
  }

  testWidgets('το όνομα είδους έχει τον ορθογράφο του Λεξικού', (tester) async {
    await pumpDialog(tester);
    await tester.tap(find.text('Νέο είδος'));
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(LexiconSpellTextFormField, 'Όνομα'),
      findsOneWidget,
    );
  });

  testWidgets('νέο είδος γράφεται στη βάση και εμφανίζεται στη λίστα', (
    tester,
  ) async {
    await pumpDialog(tester);
    expect(find.textContaining('Δεν υπάρχει ακόμη κανένα είδος'), findsOne);

    await tester.tap(find.text('Νέο είδος'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Όνομα'),
      'Εκτυπωτής δικτύου',
    );
    // Ο εκτυπωτής συνδέεται με καλώδιο: θύρες και IP προεπιλεγμένα.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Εκτυπωτής'));
    await tester.pump();
    await tester.tap(find.text('Αποθήκευση'));
    await settle(tester, until: find.text('Εκτυπωτής δικτύου'));

    expect(find.text('Εκτυπωτής δικτύου'), findsOne);
    final kinds = await tester.runAsync(repo.listKinds);
    expect(kinds!.single.kind.symbol, FloorPlanSymbol.printer);
    expect(kinds.single.kind.hasPorts, isTrue);
    expect(kinds.single.kind.hasNetwork, isTrue);
  });

  testWidgets('οι επιλογές καλωδίου ακολουθούν το σύμβολο, και το «έχει '
      'θύρες» φέρνει μαζί του την IP', (tester) async {
    await pumpDialog(tester);
    await tester.tap(find.text('Νέο είδος'));
    await tester.pumpAndSettle();
    const ports = 'Έχει θύρες (συνδέεται με καλώδιο)';
    const ip = 'Έχει IP και όνομα Lansweeper';
    // Το παράθυρο του τεστ είναι χαμηλό: κύλιση ως το κουτάκι πριν το κλικ.
    Future<void> tapScrolled(String label) async {
      await tester.scrollUntilVisible(
        find.text(label),
        80,
        scrollable: find
            .descendant(
              of: find.byType(AlertDialog).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pump();
    }

    bool? ticked(String label) => tester
        .widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, label))
        .value;

    // Μέρος του χώρου: καμία επιλογή καλωδίου.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Έπιπλο'));
    await tester.pump();
    expect(find.text(ports), findsNothing);
    expect(find.text(ip), findsNothing);

    // Παθητικό: θύρες ναι, και καμία επιλογή IP.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Patch panel'));
    await tester.pump();
    expect(ticked(ports), isTrue);
    expect(find.text(ip), findsNothing);

    // Συσκευή δικτύου: η σύνδεση αποφασίζει την IP. Καλώδιο → IP που
    // διαλέγεται· ασύρματη → πάντα IP· καμία → ποτέ.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Switch'));
    await tester.pump();
    expect(find.text(ports), findsNothing);
    expect(ticked(ip), isTrue);

    await tapScrolled('Καμία');
    expect(ticked(ip), isFalse);
    await tapScrolled(ip);
    expect(ticked(ip), isFalse);

    await tapScrolled('Ασύρματη');
    expect(ticked(ip), isTrue);

    await tapScrolled('Καλώδιο');
    await tapScrolled(ip);
    expect(ticked(ip), isFalse);
  });

  testWidgets('χωρίς σύμβολο η φόρμα δεν αποθηκεύει', (tester) async {
    await pumpDialog(tester);
    await tester.tap(find.text('Νέο είδος'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Όνομα'), 'Γραφείο');
    await tester.tap(find.text('Αποθήκευση'));
    await settle(tester);

    expect(find.text('Διαλέξτε σύμβολο.'), findsOne);
    expect(await tester.runAsync(repo.listKinds), isEmpty);
  });

  testWidgets('ίδιο όνομα με άλλα κεφαλαία: μήνυμα, και δεύτερο είδος δεν '
      'γράφεται', (tester) async {
    await pumpDialog(tester);
    await fillNewKind(tester, 'Εκτυπωτής');

    await fillNewKind(tester, 'ΕΚΤΥΠΩΤΗΣ');

    expect(find.text('Υπάρχει ήδη είδος με αυτό το όνομα.'), findsOne);
    expect(await tester.runAsync(repo.listKinds), hasLength(1));
  });

  testWidgets('είδος με αντικείμενα δεν αφαιρείται, και το παράθυρο λέει πού '
      'είναι', (tester) async {
    await tester.runAsync(() async {
      await repo.addKind(
        name: 'Εκτυπωτής',
        symbol: FloorPlanSymbol.printer,
        hasPorts: false,
      );
      final id = (await repo.listKinds()).single.kind.id;
      await db.insert('building_map_objects', {
        'kind_id': id,
        'floor_id': 1,
        'x': 0,
        'y': 0,
      });
    });
    await pumpDialog(tester);

    await tester.tap(find.byTooltip('Αφαίρεση'));
    await settle(tester);

    expect(find.text('Το είδος δεν αφαιρείται'), findsOne);
    expect(find.textContaining('1 αντικείμενο (Ισόγειο)'), findsWidgets);
    expect(await tester.runAsync(repo.listKinds), hasLength(1));
  });

  testWidgets('είδος χωρίς αντικείμενα αφαιρείται μετά από επιβεβαίωση', (
    tester,
  ) async {
    await tester.runAsync(
      () => repo.addKind(
        name: 'Γραφείο',
        symbol: FloorPlanSymbol.furniture,
        hasPorts: false,
      ),
    );
    await pumpDialog(tester);

    await tester.tap(find.byTooltip('Αφαίρεση'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Αφαίρεση'));
    await settle(tester);

    expect(find.text('Γραφείο'), findsNothing);
    expect(await tester.runAsync(repo.listKinds), isEmpty);
  });

  testWidgets('ασύρματο είδος: γράφεται χωρίς θύρες, με IP', (tester) async {
    await pumpDialog(tester);
    await tester.tap(find.text('Νέο είδος'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Όνομα'),
      'Εκτυπωτής Wi-Fi',
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Εκτυπωτής'));
    await tester.pump();
    // Με όλα τα σύμβολα το παράθυρο κυλά ως την επιλογή σύνδεσης.
    await tester.scrollUntilVisible(
      find.text('Ασύρματη'),
      80,
      scrollable: find
          .descendant(
            of: find.byType(AlertDialog).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ασύρματη'));
    await tester.pump();
    await tester.tap(find.text('Αποθήκευση'));
    await settle(tester, until: find.text('Εκτυπωτής Wi-Fi'));

    expect(find.textContaining('ασύρματο'), findsOne);
    final kind = (await tester.runAsync(repo.listKinds))!.single.kind;
    expect((kind.hasPorts, kind.hasNetwork), (false, true));
  });

  testWidgets('«Δείχνει πληροφορίες» κλειστό: το είδος γράφεται χωρίς '
      'πληροφορίες', (tester) async {
    await pumpDialog(tester);
    await tester.tap(find.text('Νέο είδος'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Όνομα'), 'Γραφείο');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Έπιπλο'));
    // Με όλα τα σύμβολα το παράθυρο κυλά ως το κουτάκι.
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Δείχνει πληροφορίες με το ποντίκι'),
      80,
      scrollable: find
          .descendant(
            of: find.byType(AlertDialog).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Δείχνει πληροφορίες με το ποντίκι'));
    await tester.pump();
    await tester.tap(find.text('Αποθήκευση'));
    await settle(tester, until: find.textContaining('χωρίς πληροφορίες'));

    expect(find.textContaining('χωρίς πληροφορίες'), findsOne);
    final kinds = await tester.runAsync(repo.listKinds);
    expect(kinds!.single.kind.showInfo, isFalse);
  });

  testWidgets('αργή βάση στο άνοιγμα: το τεστ περιμένει τη λίστα, όχι το '
      '«ησύχασε» ενός δείκτη που γυρίζει', (tester) async {
    await pumpDialog(tester, repository: _SlowListRepository(db));

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('Δεν υπάρχει ακόμη κανένα είδος'), findsOne);
  });
}

/// Η βάση όπως στην πλήρη σουίτα: η λίστα ειδών φτάνει σε πραγματικό χρόνο
/// πολύ αργότερα από τα 30 ms που αφήνει ένας γύρος αναμονής.
class _SlowListRepository extends FloorPlanObjectsRepository {
  _SlowListRepository(super.db);

  @override
  Future<List<FloorPlanObjectKindUsage>> listKinds() async {
    await Isolate.run(() => sleep(const Duration(milliseconds: 200)));
    return super.listKinds();
  }
}
