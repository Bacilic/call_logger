import 'package:flutter/material.dart';

/// Αποτέλεσμα από parseSmartInput: είτε εύρος είτε μήνυμα σφάλματος.
typedef DateParseResult = (DateTimeRange? range, String? errorMessage);

/// Έξυπνος parser ημερομηνιών: μία ημέρα ή εύρος με expansion (d/m/y) και validation.
class DateParserUtil {
  DateParserUtil._();

  static const _rangeSeparatorRegex = r'[^0-9/\\\-]+';
  static const _datePartSeparatorRegex = r'[/\\\-]+';

  /// Αναλύει input σε ημερομηνία ή εύρος. Κενό input -> (null, null).
  /// Algorithm: + -> σήμερα; split σε clusters με [^0-9/\\\-]+; πρώτο/τελευταίο
  /// cluster με / ή \ (αποφεύγει το μεμονωμένο "-" στο " - "); expansion· swap.
  static DateParseResult parseSmartInput(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return (null, null);

    // a. Ειδική περίπτωση "+"
    if (trimmed == '+') {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      return (DateTimeRange(start: today, end: today), null);
    }

    // Ολόκληρο το κείμενο είναι μία μέρα σε μορφή χωρίς «/»:
    // - σκέτος αριθμός «7» → η 7η του τρέχοντος μήνα (όπως υπόσχεται η
    //   υπόδειξη του πεδίου)·
    // - μορφή αποθήκευσης «2026-03-05»·
    // - «5-3-2026», η ελληνική γραφή με παύλες αντί για «/».
    // Το εύρος γράφεται με κενά γύρω από την παύλα («1/1 - 5/1»), οπότε
    // κείμενο χωρίς κενά δεν μπερδεύεται με εύρος.
    final single = _parseWholeSingleDay(trimmed);
    if (single != null) {
      final (date, message) = single;
      if (date == null) return (null, message ?? invalidDateMessage);
      return (DateTimeRange(start: date, end: date), null);
    }

    // b. Clusters: split by anything that is NOT digit, /, \, -
    final clusters = trimmed
        .split(RegExp(_rangeSeparatorRegex))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .expand(_splitGluedRange)
        .toList();

    // c. Εύρος: το " - " χωρίζει με κενά, οπότε το "-" μένει δικό του token·
    // παίρνουμε πρώτο/τελευταίο cluster που μοιάζει με ημερομηνία (έχει / ή \).
    // Κείμενο χωρίς ημερομηνία λέει ότι δεν καταλαβαίνει — ποτέ σιωπή, που
    // αφήνει τον χρήστη να νομίζει ότι το φίλτρο εφαρμόστηκε.
    if (clusters.isEmpty) return (null, invalidDateMessage);
    final dateClusters = clusters
        .where((c) => RegExp(r'[/\\]').hasMatch(c))
        .toList();
    if (dateClusters.isEmpty) return (null, invalidDateMessage);
    final cluster1 = dateClusters.first;
    final cluster2 = dateClusters.length > 1 ? dateClusters.last : null;

    final now = DateTime.now();
    final currentYear = now.year;
    final currentMonth = now.month;

    // d.–e. Parse first cluster
    final first = _parseCluster(cluster1, currentYear, currentMonth);
    if (first.$1 == null) {
      return (null, first.$2 ?? 'Δεν υπάρχει αυτή η μέρα');
    }
    final DateTime start = first.$1!;

    if (cluster2 == null) {
      return (DateTimeRange(start: start, end: start), null);
    }

    final second = _parseCluster(cluster2, currentYear, currentMonth);
    if (second.$1 == null) {
      return (null, second.$2 ?? 'Δεν υπάρχει αυτή η μέρα');
    }
    final DateTime end = second.$1!;

    // g. Swap logic
    final actualStart = start.isAfter(end) ? end : start;
    final actualEnd = start.isAfter(end) ? start : end;
    return (DateTimeRange(start: actualStart, end: actualEnd), null);
  }

  /// Μία ημερομηνία από πεδίο που δέχεται **μόνο** ημερομηνία.
  ///
  /// Δέχεται τη μορφή αποθήκευσης (`2026-03-05`) και ό,τι δέχεται και το
  /// πεδίο εύρους για μία μέρα (`5/3/2026`, `5/3/26`, `5/3`). Κενό → (null,
  /// null). Ημερομηνία που δεν υπάρχει ή κείμενο που δεν είναι ημερομηνία →
  /// μήνυμα· ποτέ σιωπηλή «διόρθωση» του 31/02 σε 3 Μαρτίου.
  static (DateTime?, String?) parseSingleDate(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return (null, null);

    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(trimmed);
    if (iso != null) {
      return _validDate(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
      );
    }
    // Όπως στο πεδίο εύρους: χωρίς «/» δεν είναι ημερομηνία (ένας σκέτος
    // αριθμός δεν διαβάζεται σιωπηλά ως «η 5η του μήνα»).
    if (!RegExp(r'^\d{1,2}[/\\]\d{1,2}([/\\]\d+)?$').hasMatch(trimmed)) {
      return (null, invalidDateMessage);
    }
    final now = DateTime.now();
    return _parseCluster(trimmed, now.year, now.month);
  }

  /// Μήνυμα για κείμενο που δεν είναι ημερομηνία.
  static const String invalidDateMessage = 'Μη έγκυρη ημερομηνία.';

  /// Εύρος γραμμένο χωρίς κενά, «1/1/2026-5/1/2026»: δύο ημερομηνίες με «/»
  /// κολλημένες με παύλα γίνονται δύο κομμάτια. Ό,τι άλλο μένει ως έχει.
  static Iterable<String> _splitGluedRange(String cluster) {
    if (!cluster.contains('-')) return [cluster];
    final parts = cluster.split('-');
    final allDates =
        parts.length == 2 &&
        parts.every((p) => RegExp(r'^\d+[/\\]\d+([/\\]\d+)?$').hasMatch(p));
    return allDates ? parts : [cluster];
  }

  /// Μία μέρα γραμμένη χωρίς «/», όταν αυτή είναι **όλο** το κείμενο του
  /// πεδίου εύρους· `null` όταν το κείμενο δεν έχει αυτή τη μορφή.
  static (DateTime?, String?)? _parseWholeSingleDay(String trimmed) {
    final now = DateTime.now();
    if (RegExp(r'^\d{1,2}$').hasMatch(trimmed)) {
      return _parseCluster(trimmed, now.year, now.month);
    }
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(trimmed);
    if (iso != null) {
      return _validDate(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
      );
    }
    if (RegExp(r'^\d{1,2}-\d{1,2}(-\d+)?$').hasMatch(trimmed)) {
      return _parseCluster(trimmed, now.year, now.month);
    }
    return null;
  }

  static (DateTime?, String?) _validDate(int year, int month, int day) {
    // Έτος 0000 δεν είναι ημερομηνία κλήσης (απόφαση χρήστη 28/11/2026).
    if (year < 1) return (null, 'Μη έγκυρο έτος');
    final res = DateTime(year, month, day);
    if (res.year != year || res.month != month || res.day != day) {
      return (null, 'Δεν υπάρχει αυτή η μέρα');
    }
    return (res, null);
  }

  /// Επιστρέφει (DateTime?, errorMessage?).
  /// 3 ψηφία έτους -> "Μη έγκυρο έτος".
  /// Άκυρη ημέρα -> "Δεν υπάρχει αυτή η μέρα".
  static (DateTime?, String?) _parseCluster(
    String cluster,
    int currentYear,
    int currentMonth,
  ) {
    final parts = cluster
        .split(RegExp(_datePartSeparatorRegex))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    if (parts.isEmpty) return (null, null);

    int day;
    int month;
    int year;

    if (parts.length == 1) {
      final d = int.tryParse(parts[0]);
      if (d == null) return (null, 'Δεν υπάρχει αυτή η μέρα');
      day = d;
      month = currentMonth;
      year = currentYear;
    } else if (parts.length == 2) {
      final d = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (d == null || m == null) return (null, 'Δεν υπάρχει αυτή η μέρα');
      day = d;
      month = m;
      year = currentYear;
    } else if (parts.length == 3) {
      final d = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final yearStr = parts[2];
      if (d == null || m == null) return (null, 'Δεν υπάρχει αυτή η μέρα');

      final yearLen = yearStr.length;
      if (yearLen == 3) return (null, 'Μη έγκυρο έτος');

      final y = int.tryParse(yearStr);
      if (y == null) return (null, 'Δεν υπάρχει αυτή η μέρα');

      if (yearLen == 1) {
        // Η τρέχουσα δεκαετία: «6» → 2026 σήμερα, «3» → 2033 το 2030
        // (απόφαση χρήστη 28/11/2026).
        year = currentYear ~/ 10 * 10 + y;
      } else if (yearLen == 2) {
        year = 2000 + y; // 26 -> 2026
      } else if (yearLen == 4) {
        if (y < 1) return (null, 'Μη έγκυρο έτος');
        year = y;
      } else {
        return (null, 'Μη έγκυρο έτος');
      }

      day = d;
      month = m;
    } else {
      return (null, 'Δεν υπάρχει αυτή η μέρα');
    }

    // f. Validation: DateTime και έλεγχος ότι δεν διορθώθηκε
    try {
      final res = DateTime(year, month, day);
      if (res.day != day || res.month != month) {
        return (null, 'Δεν υπάρχει αυτή η μέρα');
      }
      return (res, null);
    } catch (_) {
      return (null, 'Δεν υπάρχει αυτή η μέρα');
    }
  }
}
