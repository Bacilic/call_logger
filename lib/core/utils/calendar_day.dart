/// Ημερολογιακές μέρες — όχι 24ωρα.
///
/// Οι δύο μέρες της αλλαγής θερινής ώρας έχουν 23 και 25 ώρες. Τα μεσάνυχτα
/// συν 24 ώρες, στις 25/10, δίνουν 23:00 της **ίδιας** μέρας· μείον 24 ώρες,
/// τη Δευτέρα 30/03, δίνουν 23:00 του **Σαββάτου**. Έτσι το ημερολόγιο έδειχνε
/// δύο φορές την 25/10 και το «Χθες» έφερνε το Σάββατο.
///
/// Κάθε «αύριο», «χθες», «σε Ν μέρες» και «πόσες μέρες» περνά από εδώ.
extension CalendarDay on DateTime {
  /// Τα μεσάνυχτα της μέρας.
  DateTime get startOfDay =>
      isUtc ? DateTime.utc(year, month, day) : DateTime(year, month, day);

  /// Η ίδια ώρα, [days] ημερολογιακές μέρες μετά (αρνητικό: πριν).
  DateTime addCalendarDays(int days) => isUtc
      ? DateTime.utc(
          year,
          month,
          day + days,
          hour,
          minute,
          second,
          millisecond,
          microsecond,
        )
      : DateTime(
          year,
          month,
          day + days,
          hour,
          minute,
          second,
          millisecond,
          microsecond,
        );

  /// Πόσες ημερολογιακές μέρες απέχει η μέρα του [other] από αυτήν
  /// (αρνητικό αν είναι πριν). Η ώρα δεν μετρά.
  int calendarDaysUntil(DateTime other) => DateTime.utc(
    other.year,
    other.month,
    other.day,
  ).difference(DateTime.utc(year, month, day)).inDays;
}
