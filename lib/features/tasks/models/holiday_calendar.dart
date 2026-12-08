import 'dart:convert';

/// Μία αργία: μέρα του μήνα και όνομα, χωρίς έτος.
class Holiday {
  const Holiday({required this.month, required this.day, required this.name});

  final int month;
  final int day;
  final String name;

  bool fallsOn(DateTime date) => date.month == month && date.day == day;

  Map<String, dynamic> toMap() => {'m': month, 'd': day, 'n': name};

  static Holiday? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final m = raw['m'];
    final d = raw['d'];
    final n = raw['n'];
    if (m is! int || d is! int || m < 1 || m > 12 || d < 1 || d > 31) {
      return null;
    }
    return Holiday(month: m, day: d, name: n is String ? n : '');
  }

  /// «25/3 Ευαγγελισμός της Θεοτόκου».
  String get label => name.isEmpty ? '$day/$month' : '$day/$month $name';
}

/// Οι αργίες που μετρούν ως μη εργάσιμες στις προθεσμίες εκκρεμοτήτων.
///
/// Για κάθε έτος ισχύει η λίστα που επικόλλησε ο χρήστης· αν δεν υπάρχει,
/// οι επίσημες αργίες υπολογίζονται (σταθερές και όσες εξαρτώνται από το
/// ορθόδοξο Πάσχα). Οι μόνιμες τοπικές αργίες (π.χ. ο πολιούχος) προστίθενται
/// πάντα, κάθε χρόνο.
class HolidayCalendar {
  const HolidayCalendar({this.pastedByYear = const {}, this.local = const []});

  static const HolidayCalendar empty = HolidayCalendar();

  /// Η επικολλημένη λίστα ανά έτος.
  final Map<int, List<Holiday>> pastedByYear;

  /// Μόνιμες τοπικές αργίες σταθερής ημερομηνίας.
  final List<Holiday> local;

  /// Οι αργίες του [year]: η επικόλληση ή ο υπολογισμός, μαζί με τις τοπικές.
  List<Holiday> holidaysFor(int year) => [
    ...(pastedByYear[year] ?? computedHolidays(year)),
    ...local,
  ];

  bool isHoliday(DateTime date) =>
      holidaysFor(date.year).any((h) => h.fallsOn(date));

  /// Οι αργίες του [year] που πέφτουν Σάββατο ή Κυριακή, με χρονολογική σειρά
  /// και χωρίς διπλές μέρες: αυτές παραλείπονται και όταν τα Σαββατοκύριακα
  /// μετρούν ως εργάσιμες.
  List<({DateTime date, Holiday holiday})> weekendHolidays(int year) {
    final seen = <DateTime>{};
    final result = <({DateTime date, Holiday holiday})>[];
    for (final h in holidaysFor(year)) {
      final date = DateTime(year, h.month, h.day);
      if (date.month != h.month) continue; // 29/2 σε μη δίσεκτο
      if (date.weekday != DateTime.saturday &&
          date.weekday != DateTime.sunday) {
        continue;
      }
      if (seen.add(date)) result.add((date: date, holiday: h));
    }
    result.sort((a, b) => a.date.compareTo(b.date));
    return result;
  }

  HolidayCalendar withYear(int year, List<Holiday>? holidays) {
    final next = Map<int, List<Holiday>>.of(pastedByYear);
    if (holidays == null) {
      next.remove(year);
    } else {
      next[year] = List.unmodifiable(holidays);
    }
    return HolidayCalendar(pastedByYear: next, local: local);
  }

  HolidayCalendar withLocal(List<Holiday> holidays) => HolidayCalendar(
    pastedByYear: pastedByYear,
    local: List.unmodifiable(holidays),
  );

  Map<String, dynamic> toMap() {
    final years = pastedByYear.keys.toList()..sort();
    return {
      'local': [for (final h in local) h.toMap()],
      'years': {
        for (final y in years)
          '$y': [for (final h in pastedByYear[y]!) h.toMap()],
      },
    };
  }

  /// Ανεκτική ανάγνωση: ό,τι δεν διαβάζεται αγνοείται, ποτέ σφάλμα.
  factory HolidayCalendar.fromMap(dynamic raw) {
    if (raw is! Map) return empty;
    List<Holiday> list(dynamic v) => v is List
        ? v.map(Holiday.fromMap).whereType<Holiday>().toList()
        : const [];
    final years = <int, List<Holiday>>{};
    final rawYears = raw['years'];
    if (rawYears is Map) {
      rawYears.forEach((k, v) {
        final year = int.tryParse('$k');
        if (year != null) years[year] = list(v);
      });
    }
    return HolidayCalendar(pastedByYear: years, local: list(raw['local']));
  }

  @override
  bool operator ==(Object other) =>
      other is HolidayCalendar &&
      jsonEncode(other.toMap()) == jsonEncode(toMap());

  @override
  int get hashCode => jsonEncode(toMap()).hashCode;

  /// Οι επίσημες αργίες του [year], από υπολογισμό.
  static List<Holiday> computedHolidays(int year) {
    final easter = orthodoxEaster(year);
    Holiday moved(int offset, String name) {
      final d = DateTime(easter.year, easter.month, easter.day + offset);
      return Holiday(month: d.month, day: d.day, name: name);
    }

    return [
      const Holiday(month: 1, day: 1, name: 'Πρωτοχρονιά'),
      const Holiday(month: 1, day: 6, name: 'Θεοφάνεια'),
      moved(-48, 'Καθαρά Δευτέρα'),
      const Holiday(month: 3, day: 25, name: 'Ευαγγελισμός της Θεοτόκου'),
      moved(-2, 'Μεγάλη Παρασκευή'),
      moved(1, 'Δευτέρα του Πάσχα'),
      const Holiday(month: 5, day: 1, name: 'Πρωτομαγιά'),
      moved(50, 'Αγίου Πνεύματος'),
      const Holiday(month: 8, day: 15, name: 'Κοίμηση της Θεοτόκου'),
      const Holiday(month: 10, day: 28, name: 'Επέτειος του «Όχι»'),
      const Holiday(month: 12, day: 25, name: 'Χριστούγεννα'),
      const Holiday(month: 12, day: 26, name: 'Σύναξη της Θεοτόκου'),
    ];
  }

  /// Κυριακή του ορθόδοξου Πάσχα (αλγόριθμος Meeus, Ιουλιανό ημερολόγιο,
  /// μετατροπή +13 ημερών — ισχύει για 1900–2099).
  static DateTime orthodoxEaster(int year) {
    final a = year % 4;
    final b = year % 7;
    final c = year % 19;
    final d = (19 * c + 15) % 30;
    final e = (2 * a + 4 * b - d + 34) % 7;
    final month = (d + e + 114) ~/ 31;
    final day = (d + e + 114) % 31 + 1;
    return DateTime(year, month, day + 13);
  }
}
