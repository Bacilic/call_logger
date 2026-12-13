import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sqflite_common/sqflite.dart';

import 'database_helper.dart';
import 'database_reachability.dart';

/// Η επανασύνδεση με την ίδια βάση, όταν η σύνδεση της εφαρμογής έχει πεθάνει.
///
/// **Ό,τι είναι ανοιχτό στην οθόνη μένει.** Είναι η ίδια βάση, άρα δεν
/// καθαρίζει καμία φόρμα και κανένα φίλτρο, αντίθετα με την αλλαγή βάσης.
///
/// Τρία βήματα, και το καθένα με όριο χρόνου:
/// 1. **Η νεκρή σύνδεση αφήνεται** χωρίς να της ζητηθεί εγγραφή. Το κλείσιμό
///    της περιμένει λίγο, ώστε να ελευθερώσει τα κλειδώματά της στο αρχείο·
///    αν κρεμάσει, εγκαταλείπεται.
/// 2. **Ανοίγει καινούργια σύνδεση** στην ίδια διαδρομή, από το κανονικό
///    άνοιγμα της εφαρμογής.
/// 3. **Δοκιμαστική εγγραφή** που δεν αφήνει ίχνος. Η νεκρή σύνδεση μπορεί να
///    κρατά ακόμα κλείδωμα στο αρχείο (δοκιμή πεδίου 24/09): τότε η νέα
///    σύνδεση διαβάζει αλλά δεν γράφει, και η επανασύνδεση δηλώνεται
///    αποτυχημένη — η λωρίδα δεν σβήνει πάνω σε σύνδεση που δεν μπορεί να
///    αποθηκεύσει.
class DatabaseReconnect {
  DatabaseReconnect({
    Database? Function()? detach,
    Future<Database> Function()? open,
    this.closeTimeout = const Duration(seconds: 5),
    this.openTimeout = const Duration(seconds: 30),
    this.writeProbeTimeout = const Duration(seconds: 10),
  }) : _detach = detach ?? DatabaseHelper.instance.detachConnection,
       _open = open ?? (() => DatabaseHelper.instance.database);

  final Database? Function() _detach;
  final Future<Database> Function() _open;

  /// Πόσο περιμένει το κλείσιμο της νεκρής σύνδεσης πριν την εγκαταλείψει.
  final Duration closeTimeout;

  /// Πόσο περιμένει το άνοιγμα της νέας σύνδεσης.
  final Duration openTimeout;

  /// Πόσο περιμένει η δοκιμαστική εγγραφή.
  final Duration writeProbeTimeout;

  /// Η επανασύνδεση που τρέχει τώρα, αν τρέχει. Ένα δεύτερο κλικ την
  /// περιμένει αντί να ξεκινήσει δεύτερη πάνω στη μισή πρώτη.
  static Future<bool>? _inFlight;

  /// Επιστρέφει `true` όταν η νέα σύνδεση και διαβάζει και γράφει.
  Future<bool> run() => _inFlight ??= _run().whenComplete(() {
    _inFlight = null;
  });

  Future<bool> _run() async {
    final dead = _detach();
    if (dead != null) await _closeQuietly(dead);
    try {
      final db = await _open().timeout(openTimeout);
      await _writeProbe(db).timeout(writeProbeTimeout);
      return true;
    } catch (e) {
      debugPrint('Η επανασύνδεση με τη βάση απέτυχε: $e');
      return false;
    }
  }

  /// Το κλείσιμο της νεκρής σύνδεσης. Αποτυχία ή κρέμασμα δεν εμποδίζουν τη
  /// νέα σύνδεση: η παλιά δεν χρησιμοποιείται πια από κανέναν.
  Future<void> _closeQuietly(Database dead) async {
    try {
      await dead.close().timeout(closeTimeout);
    } catch (e) {
      debugPrint('Η νεκρή σύνδεση δεν έκλεισε, εγκαταλείπεται: $e');
    }
  }

  /// Μια συναλλαγή που πιάνει το αρχείο όπως το πιάνει η ολοκλήρωση μιας
  /// εγγραφής, και κλείνει χωρίς αλλαγή. Αποκλειστική επίτηδες: η εγγραφή
  /// ολοκληρώνεται μόνο αν κανείς άλλος δεν κρατά το αρχείο, ούτε για
  /// ανάγνωση — και η νεκρή σύνδεση μπορεί να κρατά ακριβώς τέτοιο κλείδωμα.
  /// Κρατά χιλιοστά του δευτερολέπτου· ένας συνάδελφος που διαβάζει εκείνη τη
  /// στιγμή απλώς περιμένει, όπως σε κάθε αποθήκευση.
  static Future<void> _writeProbe(Database db) => db.transaction(
    (txn) => txn.rawQuery('PRAGMA data_version'),
    exclusive: true,
  );
}

/// Επανασύνδεση και ενημέρωση του φύλακα: σε επιτυχία η λωρίδα της νεκρής
/// σύνδεσης σβήνει. Σε αποτυχία τίποτα δεν αλλάζει — η λωρίδα μένει, και
/// προσφέρει ακόμα την επανεκκίνηση.
Future<bool> reconnectDatabase(
  DatabaseReachabilityNotifier watcher, {
  DatabaseReconnect? reconnect,
}) async {
  final ok = await (reconnect ?? DatabaseReconnect()).run();
  if (ok) watcher.connectionReplaced();
  return ok;
}
