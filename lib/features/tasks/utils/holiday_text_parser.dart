import '../models/holiday_calendar.dart';

/// Αποτέλεσμα ανάγνωσης κειμένου αργιών.
class HolidayParseResult {
  const HolidayParseResult(this.holidays, this.unreadLines);

  final List<Holiday> holidays;

  /// Μη κενές γραμμές που δεν έδωσαν αργία — δείχνονται στον χρήστη.
  final List<String> unreadLines;
}

/// Διαβάζει αργίες από κείμενο αντιγραμμένο από το argies.gr: μία ανά
/// γραμμή, π.χ. «* 25/3Ευαγγελισμός της Θεοτόκου» (χωρίς κενό ανάμεσα σε
/// ημερομηνία και όνομα). Δέχεται και «25/3 Όνομα» ή σκέτο «29/6».
abstract final class HolidayTextParser {
  static final RegExp _line = RegExp(
    r'^[\s*•\-–]*(\d{1,2})\s*/\s*(\d{1,2})(?:\s*/\s*\d{2,4})?\s*(.*)$',
  );

  /// [year]: το έτος στο οποίο ελέγχεται ότι η μέρα υπάρχει· χωρίς αυτό
  /// ελέγχεται σε δίσεκτο, ώστε να γίνεται δεκτή και η 29/2.
  static HolidayParseResult parse(String text, {int? year}) {
    final holidays = <Holiday>[];
    final unread = <String>[];
    final checkYear = year ?? 2024;
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final match = _line.firstMatch(line);
      final day = int.tryParse(match?.group(1) ?? '');
      final month = int.tryParse(match?.group(2) ?? '');
      if (match == null || day == null || month == null) {
        unread.add(line);
        continue;
      }
      final date = DateTime(checkYear, month, day);
      if (month < 1 || month > 12 || date.month != month || date.day != day) {
        unread.add(line);
        continue;
      }
      if (holidays.any((h) => h.month == month && h.day == day)) continue;
      holidays.add(
        Holiday(month: month, day: day, name: match.group(3)!.trim()),
      );
    }
    holidays.sort(
      (a, b) => a.month != b.month ? a.month - b.month : a.day - b.day,
    );
    return HolidayParseResult(holidays, unread);
  }

  /// Το αντίστροφο: η λίστα ως κείμενο, μία αργία ανά γραμμή.
  static String format(List<Holiday> holidays) =>
      holidays.map((h) => h.label).join('\n');
}
