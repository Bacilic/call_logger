/// Η προθεσμία που διαλέγει ο χρήστης με το χέρι: ημερομηνία και ώρα.
///
/// Μία πόρτα για τη φόρμα εκκρεμότητας και για την «Αναβολή με ημερομηνία».
/// Το ημερολόγιο δεν δέχεται χθες, αλλά η ώρα δεν ελεγχόταν: στις 10:19 περνούσε
/// σήμερα 08:00, η εκκρεμότητα έλεγε «αναβλήθηκε για τις…» και η κάρτα γινόταν
/// αμέσως κόκκινη. Απόφαση χρήστη 04/11/2026: ώρα πριν από την τρέχουσα δεν
/// γίνεται δεκτή· 26/11/2026: η επιλογή ώρας ξανανοίγει με μήνυμα.
library;

import 'package:flutter/material.dart';

/// Είναι η [due] πριν από το τρέχον λεπτό; Το ίδιο λεπτό με το [now] γίνεται
/// δεκτό — «τώρα» δεν είναι παρελθόν.
bool isTaskDueInThePast(DateTime due, DateTime now) =>
    due.isBefore(DateTime(now.year, now.month, now.day, now.hour, now.minute));

/// Το μήνυμα με το οποίο ξανανοίγει η επιλογή ώρας.
String taskDuePastTimeMessage(TimeOfDay time) {
  final hh = time.hour.toString().padLeft(2, '0');
  final mm = time.minute.toString().padLeft(2, '0');
  return 'Η ώρα $hh:$mm έχει ήδη περάσει — διαλέξτε μεταγενέστερη';
}

/// Ημερομηνία και μετά ώρα· `null` όταν ο χρήστης ακυρώσει.
///
/// Ώρα που έχει περάσει δεν επιστρέφεται ποτέ: η επιλογή ώρας ξανανοίγει με
/// το [taskDuePastTimeMessage], ενώ η ημερομηνία που διαλέχτηκε μένει.
Future<DateTime?> pickTaskDueDateTime(
  BuildContext context, {
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  required TimeOfDay initialTime,
  DateTime Function() clock = DateTime.now,
}) async {
  final date = await showDatePicker(
    context: context,
    initialDate: initialDate,
    firstDate: firstDate,
    lastDate: lastDate,
  );
  if (date == null || !context.mounted) return null;

  var time = initialTime;
  String? warning;
  while (true) {
    final picked = await showTimePicker(
      context: context,
      initialTime: time,
      // Η κεφαλίδα του παραθύρου δέχεται μόνο κείμενο: το τρίγωνο μπαίνει ως
      // χαρακτήρας (με U+FE0E, ώστε να βαφτεί κι αυτό κόκκινο και να μη
      // βγει κίτρινο emoji) και όλη η γραμμή παίρνει το χρώμα σφάλματος.
      // Χωρίς αυτά το μήνυμα περνούσε σχεδόν απαρατήρητο.
      helpText: warning == null ? null : '⚠︎  $warning',
      builder: warning == null ? null : _withWarningHeader,
    );
    if (picked == null || !context.mounted) return null;
    final due = DateTime(
      date.year,
      date.month,
      date.day,
      picked.hour,
      picked.minute,
    );
    final now = clock();
    if (!isTaskDueInThePast(due, now)) return due;
    warning = taskDuePastTimeMessage(picked);
    time = TimeOfDay.fromDateTime(now);
  }
}

/// Κόκκινη, έντονη κεφαλίδα για την επιλογή ώρας που ξανανοίγει μετά από ώρα
/// που είχε περάσει.
Widget _withWarningHeader(BuildContext context, Widget? child) {
  final theme = Theme.of(context);
  final base =
      theme.timePickerTheme.helpTextStyle ?? theme.textTheme.labelMedium;
  return Theme(
    data: theme.copyWith(
      timePickerTheme: theme.timePickerTheme.copyWith(
        helpTextStyle: base?.copyWith(
          color: theme.colorScheme.error,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    child: child!,
  );
}
