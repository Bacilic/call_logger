// Η «μέρα» είναι ημερολογιακή, όχι 24 ώρες. Οι ημερομηνίες είναι οι δύο
// αλλαγές θερινής ώρας της Ελλάδας· σε μηχάνημα με ώρα Ελλάδας το σφάλμα
// φαίνεται, αλλού ο έλεγχος περνά χωρίς να δοκιμάζει κάτι.
//
//   flutter test test/core/utils/calendar_day_test.dart

import 'package:call_logger/core/utils/calendar_day.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Ημερολογιακή μέρα γύρω από την αλλαγή ώρας', () {
    test('η επόμενη της 25/10 είναι η 26/10, στα μεσάνυχτα', () {
      expect(DateTime(2026, 10, 25).addCalendarDays(1), DateTime(2026, 10, 26));
    });

    test('η προηγούμενη της Δευτέρας 30/03 είναι η Κυριακή 29/03', () {
      expect(DateTime(2026, 3, 30).addCalendarDays(-1), DateTime(2026, 3, 29));
    });

    test('η ώρα της μέρας μένει ίδια', () {
      expect(
        DateTime(2026, 10, 24, 10, 30).addCalendarDays(2),
        DateTime(2026, 10, 26, 10, 30),
      );
    });

    test('αλλαγή μήνα και έτους', () {
      expect(DateTime(2026, 12, 31).addCalendarDays(1), DateTime(2027, 1, 1));
      expect(DateTime(2026, 3, 1).addCalendarDays(-1), DateTime(2026, 2, 28));
    });

    test('οι μέρες μετρώνται ημερολογιακά και στις δύο αλλαγές', () {
      expect(DateTime(2026, 3, 25).calendarDaysUntil(DateTime(2026, 3, 31)), 6);
      expect(
        DateTime(2026, 10, 20).calendarDaysUntil(DateTime(2026, 10, 31, 23)),
        11,
      );
      expect(
        DateTime(2026, 3, 30).calendarDaysUntil(DateTime(2026, 3, 29)),
        -1,
      );
    });
  });
}
