import '../utils/future_stamp_reference.dart';

/// Πότε είδε τελευταία φορά τη βάση ένας χρήστης, από έναν συγκεκριμένο σταθμό.
///
/// **Δεν είναι βεβαιότητα, είναι ίχνος.** Το SQLite δεν κρατά λίστα συνδέσεων —
/// είναι αρχείο, όχι διακομιστής. Κάθε ανοιχτή εφαρμογή ανανεώνει το δικό της
/// ίχνος κάθε [heartbeatInterval]· «συνδεδεμένος» σημαίνει ίχνος νεότερο από
/// [onlineWindow]. Απότομο κλείσιμο ή πτώση δικτύου αφήνει το ίχνος να παλιώσει
/// μόνο του, οπότε για λίγα λεπτά κάποιος φαίνεται συνδεδεμένος ενώ δεν είναι.
/// Αυτό λέγεται ρητά στην οθόνη· δεν κρύβεται πίσω από πράσινη κουκκίδα.
class OperatorPresence {
  const OperatorPresence({
    required this.operatorId,
    required this.station,
    required this.lastSeenAt,
    this.instance,
    this.appVersion,
  });

  /// Κάθε πότε η ανοιχτή εφαρμογή ξαναγράφει το ίχνος της.
  ///
  /// Η βάση ζει σε δικτυακό φάκελο: αραιό αρκετά ώστε η κίνηση να είναι
  /// αμελητέα, πυκνό αρκετά ώστε η ένδειξη να μην είναι ψέμα.
  static const Duration heartbeatInterval = Duration(minutes: 1);

  /// Πόσο φρέσκο πρέπει να είναι το ίχνος για να λέγεται «συνδεδεμένος».
  ///
  /// Τριπλάσιο του [heartbeatInterval]: αντέχει ένα χαμένο χτύπο και μια
  /// στιγμιαία διακοπή δικτύου χωρίς να σβήνει κάποιον που δουλεύει κανονικά.
  static const Duration onlineWindow = Duration(minutes: 3);

  final int operatorId;

  /// Το όνομα του υπολογιστή, όπως το δίνει το σύστημα.
  final String station;

  final DateTime lastSeenAt;

  /// Ποιο ανοιχτό αντίγραφο της εφαρμογής κρατά ζωντανό αυτό το ίχνος.
  ///
  /// `null` σημαίνει «κανένα πια»: ο σταθμός πέρασε σε άλλον χρήστη, ή η γραμμή
  /// γράφτηκε πριν από την αναβάθμιση που πρόσθεσε τη στήλη. Η γραμμή μένει ως
  /// **ιστορικό** — «πότε ήταν τελευταία φορά εδώ» — αλλά παύει να μετρά ως
  /// παρουσία.
  ///
  /// Χωρίς αυτό, το ίχνος ανήκε στο πρόσωπο και όχι στο ανοιχτό παράθυρο: μια
  /// «Αλλαγή χρήστη» άφηνε τον προηγούμενο να φαίνεται συνδεδεμένος για όσο
  /// κρατούσε το [onlineWindow], στον ίδιο ακριβώς υπολογιστή με τον νέο.
  final String? instance;

  /// Ποια έκδοση της εφαρμογής τρέχει αυτή η συνεδρία.
  ///
  /// `null` όταν η γραμμή γράφτηκε πριν από την αναβάθμιση που πρόσθεσε τη
  /// στήλη, ή όταν το σύστημα δεν έδωσε έκδοση. Είναι πληροφορία άνεσης —
  /// τίποτα δεν κρίνεται πάνω της, γι' αυτό η απουσία της απλώς δεν γράφεται.
  final String? appVersion;

  /// Θεωρείται συνδεδεμένος τη στιγμή [now];
  ///
  /// Δύο όροι, όχι ένας: το ίχνος πρέπει να είναι **φρέσκο** και να το κρατά
  /// ακόμη **ανοιχτό αντίγραφο**. Η φρεσκάδα μόνη της απαντά «πότε γράφτηκε»,
  /// όχι «ποιος είναι εδώ τώρα».
  ///
  /// Το [now] δίνεται πάντα απ' έξω: μια εσωτερική `DateTime.now()` θα έκανε
  /// τον κανόνα αδύνατο να ελεγχθεί και θα έδινε δεύτερο ρολόι στην οθόνη.
  ///
  /// Ίχνος με ώρα στο μέλλον (ρολόι σταθμού μπροστά) μετρά από τη στιγμή που
  /// το είδαμε πρώτη φορά — δες [FutureStampReference].
  bool isOnlineAt(DateTime now) {
    if (instance == null) return false;
    final from = FutureStampReference.instance.measureFrom(
      key: 'presence|$operatorId|$station|$instance',
      stamp: lastSeenAt,
      now: now,
    );
    return now.difference(from) < onlineWindow;
  }

  /// `null` όταν η γραμμή δεν διαβάζεται — χαλασμένη εγγραφή δεν ρίχνει οθόνη.
  static OperatorPresence? fromMap(Map<String, Object?> map) {
    final id = map['operator_id'];
    final station = (map['station'] as String?)?.trim() ?? '';
    final seen = DateTime.tryParse((map['last_seen_at'] as String?) ?? '');
    if (id is! int || station.isEmpty || seen == null) return null;
    final instance = (map['instance'] as String?)?.trim();
    final version = (map['app_version'] as String?)?.trim();
    return OperatorPresence(
      operatorId: id,
      station: station,
      lastSeenAt: seen,
      instance: (instance == null || instance.isEmpty) ? null : instance,
      appVersion: (version == null || version.isEmpty) ? null : version,
    );
  }
}
