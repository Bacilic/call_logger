import 'package:flutter/material.dart';

import 'holiday_calendar.dart';

/// Γενικές ρυθμίσεις εκκρεμοτήτων (αποθήκευση σε `app_settings`).
class TaskSettingsConfig {
  const TaskSettingsConfig({
    required this.dayEndTime,
    required this.nextBusinessHour,
    required this.skipWeekends,
    required this.defaultSnoozeOption,
    required this.maxSnoozeDays,
    this.autoCloseQuickAdds = true,
    this.holidays = HolidayCalendar.empty,
  });

  /// Νέο κλειδί πίνακα `app_settings` για JSON ρυθμίσεων.
  static const String appSettingsKey = 'task_settings_config';

  /// Παλαιό κλειδί (συμβατότητα με υπάρχοντα installations).
  static const String legacyAppSettingsKey = 'task_snooze_config';

  static const String kOneHour = 'one_hour';
  static const String kDayEnd = 'day_end';
  static const String kNextBusiness = 'next_business';

  /// Όρισμα `option` στο `TaskService.calculateNextDueDate`: χρήση [defaultSnoozeOption].
  static const String kOptionDefault = 'default';

  /// Αργότερη ώρα προθεσμίας, για την επιλογή «+1 ώρα εντός ωρών» (`kDayEnd`).
  final TimeOfDay dayEndTime;

  /// Νωρίτερη ώρα προθεσμίας.
  final TimeOfDay nextBusinessHour;

  /// Η νωρίτερη ώρα είναι πριν από την αργότερη — αλλιώς δεν μένει καμία ώρα
  /// της μέρας για να μπει προθεσμία.
  bool get hasValidHours {
    int minutes(TimeOfDay t) => t.hour * 60 + t.minute;
    return minutes(nextBusinessHour) < minutes(dayEndTime);
  }

  final bool skipWeekends;

  /// Μία από: [kOneHour], [kDayEnd], [kNextBusiness].
  final String defaultSnoozeOption;
  final int maxSnoozeDays;

  /// Αυτόματο κλείσιμο εκκρεμοτήτων γρήγορης προσθήκης μετά από επιτυχή επεξεργασία.
  final bool autoCloseQuickAdds;

  /// Αργίες: μη εργάσιμες πάντα, ανεξάρτητα από το [skipWeekends].
  final HolidayCalendar holidays;

  factory TaskSettingsConfig.defaultConfig() {
    return const TaskSettingsConfig(
      dayEndTime: TimeOfDay(hour: 13, minute: 0),
      nextBusinessHour: TimeOfDay(hour: 8, minute: 0),
      skipWeekends: true,
      defaultSnoozeOption: kOneHour,
      maxSnoozeDays: 365,
      autoCloseQuickAdds: true,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'dayEndTime': _timeToMap(dayEndTime),
      'nextBusinessHour': _timeToMap(nextBusinessHour),
      'skipWeekends': skipWeekends,
      'defaultSnoozeOption': defaultSnoozeOption,
      'maxSnoozeDays': maxSnoozeDays,
      'autoCloseQuickAdds': autoCloseQuickAdds,
      'holidays': holidays.toMap(),
    };
  }

  factory TaskSettingsConfig.fromMap(Map<String, dynamic> map) {
    final option = map['defaultSnoozeOption'] as String? ?? kOneHour;
    final validOption = _normalizeOption(option);
    final rawAuto = map['autoCloseQuickAdds'];
    final autoClose = rawAuto is bool ? rawAuto : true;
    return TaskSettingsConfig(
      dayEndTime:
          _timeFromMap(map['dayEndTime']) ??
          const TimeOfDay(hour: 13, minute: 0),
      nextBusinessHour:
          _timeFromMap(map['nextBusinessHour']) ??
          const TimeOfDay(hour: 8, minute: 0),
      skipWeekends: map['skipWeekends'] is bool
          ? map['skipWeekends'] as bool
          : true,
      defaultSnoozeOption: validOption,
      maxSnoozeDays: _clampMaxDays(_readInt(map['maxSnoozeDays'], 365)),
      autoCloseQuickAdds: autoClose,
      holidays: HolidayCalendar.fromMap(map['holidays']),
    );
  }

  TaskSettingsConfig copyWith({
    TimeOfDay? dayEndTime,
    TimeOfDay? nextBusinessHour,
    bool? skipWeekends,
    String? defaultSnoozeOption,
    int? maxSnoozeDays,
    bool? autoCloseQuickAdds,
    HolidayCalendar? holidays,
  }) {
    return TaskSettingsConfig(
      dayEndTime: dayEndTime ?? this.dayEndTime,
      nextBusinessHour: nextBusinessHour ?? this.nextBusinessHour,
      skipWeekends: skipWeekends ?? this.skipWeekends,
      defaultSnoozeOption: defaultSnoozeOption != null
          ? _normalizeOption(defaultSnoozeOption)
          : this.defaultSnoozeOption,
      maxSnoozeDays: maxSnoozeDays != null
          ? _clampMaxDays(maxSnoozeDays)
          : this.maxSnoozeDays,
      autoCloseQuickAdds: autoCloseQuickAdds ?? this.autoCloseQuickAdds,
      holidays: holidays ?? this.holidays,
    );
  }

  /// Εφαρμόζει πάνω στο [onto] **μόνο** τα πεδία που άλλαξαν ανάμεσα στην
  /// αφετηρία [from] και το πρόχειρο [to].
  ///
  /// Οι έξι ρυθμίσεις ζουν σε ΕΝΑ αποθηκευμένο κλειδί, οπότε γράφοντας ολόκληρο
  /// το δέμα από την εικόνα του διαλόγου σβήναμε την επιλογή που μόλις άλλαξε ο
  /// άλλος διαχειριστής — κανείς δεν *θέλησε* να την αλλάξει, την κουβάλησε η
  /// μπαγιάτικη εικόνα. Ό,τι δεν άγγιξε ο χρήστης μένει όπως το βρήκε.
  ///
  /// Καθαρή επίτηδες: η στοχευμένη εγγραφή μπορεί να ξανατρέξει πάνω σε
  /// φρεσκότερη τιμή αν κάποιος προλάβει στο μεταξύ.
  static TaskSettingsConfig applyChanges({
    required TaskSettingsConfig from,
    required TaskSettingsConfig to,
    required TaskSettingsConfig onto,
  }) {
    return onto.copyWith(
      dayEndTime: to.dayEndTime == from.dayEndTime ? null : to.dayEndTime,
      nextBusinessHour: to.nextBusinessHour == from.nextBusinessHour
          ? null
          : to.nextBusinessHour,
      skipWeekends: to.skipWeekends == from.skipWeekends
          ? null
          : to.skipWeekends,
      defaultSnoozeOption: to.defaultSnoozeOption == from.defaultSnoozeOption
          ? null
          : to.defaultSnoozeOption,
      maxSnoozeDays: to.maxSnoozeDays == from.maxSnoozeDays
          ? null
          : to.maxSnoozeDays,
      autoCloseQuickAdds: to.autoCloseQuickAdds == from.autoCloseQuickAdds
          ? null
          : to.autoCloseQuickAdds,
      holidays: to.holidays == from.holidays ? null : to.holidays,
    );
  }

  static Map<String, int> _timeToMap(TimeOfDay t) {
    return {'hour': t.hour, 'minute': t.minute};
  }

  static TimeOfDay? _timeFromMap(dynamic v) {
    if (v is! Map) return null;
    final h = v['hour'];
    final m = v['minute'];
    final hour = h is int ? h : (h is num ? h.toInt() : null);
    final minute = m is int ? m : (m is num ? m.toInt() : null);
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }

  static int _readInt(dynamic v, int fallback) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return fallback;
  }

  static int _clampMaxDays(int v) => v.clamp(1, 365);

  static String _normalizeOption(String v) {
    switch (v) {
      case kOneHour:
      case kDayEnd:
      case kNextBusiness:
        return v;
      default:
        return kOneHour;
    }
  }

  /// Για επιλογή αναβολής από UI (επιτρέπει και άγνωστα strings → [kOneHour]).
  static String normalizeSnoozeOption(String v) => _normalizeOption(v);
}
