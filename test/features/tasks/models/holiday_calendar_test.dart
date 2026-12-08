// Ημερολόγιο αργιών: υπολογισμός επίσημων αργιών και ανάγνωση κειμένου
// από το argies.gr.
//
//   flutter test test/features/tasks/models/holiday_calendar_test.dart

import 'package:call_logger/features/tasks/models/holiday_calendar.dart';
import 'package:call_logger/features/tasks/utils/holiday_text_parser.dart';
import 'package:call_logger/features/tasks/widgets/task_holiday_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ορθόδοξο Πάσχα', () {
    expect(HolidayCalendar.orthodoxEaster(2026), DateTime(2026, 4, 12));
    expect(HolidayCalendar.orthodoxEaster(2027), DateTime(2027, 5, 2));
    expect(HolidayCalendar.orthodoxEaster(2025), DateTime(2025, 4, 20));
  });

  test('κινητές αργίες 2026 από υπολογισμό', () {
    const c = HolidayCalendar();
    expect(c.isHoliday(DateTime(2026, 2, 23)), isTrue); // Καθαρά Δευτέρα
    expect(c.isHoliday(DateTime(2026, 4, 10)), isTrue); // Μ. Παρασκευή
    expect(c.isHoliday(DateTime(2026, 4, 13)), isTrue); // Δευτέρα Πάσχα
    expect(c.isHoliday(DateTime(2026, 6, 1)), isTrue); // Αγ. Πνεύματος
    expect(c.isHoliday(DateTime(2026, 6, 29)), isFalse);
  });

  test('ανάγνωση του κειμένου όπως αντιγράφεται από τον ιστότοπο', () {
    final r = HolidayTextParser.parse(
      '* 25/3Ευαγγελισμός της Θεοτόκου\n'
      '* 1/1Πρωτοχρονιά\n'
      '\n'
      'Αργίες 2027\n'
      '* 31/2Λάθος',
      year: 2027,
    );
    expect(r.holidays.map((h) => h.label), [
      '1/1 Πρωτοχρονιά',
      '25/3 Ευαγγελισμός της Θεοτόκου',
    ]);
    expect(r.unreadLines, ['Αργίες 2027', '* 31/2Λάθος']);
  });

  test('αργίες σε Σαββατοκύριακο: χρονολογικά, χωρίς διπλές', () {
    const c = HolidayCalendar();
    final days = c.weekendHolidays(2026);
    expect(days.map((e) => '${e.date.day}/${e.date.month}'), ['15/8', '26/12']);
    final withLocal = c
        .withYear(2026, const [
          Holiday(month: 5, day: 31, name: 'Πεντηκοστή'),
          Holiday(month: 8, day: 15, name: 'Κοίμηση της Θεοτόκου'),
          Holiday(month: 4, day: 12, name: 'Κυριακή του Πάσχα'),
        ])
        .withLocal(const [Holiday(month: 8, day: 15, name: 'διπλή')]);
    expect(withLocal.weekendHolidays(2026).map((e) => e.holiday.name), [
      'Κυριακή του Πάσχα',
      'Πεντηκοστή',
      'Κοίμηση της Θεοτόκου',
    ]);
    final text = WeekendHolidaysNote.text(withLocal, 2026);
    expect(text, contains('Κυριακή 31/5 Πεντηκοστή'));
    expect(text, contains('Σάββατο 15/8 Κοίμηση της Θεοτόκου'));
  });
}
