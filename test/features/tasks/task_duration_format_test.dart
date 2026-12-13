// Unit tests: ανθρώπινη μορφοποίηση διάρκειας εκκρεμότητας
//
//   flutter test test/features/tasks/task_duration_format_test.dart

import 'package:call_logger/features/tasks/utils/task_duration_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('durationSince', () {
    test('λεπτά μόνο', () {
      final from = DateTime(2026, 7, 12, 10, 0);
      final to = from.add(const Duration(minutes: 45));
      expect(durationSince(from, to), '45 λεπτά');
    });

    test('ώρες και λεπτά', () {
      final from = DateTime(2026, 7, 12, 8, 0);
      final to = from.add(const Duration(hours: 3, minutes: 20));
      expect(durationSince(from, to), '3 ώρες και 20 λεπτά');
    });

    test('ημέρες, ώρες και λεπτά', () {
      final from = DateTime(2026, 7, 10, 9, 0);
      final to = from.add(const Duration(days: 2, hours: 5, minutes: 10));
      expect(durationSince(from, to), '2 ημ. 5 ώρες και 10 λεπτά');
    });

    test('ελάχιστο 1 λεπτό όταν η διαφορά είναι μηδενική ή αρνητική', () {
      final at = DateTime(2026, 7, 12, 12, 0);
      expect(durationSince(at, at), '1 λεπτό');
      expect(
        durationSince(at, at.subtract(const Duration(minutes: 5))),
        '1 λεπτό',
      );
    });

    test('ενικός όπου χρειάζεται', () {
      final from = DateTime(2026, 7, 10, 9, 0);
      expect(
        durationSince(from, from.add(const Duration(hours: 1, minutes: 1))),
        '1 ώρα και 1 λεπτό',
      );
      expect(
        durationSince(from, from.add(const Duration(days: 1, hours: 1))),
        '1 ημ. και 1 ώρα',
      );
    });
  });

  group('relativeCreatedAtLabel', () {
    final now = DateTime(2026, 11, 5, 10, 0);

    test('ενικός σε λεπτά και ώρες', () {
      expect(
        relativeCreatedAtLabel(now, now.subtract(const Duration(minutes: 1))),
        'πριν 1 λεπτό',
      );
      expect(
        relativeCreatedAtLabel(now, now.subtract(const Duration(hours: 1))),
        'πριν 1 ώρα',
      );
    });

    test('κάτω από 24 ώρες μετρά ώρες, ακόμη κι αν ήταν χθες', () {
      expect(
        relativeCreatedAtLabel(now, DateTime(2026, 11, 4, 20, 0)),
        'πριν 14 ώρες',
      );
    });

    test('«χθες» είναι η προηγούμενη ημερολογιακή ημέρα', () {
      expect(relativeCreatedAtLabel(now, DateTime(2026, 11, 4, 8, 0)), 'χθες');
    });

    test('προχθεσινό απόγευμα δεν είναι «χθες» ας έχουν περάσει < 48 ώρες', () {
      expect(
        relativeCreatedAtLabel(now, DateTime(2026, 11, 3, 20, 0)),
        '2 ημέρες πριν',
      );
    });

    test('πάνω από εβδομάδα: ημερομηνία', () {
      expect(
        relativeCreatedAtLabel(now, DateTime(2026, 10, 20, 9, 0)),
        '20/10/2026',
      );
    });

    test('χωρίς ημερομηνία: κενό', () {
      expect(relativeCreatedAtLabel(now, null), '');
    });
  });

  group('twoUnitDuration', () {
    test('ημέρες και ώρες', () {
      expect(
        twoUnitDuration(const Duration(days: 2, hours: 12)),
        '2 ημέρες και 12 ώρες',
      );
    });

    test('τα λεπτά στρογγυλοποιούνται στην πλησιέστερη ώρα', () {
      expect(
        twoUnitDuration(const Duration(days: 2, hours: 11, minutes: 45)),
        '2 ημέρες και 12 ώρες',
      );
      expect(
        twoUnitDuration(const Duration(days: 2, hours: 12, minutes: 20)),
        '2 ημέρες και 12 ώρες',
      );
    });

    test('το κρατούμενο ανεβαίνει σε ημέρα αντί για «24 ώρες»', () {
      expect(
        twoUnitDuration(const Duration(days: 2, hours: 23, minutes: 45)),
        '3 ημέρες',
      );
      expect(
        twoUnitDuration(const Duration(hours: 23, minutes: 59, seconds: 40)),
        '1 ημέρα',
      );
    });

    test('ώρες και λεπτά', () {
      expect(
        twoUnitDuration(const Duration(hours: 3, minutes: 15)),
        '3 ώρες και 15 λεπτά',
      );
    });

    test('τα δευτερόλεπτα στρογγυλοποιούνται στο πλησιέστερο λεπτό', () {
      expect(
        twoUnitDuration(const Duration(hours: 3, minutes: 14, seconds: 40)),
        '3 ώρες και 15 λεπτά',
      );
    });

    test('το κρατούμενο ανεβαίνει σε ώρα αντί για «60 λεπτά»', () {
      expect(
        twoUnitDuration(const Duration(hours: 2, minutes: 59, seconds: 50)),
        '3 ώρες',
      );
    });

    test('λεπτά και δευτερόλεπτα', () {
      expect(
        twoUnitDuration(const Duration(minutes: 5, seconds: 30)),
        '5 λεπτά και 30 δευτερόλεπτα',
      );
    });

    test('κάτω από ένα λεπτό: μόνο δευτερόλεπτα', () {
      expect(twoUnitDuration(const Duration(seconds: 42)), '42 δευτερόλεπτα');
    });

    test('ενικός όπου χρειάζεται', () {
      expect(
        twoUnitDuration(const Duration(days: 1, hours: 1)),
        '1 ημέρα και 1 ώρα',
      );
      expect(
        twoUnitDuration(const Duration(minutes: 1, seconds: 1)),
        '1 λεπτό και 1 δευτερόλεπτο',
      );
    });

    test('η μηδενική δεύτερη μονάδα παραλείπεται', () {
      expect(twoUnitDuration(const Duration(days: 3)), '3 ημέρες');
      expect(twoUnitDuration(const Duration(hours: 4)), '4 ώρες');
    });

    test('η αρνητική διάρκεια μετρά το ίδιο απόλυτο διάστημα', () {
      expect(
        twoUnitDuration(const Duration(days: -2, hours: -12)),
        '2 ημέρες και 12 ώρες',
      );
    });
  });

  group('dueRelativeLabel', () {
    final now = DateTime(2026, 7, 31, 18, 0);

    test('λήξη στο μέλλον', () {
      expect(
        dueRelativeLabel(now, now.add(const Duration(hours: 3, minutes: 15))),
        'Λήγει σε 3 ώρες και 15 λεπτά',
      );
    });

    test('λήξη στο παρελθόν', () {
      expect(
        dueRelativeLabel(now, now.subtract(const Duration(days: 2, hours: 12))),
        'Εκκρεμεί 2 ημέρες και 12 ώρες',
      );
    });

    test('διαφορά κάτω από ένα λεπτό, πριν ή μετά', () {
      expect(dueRelativeLabel(now, now), 'Λήγει τώρα');
      expect(
        dueRelativeLabel(now, now.add(const Duration(seconds: 30))),
        'Λήγει τώρα',
      );
      expect(
        dueRelativeLabel(now, now.subtract(const Duration(seconds: 30))),
        'Λήγει τώρα',
      );
    });
  });
}
