// Η ένδειξη «ελάχιστη έκδοση σχήματος που διαβάζει σωστά αυτή τη βάση».
//
// Η υποβάθμιση μιας νεότερης βάσης κρίνει τη **δομή** του αρχείου: αν οι
// πίνακες και οι στήλες που περιμένει η εφαρμογή υπάρχουν αυτούσιοι, το
// αρχείο γίνεται ξανά δικό της. Μια αναβάθμιση όμως μπορεί να αλλάξει το
// **νόημα** των δεδομένων χωρίς να αγγίξει τη δομή: π.χ. να σφραγίσει
// κλειδιά API που μια παλιότερη έκδοση θα διάβαζε ως σκουπίδια. Τέτοια
// αλλαγή φαίνεται μόνο αν η ίδια η αναβάθμιση το δηλώσει μέσα στη βάση.
//
// Κάθε τέτοιο βήμα καλεί το [raiseMinimumReaderSchema] με την έκδοσή του
// και μια φράση για το τι άλλαξε. Η υποβάθμιση διαβάζει την ένδειξη και
// αρνείται, λέγοντας τι θα χαλούσε. Στη v1 δεν τη γράφει ακόμη κανείς·
// υπάρχει ώστε κάθε εφαρμογή της νέας αρίθμησης να τη διαβάζει από την
// πρώτη μέρα.

import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Το κλειδί της ένδειξης στο `app_settings`.
const String kMinimumReaderSchemaSettingKey = 'schema_minimum_reader';

/// «Όχι κάτω από την έκδοση σχήματος [version], γιατί [reason]».
class MinimumReaderSchema {
  const MinimumReaderSchema({required this.version, required this.reason});

  /// Η χαμηλότερη έκδοση σχήματος που διαβάζει σωστά τα δεδομένα.
  final int version;

  /// Τι άλλαξε — ολοκληρωμένη ελληνική φράση, έτοιμη για τον χρήστη.
  final String reason;
}

/// Διαβάζει την ένδειξη· `null` όταν δεν υπάρχει ή δεν διαβάζεται.
///
/// Δεν γράφει τίποτα, ώστε να τρέχει και σε αρχείο ανοιγμένο μόνο για
/// ανάγνωση. Αλλοιωμένη τιμή δεν ρίχνει την εφαρμογή: λογαριάζεται ως
/// «καμία ένδειξη», και την υποβάθμιση την κρίνει τότε μόνο η δομή.
Future<MinimumReaderSchema?> readMinimumReaderSchema(
  DatabaseExecutor db,
) async {
  try {
    final rows = await db.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [kMinimumReaderSchemaSettingKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final raw = rows.first['value'];
    if (raw is! String) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final version = decoded['version'];
    final reason = decoded['reason'];
    if (version is! int || version <= 0) return null;
    if (reason is! String || reason.trim().isEmpty) return null;
    return MinimumReaderSchema(version: version, reason: reason.trim());
  } catch (_) {
    return null;
  }
}

/// Ανεβάζει την ένδειξη στην [version] με τον λόγο [reason].
///
/// Η ένδειξη μόνο ανεβαίνει: χαμηλότερη έκδοση από την αποθηκευμένη
/// αγνοείται, γιατί η παλαιότερη αλλαγή ισχύει ακόμη. Στην ίδια έκδοση οι
/// λόγοι προστίθενται, ώστε η άρνηση να τους λέει όλους.
Future<void> raiseMinimumReaderSchema(
  DatabaseExecutor db, {
  required int version,
  required String reason,
}) async {
  final current = await readMinimumReaderSchema(db);
  final String nextReason;
  if (current == null || version > current.version) {
    nextReason = reason.trim();
  } else if (version == current.version) {
    if (current.reason.contains(reason.trim())) return;
    nextReason = '${current.reason} · ${reason.trim()}';
  } else {
    return;
  }
  await db.insert('app_settings', {
    'key': kMinimumReaderSchemaSettingKey,
    'value': jsonEncode({'version': version, 'reason': nextReason}),
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}

/// Η φράση που εμποδίζει την υποβάθμιση στην [appSchemaVersion], ή `null`
/// όταν η ένδειξη δεν την αφορά.
String? minimumReaderBlocker(
  MinimumReaderSchema? floor, {
  required int appSchemaVersion,
}) {
  if (floor == null || floor.version <= appSchemaVersion) return null;
  return 'τα δεδομένα δεν διαβάζονται σωστά κάτω από την έκδοση σχήματος '
      '${floor.version}: ${floor.reason}';
}
