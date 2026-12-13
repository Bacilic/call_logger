import '../../../core/database/database_helper.dart';
import '../../../core/database/settings_repository.dart';
import '../models/database_backup_settings.dart';

/// **Η μία πύλη** για τις ενεργές ρυθμίσεις αντιγράφων ασφαλείας.
///
/// Από τη Φάση 2 του μηχανισμού αντιγράφων, το «δέμα» είναι **μία κοινή
/// ρύθμιση της βάσης** (`app_settings`), ίδια για όλους: ο διαχειριστής την
/// ορίζει και όποιος έχει το δικαίωμα την εκτελεί απαράλλαχτη — αλλιώς ο
/// εφεδρικός θα έπαιρνε «επίσημο» αντίγραφο με δικές του, άγνωστες ρυθμίσεις.
///
/// Η πύλη ΔΕΝ επιβάλλει δικαίωμα — την επιβολή την κάνουν τα σημεία δράσης
/// (χρονιστής, κλείσιμο, οθόνη ρυθμίσεων), ώστε π.χ. η κατάσταση αποτυχίας
/// να γράφεται από όποιον όντως εκτέλεσε.
///
/// Συνειδητή εξαίρεση: η υπόδειξη φακέλου προορισμού **ξένης** (κλειστής)
/// βάσης (`backup_destination_hint.dart`) διαβάζει την κοινή θέση του άλλου
/// αρχείου με ωμό ερώτημα — δεν περνά από εδώ.
abstract final class ActiveBackupSettings {
  /// Οι ενεργές ρυθμίσεις — ποτέ `null`: χωρίς αποθηκευμένη τιμή επιστρέφονται
  /// οι προεπιλογές.
  static Future<DatabaseBackupSettings> read() async =>
      (await readWithRaw()).settings;

  /// Όπως η [read], αλλά επιστρέφει ΚΑΙ το ωμό αποθηκευμένο JSON — το
  /// «αναμενόμενο» της ατομικής δέσμευσης [tryReplace]. Η σύγκριση γίνεται
  /// πάνω στο ωμό κείμενο, όχι σε ξαναγραμμένη μορφή: JSON παλιάς έκδοσης με
  /// επιπλέον πεδία δεν κάνει roundtrip χαρακτήρα-χαρακτήρα.
  static Future<({DatabaseBackupSettings settings, String? raw})>
  readWithRaw() async {
    final db = await DatabaseHelper.instance.database;
    final raw = await SettingsRepository(db)
        .getSetting(DatabaseBackupSettings.appSettingsKey);
    return (settings: DatabaseBackupSettings.fromJsonString(raw), raw: raw);
  }

  /// Ατομική δέσμευση: γράφει τη [replacement] ΜΟΝΟ αν το αποθηκευμένο ωμό
  /// JSON είναι ακόμη το [expectedRaw] (από την [readWithRaw]). False =
  /// κάποιος άλλος πρόλαβε να γράψει — ο καλών ξαναδιαβάζει και ξανακρίνει.
  ///
  /// Έτσι δύο μηχανήματα που οφείλουν ταυτόχρονα αυτόματο αντίγραφο δεν
  /// βγάζουν ποτέ διπλό: όποιο κερδίσει τη δέσμευση προχωρά, το άλλο βλέπει
  /// στο επόμενο τικ ότι το αντίγραφο μόλις πάρθηκε.
  static Future<bool> tryReplace({
    required String? expectedRaw,
    required DatabaseBackupSettings replacement,
  }) async {
    final db = await DatabaseHelper.instance.database;
    return SettingsRepository(db).compareAndSetSetting(
      DatabaseBackupSettings.appSettingsKey,
      expectedRaw,
      replacement.toJsonString(),
    );
  }

  /// **Στοχευμένη αλλαγή** — ο μόνος σωστός τρόπος να αλλάξει μία επιλογή.
  ///
  /// Το δέμα στοιβάζει σε ΕΝΑ κλειδί και τις επιλογές του διαχειριστή και τη
  /// λογιστική εκτέλεσης (ποιο αντίγραφο πάρθηκε, πότε, με ποιο αποτύπωμα).
  /// Γράφοντας ολόκληρο το δέμα από μια εικόνα που φορτώθηκε νωρίτερα, ένα
  /// απλό τσεκάρισμα σβήνει τη σφραγίδα του αντιγράφου που μόλις πήρε το άλλο
  /// μηχάνημα — και ο χρονιστής ξαναπαίρνει αντίγραφο που υπάρχει ήδη.
  ///
  /// Η [change] εφαρμόζεται πάνω στην **τρέχουσα αποθηκευμένη** τιμή, όχι σε
  /// αντίγραφο της οθόνης, και γράφεται με ατομική δέσμευση. Έτσι επιβιώνουν
  /// **και** η δική μου αλλαγή **και** ό,τι άγγιξε στο μεταξύ ο συνάδελφος.
  ///
  /// Επιστρέφει ό,τι αποθηκεύτηκε — ο καλών ενημερώνει την οθόνη του με αυτό
  /// και όχι με τη δική του παλιά εικόνα.
  static Future<DatabaseBackupSettings> update(
    DatabaseBackupSettings Function(DatabaseBackupSettings current) change,
  ) async {
    final db = await DatabaseHelper.instance.database;
    final storedRaw = await SettingsRepository(db).updateSetting(
      DatabaseBackupSettings.appSettingsKey,
      (raw) =>
          change(DatabaseBackupSettings.fromJsonString(raw)).toJsonString(),
    );
    return DatabaseBackupSettings.fromJsonString(storedRaw);
  }

  /// Αντικαθιστά **ολόκληρο** το δέμα — μόνο όταν αυτό είναι όντως το ζητούμενο.
  ///
  /// Για αλλαγή μεμονωμένης επιλογής χρησιμοποιείται η [update]: εδώ ό,τι δεν
  /// περιέχεται στις [settings] χάνεται, μαζί και η λογιστική του άλλου
  /// μηχανήματος. Το όνομα το λέει επίτηδες ωμά.
  static Future<void> overwriteAll(DatabaseBackupSettings settings) async {
    final db = await DatabaseHelper.instance.database;
    await SettingsRepository(db).saveSetting(
      DatabaseBackupSettings.appSettingsKey,
      settings.toJsonString(),
    );
  }
}
