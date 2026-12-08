// Όνομα και επώνυμο γραμμένα ανάποδα («Όνομα: Ψαρρά, Επώνυμο: Ελένη»):
// ο ανιχνευτής μαθαίνει τα ονόματα από τον ίδιο τον Κατάλογο.
//
//   flutter test test/features/directory/services/reversed_name_detector_test.dart

import 'package:call_logger/features/calls/models/user_model.dart';
import 'package:call_logger/features/directory/services/reversed_name_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final catalog = ReversedNameDetector.fromUsers([
    UserModel(id: 1, firstName: 'Ελένη', lastName: 'Παπαδοπούλου'),
    UserModel(id: 2, firstName: 'Ελένη', lastName: 'Νικολάου'),
    UserModel(id: 6, firstName: 'Ελένη', lastName: 'Ράπτη'),
    UserModel(id: 3, firstName: 'Μαρία', lastName: 'Ψαρρά'),
    UserModel(id: 4, firstName: 'Μαργαρίτα', lastName: 'Κώστα'),
    UserModel(id: 5, firstName: 'Γιώργος (Τζο)', lastName: 'Δήμου'),
  ]);

  ReversedNameVerdict? judge(String first, String last, {int? selfId}) =>
      catalog.judge(firstName: first, lastName: last, selfId: selfId);

  test(
    'επώνυμο που είναι όνομα άλλων και όνομα που είναι επώνυμο: σίγουρο',
    () {
      final verdict = judge('Ψαρρά', 'Ελένη');
      expect(verdict?.level, ReversedNameLevel.likely);
      expect(verdict?.message, contains('το «Ελένη» είναι όνομα 3 υπαλλήλων'));
      expect(verdict?.message, contains('το «Ψαρρά» είναι επώνυμο άλλων'));
    },
  );

  test('όνομα που κανείς άλλος δεν έχει ως όνομα: σίγουρο', () {
    expect(judge('Βλαχάκη', 'Ελένη')?.level, ReversedNameLevel.likely);
  });

  test('όνομα που είναι όνομα και άλλων: μόνο ύποπτο', () {
    // «Μαργαρίτα Ελένη»: και τα δύο είναι ονόματα — ίσως το Ελένη είναι
    // όντως επώνυμο. Ο χρήστης κρίνει.
    expect(judge('Μαργαρίτα', 'Ελένη')?.level, ReversedNameLevel.possible);
  });

  test('μόνο η κατάληξη επωνύμου στο όνομα: ύποπτο', () {
    final verdict = judge('Γεωργίου', 'Κάτι');
    expect(verdict?.level, ReversedNameLevel.possible);
    expect(verdict?.message, contains('έχει κατάληξη επωνύμου'));
  });

  test('επώνυμο με κατάληξη επωνύμου δεν ελέγχεται ποτέ', () {
    expect(judge('Ελένη', 'Παπαδοπούλου'), isNull);
    expect(judge('Μαρία', 'Γεωργίου'), isNull);
  });

  test('σωστά γραμμένο ονοματεπώνυμο: καμία ένδειξη', () {
    expect(judge('Ελένη', 'Ψαρρά'), isNull);
  });

  test('η καρτέλα του ίδιου δεν μετρά ως απόδειξη', () {
    // Η «Νίκη Ζήση» που διορθώνεται ανάποδα: το «Νίκη» είναι όνομα μόνο
    // στη δική της καρτέλα — δεν αποδεικνύει τίποτα.
    final alone = ReversedNameDetector.fromUsers([
      UserModel(id: 7, firstName: 'Νίκη', lastName: 'Ζήση'),
    ]);
    expect(alone.judge(firstName: 'Ζήση', lastName: 'Νίκη', selfId: 7), isNull);
    final withColleagues = ReversedNameDetector.fromUsers([
      UserModel(id: 7, firstName: 'Νίκη', lastName: 'Ζήση'),
      UserModel(id: 8, firstName: 'Νίκη', lastName: 'Αλεξίου'),
      UserModel(id: 9, firstName: 'Νίκη', lastName: 'Ράπτη'),
    ]);
    expect(
      withColleagues.judge(firstName: 'Ζήση', lastName: 'Νίκη', selfId: 7),
      isNotNull,
    );
  });

  test('μία ανάποδη καρτέλα δεν κατηγορεί τη σωστή συνεπώνυμη', () {
    // Η «Ψαρρά Ελένη» (ανάποδη) έχει το «Ψαρρά» ως όνομα· η σωστή «Μαρία
    // Ψαρρά» δεν πρέπει να βγει ύποπτη εξαιτίας της.
    final polluted = ReversedNameDetector.fromUsers([
      UserModel(id: 1, firstName: 'Ψαρρά', lastName: 'Ελένη'),
      UserModel(id: 2, firstName: 'Μαρία', lastName: 'Ψαρρά'),
      UserModel(id: 3, firstName: 'Ελένη', lastName: 'Ράπτη'),
      UserModel(id: 4, firstName: 'Ελένη', lastName: 'Σούλη'),
    ]);
    expect(
      polluted.judge(firstName: 'Μαρία', lastName: 'Ψαρρά', selfId: 2),
      isNull,
    );
    expect(
      polluted.judge(firstName: 'Ψαρρά', lastName: 'Ελένη', selfId: 1)?.level,
      ReversedNameLevel.likely,
      reason: 'η ίδια η ανάποδη καρτέλα συνεχίζει να βγαίνει',
    );
  });

  test('το ψευδώνυμο σε παρένθεση δεν πειράζει την αναγνώριση ονόματος', () {
    expect(judge('Παπάς', 'Γιώργος')?.level, ReversedNameLevel.likely);
  });

  test('διπλά ονόματα ή επώνυμα δεν κρίνονται', () {
    expect(judge('Μαρία Ελένη', 'Ψαρρά'), isNull);
    expect(judge('Ψαρρά', 'Ελένη Μαρία'), isNull);
  });

  test(
    'ίδιο ονοματεπώνυμο ανάποδα σε άλλη καρτέλα: το κρίνει άλλος κανόνας',
    () {
      // «Ψαρρά Μαρία» με τη «Μαρία Ψαρρά» ήδη στον Κατάλογο είναι το «πιθανό
      // ίδιο πρόσωπο» — δεν βγαίνει και δεύτερη κάρτα γι' αυτό.
      expect(judge('Ψαρρά', 'Μαρία'), isNull);
    },
  );

  test('κενά πεδία: καμία ένδειξη', () {
    expect(judge('', 'Ελένη'), isNull);
    expect(judge('Ψαρρά', '  '), isNull);
  });
}
