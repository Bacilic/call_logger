import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/audited_settings.dart';
import 'audit_service.dart';
import 'settings_secret_sealing.dart';

/// Κλειδί αποθήκευσης για URL Lansweeper στο `app_settings`.
const String kLansweeperUrlSettingKey = 'lansweeper_url';
const String kLansweeperApiUrlSettingKey = 'lansweeper_api_url';
const String kLansweeperApiKeySettingKey = 'lansweeper_api_key';
const String kLansweeperTicketViewUrlSettingKey = 'lansweeper_ticket_view_url';
const String kLansweeperOpenTicketAfterApiSubmitSettingKey =
    'lansweeper_open_ticket_after_api_submit';
const String kLansweeperTicketSubmitConfigSettingKey =
    'lansweeper_ticket_submit_config';

const String kGeminiApiKeySettingKey = 'gemini_api_key';
const String kGeminiEndpointSettingKey = 'gemini_endpoint';
const String kGeminiPrimaryModelSettingKey = 'gemini_primary_model';
const String kGeminiFallbackEnabledSettingKey = 'gemini_fallback_enabled';
const String kGeminiFallbackModelSettingKey = 'gemini_fallback_model';
const String kGeminiModelsProbeCacheSettingKey = 'gemini_models_probe_cache';

/// Υπογραφή του σπορέα «Σενάρια σφαλμάτων» ΜΕΣΑ στη δοκιμαστική βάση.
///
/// Το είδος μιας βάσης το λέει το περιεχόμενό της, ποτέ το όνομα του αρχείου:
/// η μετονομασία δεν κρύβει τη δοκιμαστική, και η επαναφορά αληθινών δεδομένων
/// πάνω στο ίδιο αρχείο σβήνει την υπογραφή μαζί με το παλιό περιεχόμενο.
const String kDebugScenarioSignatureSettingKey = 'debug_scenario_signature';

/// Προεπιλεγμένο URL φόρμας νέου αιτήματος Lansweeper (web).
const String kDefaultLansweeperUrl =
    'http://10.10.201.22:81/helpdesk/NewTicket.aspx?tid=-7';

/// Προεπιλεγμένο URL προβολής υπάρχοντος ticket (`{tid}` = αριθμός ticket).
const String kDefaultLansweeperTicketViewUrl =
    'http://10.10.201.22:81/helpdesk/ticket.aspx?tid={tid}';

/// Δείγμα αριθμού αιτήματος για τον «Έλεγχο συνδέσμου» προβολής ticket, όταν
/// καμία κλήση δεν έχει ακόμη καταχωρημένο αίτημα.
const String kSampleLansweeperTicketId = '17132';

/// Παράδειγμα URL τελικού σημείου API (`api.aspx`) για υποδείξεις.
const String kExampleLansweeperApiUrl = 'http://10.10.201.22:81/api.aspx';

/// Ελαφρύ repository για ρυθμίσεις `app_settings` (key-value).
class SettingsRepository {
  SettingsRepository(this.db);

  final Database db;

  Future<void> _ensureTable({DatabaseExecutor? executor}) async {
    final e = executor ?? db;
    await e.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');
  }

  Future<String?> getSetting(String key, {DatabaseExecutor? executor}) async {
    final e = executor ?? db;
    await _ensureTable(executor: e);
    final rows = await e.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final stored = rows.first['value'] as String?;
    if (stored == null || !kSealedSettingKeys.contains(key)) return stored;
    return unsealSettingValue(stored);
  }

  Future<void> saveSetting(
    String key,
    String value, {
    DatabaseExecutor? executor,
  }) async {
    final e = executor ?? db;
    await _ensureTable(executor: e);
    final label = kAuditedSettingLabels[key];
    final previous = label == null ? null : await getSetting(key, executor: e);
    await e.insert('app_settings', {
      'key': key,
      'value': kSealedSettingKeys.contains(key)
          ? sealSettingValue(value)
          : value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    // Μόνο ποια ρύθμιση άλλαξε, ποιος και πότε — ποτέ η τιμή, που μπορεί να
    // είναι κλειδί API. Η ίδια τιμή ξανά δεν είναι αλλαγή.
    if (label != null && (previous ?? '') != value) {
      await AuditService.log(
        e,
        action: AuditActions.modifySetting,
        userPerforming: AuditService.performingUser(),
        entityType: AuditEntityTypes.setting,
        entityName: label,
      );
    }
  }

  /// Ατομική αντικατάσταση με σύγκριση: γράφει τη [newValue] ΜΟΝΟ αν η
  /// αποθηκευμένη τιμή είναι ακόμη η [expectedValue] (ή δεν υπάρχει καθόλου
  /// γραμμή, όταν `expectedValue == null`). Επιστρέφει true αν κέρδισε.
  ///
  /// Είναι η «δέσμευση» δύο ταυτόχρονων εγγραφέων της ίδιας ρύθμισης (π.χ.
  /// δύο μηχανήματα που οφείλουν αυτόματο αντίγραφο): όποιος χάσει την κούρσα
  /// βλέπει false και κάνει πίσω, αντί να πατήσει σιωπηλά τη φρέσκια τιμή.
  Future<bool> compareAndSetSetting(
    String key,
    String? expectedValue,
    String newValue, {
    DatabaseExecutor? executor,
  }) async {
    // Η σφραγίδα αλλάζει σε κάθε εγγραφή, ώστε η ίδια τιμή να μη φαίνεται ίδια
    // στη βάση. Άρα η σύγκριση «είναι ακόμη αυτό που διάβασα;» δεν μπορεί να
    // πετύχει ποτέ για σφραγισμένο κλειδί — και θα αποτύγχανε σιωπηλά.
    if (kSealedSettingKeys.contains(key)) {
      throw ArgumentError.value(
        key,
        'key',
        'Η ατομική αντικατάσταση δεν υποστηρίζεται για σφραγισμένη ρύθμιση· '
            'χρησιμοποίησε saveSetting.',
      );
    }
    final e = executor ?? db;
    await _ensureTable(executor: e);
    if (expectedValue == null) {
      final inserted = await e.rawUpdate(
        'INSERT OR IGNORE INTO app_settings(key, value) VALUES(?, ?)',
        [key, newValue],
      );
      return inserted > 0;
    }
    final updated = await e.rawUpdate(
      'UPDATE app_settings SET value = ? WHERE key = ? AND value = ?',
      [newValue, key, expectedValue],
    );
    return updated > 0;
  }

  /// Σφραγίζει όσα μυστικά γράφτηκαν πριν μπει το σφράγισμα.
  ///
  /// Τρέχει στην εκκίνηση και είναι ακίνδυνο να ξανατρέξει: ό,τι φέρει ήδη
  /// σφραγίδα προσπερνιέται. Επιστρέφει πόσα σφραγίστηκαν, για το ίχνος.
  Future<int> sealUnsealedSecrets({DatabaseExecutor? executor}) async {
    final e = executor ?? db;
    await _ensureTable(executor: e);
    var sealed = 0;
    for (final key in kSealedSettingKeys) {
      final rows = await e.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (rows.isEmpty) continue;
      final stored = rows.first['value'] as String?;
      if (stored == null || stored.isEmpty) continue;
      if (isSealedSettingValue(stored)) continue;
      await e.update(
        'app_settings',
        {'value': sealSettingValue(stored)},
        where: 'key = ?',
        whereArgs: [key],
      );
      sealed++;
    }
    return sealed;
  }

  /// Πόσες φορές ξαναδοκιμάζει η [updateSetting] όταν χάσει τη δέσμευση.
  ///
  /// Μία χαμένη κούρσα είναι φυσιολογική· πέντε στη σειρά σημαίνει μηχάνημα
  /// που γράφει ασταμάτητα, κατάσταση που δεν συμβαίνει στην πράξη.
  static const int _updateAttempts = 5;

  /// **Στοχευμένη αλλαγή** — ο σωστός τρόπος για ρύθμιση που στοιβάζει πολλές
  /// επιλογές σε ΜΙΑ τιμή (JSON ή λίστα).
  ///
  /// Οι απλές ρυθμίσεις είναι κλειδί-τιμή, οπότε δύο διαχειριστές που αλλάζουν
  /// **διαφορετικά** πράγματα δεν ενοχλούν ο ένας τον άλλον. Όπου όμως πολλές
  /// επιλογές ζουν σε ένα κλειδί, η [saveSetting] ξαναγράφει την τιμή ολόκληρη
  /// από την εικόνα που κρατά η οθόνη — και η αλλαγή του πρώτου εξαφανίζεται.
  ///
  /// Η [change] δέχεται την **τρέχουσα αποθηκευμένη** τιμή (`null` = δεν
  /// υπάρχει ακόμη) και επιστρέφει τη νέα. Η εγγραφή γίνεται με ατομική
  /// δέσμευση: αν κάποιος πρόλαβε, η [change] ξανατρέχει πάνω στη φρέσκια τιμή.
  /// Γι' αυτό πρέπει να είναι **καθαρή** — να αλλάζει μόνο ό,τι άγγιξε ο
  /// χρήστης και να μη στηρίζεται σε τίποτα που αλλάζει ανά κλήση.
  ///
  /// Επιστρέφει ό,τι όντως αποθηκεύτηκε: ο καλών ενημερώνει την οθόνη του με
  /// αυτό, όχι με τη δική του παλιά εικόνα.
  Future<String> updateSetting(
    String key,
    String Function(String? current) change, {
    DatabaseExecutor? executor,
  }) async {
    final e = executor ?? db;
    late String next;
    for (var attempt = 0; attempt < _updateAttempts; attempt++) {
      final current = await getSetting(key, executor: e);
      next = change(current);
      if (await compareAndSetSetting(key, current, next, executor: e)) {
        return next;
      }
    }
    // Η αλλαγή γράφεται τότε χωρίς δέσμευση, αλλά πάνω στην τελευταία φρέσκια
    // εικόνα: ό,τι χειρότερο μπορεί να χαθεί είναι εγγραφή κλάσματος
    // δευτερολέπτου, ενώ το να μη γραφτεί καθόλου η επιλογή του χρήστη είναι
    // σίγουρη ζημιά.
    await saveSetting(key, next, executor: e);
    return next;
  }
}
