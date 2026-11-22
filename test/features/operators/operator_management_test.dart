// Οι κανόνες της διαχείρισης χρηστών: τι επιτρέπεται, τι μπλοκάρεται και γιατί.
//
//   flutter test test/features/operators/operator_management_test.dart

import 'package:call_logger/core/database/database_schema_migrations.dart';
import 'package:call_logger/core/database/database_v1_schema.dart';
import 'package:call_logger/core/database/operator_repository.dart';
import 'package:call_logger/core/models/app_permission.dart';
import 'package:call_logger/core/models/operator.dart';
import 'package:call_logger/core/services/current_operator.dart';
import 'package:call_logger/features/operators/services/operator_management.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

void main() {
  group('Διαχείριση χρηστών εφαρμογής', () {
    late Database db;
    late OperatorRepository repository;
    late OperatorManagement management;

    setUp(() async {
      initSqfliteFfiForTests();
      db = await openDatabase(inMemoryDatabasePath, singleInstance: false);
      await onDatabaseUpgradeSquashed(db, 46, 47);
      // Το Ιστορικό υπάρχει από πολύ πριν την v47: κάθε αλλαγή προφίλ γράφει
      // εκεί, οπότε βάση χωρίς αυτόν τον πίνακα δεν αντιστοιχεί σε τίποτα
      // πραγματικό.
      await db.execute(kCreateAuditLogTable);
      repository = OperatorRepository(db);
      management = OperatorManagement(repository);
      CurrentOperator.reset();
    });

    tearDown(() async {
      CurrentOperator.reset();
      await db.close();
    });

    Future<Operator> seedAdmin({String name = 'Διαχειριστής'}) async {
      final result = await management.create(
        displayName: name,
        windowsAccount: 'admin.account',
        isAdmin: true,
        now: DateTime(2026, 8, 19),
      );
      return result.operator!;
    }

    test('δημιουργία αυτόνομου προφίλ χωρίς λογαριασμό Windows', () async {
      final result = await management.create(
        displayName: 'Γραφείο ΤΕΠ',
        now: DateTime(2026, 8, 19),
      );

      expect(result.allowed, isTrue);
      expect(result.operator!.windowsAccount, isNull);
      expect(await repository.count(), 1);
    });

    test('κενό όνομα δεν γίνεται δεκτό', () async {
      final result = await management.create(displayName: '   ');

      expect(result.allowed, isFalse);
      expect(result.message, contains('Ιστορικό'));
      expect(await repository.count(), 0);
    });

    test('δύο χρήστες δεν μοιράζονται όνομα', () async {
      await management.create(
        displayName: 'Μαρία Π.',
        now: DateTime(2026, 8, 19),
      );

      final duplicate = await management.create(displayName: 'μαρία π.');

      expect(duplicate.allowed, isFalse);
      expect(duplicate.message, contains('Υπάρχει ήδη'));
      expect(await repository.count(), 1);
    });

    test('ο λογαριασμός Windows ανήκει σε έναν και λέγεται σε ποιον', () async {
      await seedAdmin(name: 'Βασίλης');

      final clash = await management.create(
        displayName: 'Άλλος',
        windowsAccount: 'ADMIN.ACCOUNT',
      );

      expect(clash.allowed, isFalse);
      expect(clash.message, contains('Βασίλης'));
    });

    test('ο τελευταίος διαχειριστής δεν χάνει τη σήμανση', () async {
      final admin = await seedAdmin();

      final result = await management.save(
        admin,
        displayName: admin.displayName,
        windowsAccount: admin.windowsAccount,
        isAdmin: false,
        isActive: true,
      );

      expect(result.allowed, isFalse);
      expect(result.message, contains('τουλάχιστον ένας διαχειριστής'));
      expect((await repository.findById(admin.id!))!.isAdmin, isTrue);
    });

    test('ο μοναδικός διαχειριστής δεν απενεργοποιείται', () async {
      final admin = await seedAdmin();

      final result = await management.save(
        admin,
        displayName: admin.displayName,
        windowsAccount: admin.windowsAccount,
        isAdmin: true,
        isActive: false,
      );

      expect(result.allowed, isFalse);
      expect((await repository.findById(admin.id!))!.isActive, isTrue);
    });

    test('με δεύτερο διαχειριστή η σήμανση αφαιρείται κανονικά', () async {
      final first = await seedAdmin(name: 'Πρώτος');
      await management.create(
        displayName: 'Δεύτερος',
        windowsAccount: 'second.account',
        isAdmin: true,
        now: DateTime(2026, 8, 19),
      );

      final result = await management.save(
        first,
        displayName: first.displayName,
        windowsAccount: first.windowsAccount,
        isAdmin: false,
        isActive: true,
      );

      expect(result.allowed, isTrue);
      expect((await repository.findById(first.id!))!.isAdmin, isFalse);
    });

    test('ο απενεργοποιημένος διαχειριστής δεν μετράει ως δικλείδα', () async {
      // Ο Παναγιώτης αποχώρησε και το προφίλ του απενεργοποιήθηκε. Η Βαρβάρα
      // είναι ο μόνος διαχειριστής που μπορεί να συνδεθεί: αν ξεσημανθεί, η
      // βάση κλειδώνει: ο απενεργοποιημένος δεν προσφέρεται πουθενά προς
      // επιλογή, άρα κανείς δεν μπορεί να μπει ως αυτός για να ξεκλειδώσει.
      final varvara = await seedAdmin(name: 'Βαρβάρα');
      final panagiotis = await management.create(
        displayName: 'Παναγιώτης',
        windowsAccount: 'panagiotis.account',
        isAdmin: true,
        now: DateTime(2026, 8, 19),
      );
      await management.save(
        panagiotis.operator!,
        displayName: 'Παναγιώτης',
        windowsAccount: 'panagiotis.account',
        isAdmin: true,
        isActive: false,
      );

      final result = await management.save(
        varvara,
        displayName: varvara.displayName,
        windowsAccount: varvara.windowsAccount,
        isAdmin: false,
        isActive: true,
      );

      expect(result.allowed, isFalse);
      expect(result.message, contains('τουλάχιστον ένας διαχειριστής'));
      expect((await repository.findById(varvara.id!))!.isAdmin, isTrue);
    });

    test('ο τελευταίος ενεργός διαχειριστής δεν απενεργοποιείται', () async {
      final varvara = await seedAdmin(name: 'Βαρβάρα');
      final panagiotis = await management.create(
        displayName: 'Παναγιώτης',
        windowsAccount: 'panagiotis.account',
        isAdmin: true,
        now: DateTime(2026, 8, 19),
      );
      await management.save(
        panagiotis.operator!,
        displayName: 'Παναγιώτης',
        windowsAccount: 'panagiotis.account',
        isAdmin: true,
        isActive: false,
      );

      final result = await management.save(
        varvara,
        displayName: varvara.displayName,
        windowsAccount: varvara.windowsAccount,
        isAdmin: true,
        isActive: false,
      );

      expect(result.allowed, isFalse);
      expect((await repository.findById(varvara.id!))!.isActive, isTrue);
    });

    test('η αποσύνδεση λογαριασμού κάνει το προφίλ αυτόνομο', () async {
      final admin = await seedAdmin();

      final result = await management.save(
        admin,
        displayName: admin.displayName,
        windowsAccount: '',
        isAdmin: true,
        isActive: true,
      );

      expect(result.allowed, isTrue);
      expect((await repository.findById(admin.id!))!.windowsAccount, isNull);
    });

    test('τα δικαιώματα φτάνουν στη βάση κατά τη δημιουργία', () async {
      final result = await management.create(
        displayName: 'Βλάσσης',
        permissionOverrides: {AppPermission.browseDatabase.key: false},
      );

      expect(result.allowed, isTrue);
      final stored = await repository.findById(result.operator!.id!);
      expect(stored!.permissionOverrides, {
        AppPermission.browseDatabase.key: false,
      });
    });

    test(
      'αποθήκευση χωρίς αναφορά σε δικαιώματα ΔΕΝ σβήνει τα υπάρχοντα',
      () async {
        // Σιωπηλή απώλεια: ο διαχειριστής μετονομάζει κάποιον από άλλη οθόνη και
        // τα δικαιώματά του εξαφανίζονται χωρίς κανένα μήνυμα, χωρίς κανείς να
        // το προσέξει μέχρι να μπορέσει αυτός κάτι που δεν έπρεπε.
        final created = await management.create(
          displayName: 'Βλάσσης',
          permissionOverrides: {AppPermission.browseDatabase.key: false},
        );
        final existing = created.operator!;

        final result = await management.save(
          existing,
          displayName: 'Βλάσσης Παπαδόπουλος',
          windowsAccount: null,
          isAdmin: false,
          isActive: true,
        );

        expect(result.allowed, isTrue);
        final stored = await repository.findById(existing.id!);
        expect(stored!.permissionOverrides, {
          AppPermission.browseDatabase.key: false,
        });
      },
    );

    test('κενός χάρτης δικαιωμάτων σβήνει κανονικά τις παρακάμψεις', () async {
      // Διαφορετικό από το «δεν ασχολήθηκα»: εδώ ο διαχειριστής ξανατίκαρε τα
      // πάντα και η απουσία παρακάμψεων είναι η ίδια η απόφαση.
      final created = await management.create(
        displayName: 'Βλάσσης',
        permissionOverrides: {AppPermission.browseDatabase.key: false},
      );
      final existing = created.operator!;

      await management.save(
        existing,
        displayName: existing.displayName,
        windowsAccount: null,
        isAdmin: false,
        isActive: true,
        permissionOverrides: const <String, bool>{},
      );

      final stored = await repository.findById(existing.id!);
      expect(stored!.permissionOverrides, isEmpty);
    });

    test(
      'μετονομασία του δικού μου προφίλ αλλάζει αμέσως τη σφραγίδα',
      () async {
        // Αλλιώς το Ιστορικό θα κρατούσε το παλιό όνομα ως την επόμενη εκκίνηση.
        final me = await seedAdmin(name: 'v.drosos');
        CurrentOperator.activate(me);

        await management.save(
          me,
          displayName: 'Βασίλης Δρόσος',
          windowsAccount: me.windowsAccount,
          isAdmin: true,
          isActive: true,
        );

        expect(CurrentOperator.auditName, 'Βασίλης Δρόσος');
      },
    );

    test(
      'μετονομασία ΑΛΛΟΥ προφίλ δεν αγγίζει τη δική μου ταυτότητα',
      () async {
        final me = await seedAdmin(name: 'Εγώ');
        CurrentOperator.activate(me);
        final other = (await management.create(
          displayName: 'Άλλος',
          windowsAccount: 'other.account',
          now: DateTime(2026, 8, 19),
        )).operator!;

        await management.save(
          other,
          displayName: 'Άλλος Μετονομασμένος',
          windowsAccount: other.windowsAccount,
          isAdmin: false,
          isActive: true,
        );

        expect(CurrentOperator.auditName, 'Εγώ');
      },
    );
    test(
      'δημιουργία: αποτυχία του Ιστορικού δεν αφήνει προφίλ χωρίς ίχνος',
      () async {
        await db.execute(
          "CREATE TRIGGER break_audit BEFORE INSERT ON audit_log "
          "BEGIN SELECT RAISE(ABORT, 'σπασμένο Ιστορικό'); END",
        );

        await expectLater(
          management.create(
            displayName: 'Γραφείο ΤΕΠ',
            now: DateTime(2026, 8, 19),
          ),
          throwsA(anything),
        );

        expect(await repository.count(), 0);
      },
    );

    test(
      'αλλαγή προφίλ: αποτυχία του Ιστορικού δεν αφήνει αλλαγή χωρίς ίχνος',
      () async {
        final admin = await seedAdmin();
        final original = (await management.create(
          displayName: 'Γραφείο ΤΕΠ',
          now: DateTime(2026, 8, 19),
        )).operator!;
        CurrentOperator.activate(admin);
        await db.execute(
          "CREATE TRIGGER break_audit BEFORE INSERT ON audit_log "
          "BEGIN SELECT RAISE(ABORT, 'σπασμένο Ιστορικό'); END",
        );

        await expectLater(
          management.save(
            original,
            displayName: 'Γραφείο ΤΕΠ (νυχτερινή)',
            windowsAccount: null,
            isAdmin: false,
            isActive: true,
          ),
          throwsA(anything),
        );

        expect(
          (await repository.findById(original.id!))!.displayName,
          'Γραφείο ΤΕΠ',
        );
      },
    );
  });
}
