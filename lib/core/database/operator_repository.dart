import 'package:sqflite_common/sqlite_api.dart';

import '../../features/operators/services/operator_save_conflict.dart';
import '../models/operator.dart';
import '../utils/search_text_normalizer.dart';
import '../utils/display_text_sort.dart';
import 'operator_audit.dart';

/// Persistence των χρηστών της εφαρμογής (πίνακας `operators`).
///
/// Δεν έχει σχέση με το `UserRepository`: εκείνο χειρίζεται τους **υπαλλήλους
/// του νοσοκομείου**. Εδώ ζουν όσοι χειρίζονται την εφαρμογή.
class OperatorRepository {
  OperatorRepository(this.db);

  final DatabaseExecutor db;

  static const String tableName = 'operators';

  /// Όλα τα προφίλ, με τους διαχειριστές πρώτους και μετά αλφαβητικά.
  Future<List<Operator>> getAll() async {
    final rows = await db.query(tableName);
    final operators = [for (final row in rows) Operator.fromMap(row)];
    return [
      ...sortedForDisplay(
        operators.where((o) => o.isAdmin),
        (o) => [o.displayName],
      ),
      ...sortedForDisplay(
        operators.where((o) => !o.isAdmin),
        (o) => [o.displayName],
      ),
    ];
  }

  /// Το προφίλ που κατέχει αυτόν τον λογαριασμό Windows — **ενεργό ή όχι**·
  /// `null` όταν δεν υπάρχει.
  ///
  /// **Και οι δύο πλευρές της σύγκρισης** περνούν από τον ίδιο κανονικοποιητή,
  /// ώστε «VDrosos», «vdrosos» και «GNK\Drosos» να είναι το ίδιο πρόσωπο. Το
  /// ζητούμενο κανονικοποιείται πάντα· η αποθηκευμένη τιμή κανονικοποιείται
  /// όταν η ακριβής σύγκριση δεν βρει τίποτα.
  ///
  /// Η απουσία φίλτρου ενεργών είναι σκόπιμη: ο έλεγχος «κατέχει ήδη κάποιος αυτόν τον
  /// λογαριασμό;» της φόρμας χρηστών οφείλει να βλέπει και τα απενεργοποιημένα,
  /// αλλιώς ο ίδιος λογαριασμός θα δινόταν σε δεύτερο προφίλ και η αναγνώριση
  /// θα διάλεγε τυχαία μόλις ξαναενεργοποιούνταν το πρώτο.
  ///
  /// Όποιος τη χρησιμοποιεί για **ταυτοποίηση** πρέπει να απορρίπτει ο ίδιος τα
  /// απενεργοποιημένα — δες [OperatorIdentity.resolveAndActivate].
  Future<Operator?> findByWindowsAccount(String? rawAccount) async {
    final account = normalizeWindowsAccount(rawAccount);
    if (account == null) return null;
    final rows = await db.query(
      tableName,
      where: 'windows_account = ?',
      whereArgs: [account],
      limit: 1,
    );
    if (rows.isNotEmpty) return Operator.fromMap(rows.first);

    // Η αποθηκευμένη τιμή μπορεί να μην είναι κανονικοποιημένη: μια γραφή σαν
    // «GNK\Drosos» από παλαιότερη έκδοση ή από το χέρι είναι ο ίδιος
    // λογαριασμός, και η καρτέλα τον δείχνει έτσι — αλλά η ακριβής σύγκριση δεν
    // τον βρίσκει. Τότε συγκρίνουμε περνώντας **και τις δύο** πλευρές από τον
    // ίδιο κανονικοποιητή, ώστε «ίδιος λογαριασμός» να έχει μία μόνο σημασία.
    //
    // Δεύτερη διαδρομή και όχι μοναδική: η ακριβής σύγκριση απαντά από το
    // ευρετήριο και καλύπτει ό,τι γράφει η εφαρμογή σήμερα. Εδώ φτάνουμε μόνο
    // όταν δεν βρέθηκε τίποτα, και ο πίνακας των χειριστών μετρά λίγες γραμμές.
    final all = await db.query(tableName);
    for (final row in all) {
      final stored = normalizeWindowsAccount(row['windows_account'] as String?);
      if (stored == account) return Operator.fromMap(row);
    }
    return null;
  }

  Future<Operator?> findById(int id) async {
    final rows = await db.query(
      tableName,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Operator.fromMap(rows.first);
  }

  Future<int> count() async {
    final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM $tableName');
    if (rows.isEmpty) return 0;
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  /// Πόσα προφίλ μπορούν να χρησιμοποιηθούν — τα απενεργοποιημένα δεν μετρούν.
  Future<int> countActive() async {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM $tableName WHERE is_active = 1',
    );
    if (rows.isEmpty) return 0;
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  /// Πόσοι διαχειριστές μπορούν να **συνδεθούν** — ο τελευταίος δεν
  /// επιτρέπεται να χαθεί.
  ///
  /// Μετρά μόνο τους ενεργούς, και το όνομα το λέει: ο απενεργοποιημένος
  /// διαχειριστής δεν προσφέρεται πουθενά προς επιλογή, οπότε ως δικλείδα
  /// είναι φάντασμα. Μετρώντας τον, ο φρουρός επέτρεπε να ξεσημανθεί ο
  /// τελευταίος ενεργός — και η βάση κλείδωνε: χωρίς διαχειριστή κανείς δεν
  /// μπορεί να ορίσει διαχειριστή.
  Future<int> countActiveAdmins() async {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM $tableName WHERE is_admin = 1 AND is_active = 1',
    );
    if (rows.isEmpty) return 0;
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  /// Άλλο προφίλ με ισοδύναμο εμφανιζόμενο όνομα.
  ///
  /// Το Ιστορικό κρατά **ονόματα**, όχι παραπομπές: δύο ίδια ονόματα δεν
  /// ξεχωρίζουν ποτέ ξανά.
  ///
  /// Η σύγκριση γίνεται στον κώδικα και όχι με `COLLATE NOCASE`: η συλλογή
  /// της SQLite αγνοεί πεζά/κεφαλαία **μόνο στα λατινικά**, οπότε «Μαρία Π.»
  /// και «μαρία π.» θα περνούσαν ως διαφορετικοί άνθρωποι. Ο κανονικοποιητής
  /// της εφαρμογής ισοπεδώνει και τους τόνους — που είναι το ζητούμενο, αφού
  /// «Μαρια» και «Μαρία» ούτε αυτά ξεχωρίζουν σε μια λίστα ιστορικού.
  Future<Operator?> findByDisplayName(
    String displayName, {
    int? excludeId,
  }) async {
    final target = SearchTextNormalizer.normalizeForSearch(displayName.trim());
    if (target.isEmpty) return null;
    for (final row in await db.query(tableName)) {
      final candidate = Operator.fromMap(row);
      if (candidate.id == excludeId) continue;
      final normalized = SearchTextNormalizer.normalizeForSearch(
        candidate.displayName,
      );
      if (normalized == target) return candidate;
    }
    return null;
  }

  /// Νέο προφίλ **μαζί** με την εγγραφή του στο Ιστορικό, σε μία συναλλαγή:
  /// ή γράφονται και τα δύο, ή κανένα. Η πύλη για κάθε ενέργεια χρήστη· το
  /// σκέτο [insert] μένει για στήσιμο δεδομένων χωρίς ίχνος.
  ///
  /// Το [beforeAudit] τρέχει ανάμεσα στην εγγραφή και στο Ιστορικό — εκεί η
  /// πρώτη σύσταση ενεργοποιεί την ταυτότητα, ώστε η εγγραφή να γράψει
  /// «ποιος» και όχι «—».
  Future<Operator> insertRecorded(
    Operator operator, {
    void Function(Operator created)? beforeAudit,
  }) {
    return inTransaction((repository) async {
      final created = await repository.insert(operator);
      beforeAudit?.call(created);
      await OperatorAudit.logCreated(repository.db, created);
      return created;
    });
  }

  /// Αλλαγή προφίλ **μαζί** με την εγγραφή της στο Ιστορικό, σε μία
  /// συναλλαγή. Ο φρουρός διένεξης του [update] τρέχει μέσα της, με
  /// αφετηρία το [before].
  Future<void> updateRecorded(
    Operator operator, {
    required Operator before,
    bool force = false,
  }) {
    return inTransaction((repository) async {
      await repository.update(operator, expected: before, force: force);
      await OperatorAudit.logUpdated(
        repository.db,
        before: before,
        after: operator,
      );
    });
  }

  /// Τρέχει το [body] μέσα σε συναλλαγή. Αν ο καλών έδωσε ήδη ανοιχτή
  /// συναλλαγή, γράφει μέσα της: μια φωλιασμένη θα περίμενε τον εαυτό της.
  Future<T> inTransaction<T>(
    Future<T> Function(OperatorRepository repository) body,
  ) {
    final executor = db;
    if (executor is Database) {
      return executor.transaction((txn) => body(OperatorRepository(txn)));
    }
    return body(this);
  }

  /// Καταχωρεί νέο προφίλ και επιστρέφει το αποθηκευμένο, με το id του.
  ///
  /// **Χωρίς ίχνος στο Ιστορικό.** Οι ενέργειες χρήστη περνούν από το
  /// [insertRecorded].
  Future<Operator> insert(Operator operator) async {
    final data = Map<String, Object?>.from(operator.toMap())..remove('id');
    final id = await db.insert(tableName, data);
    return operator.copyWith(id: id);
  }

  /// Ενημερώνει υπάρχον προφίλ. Χωρίς id δεν υπάρχει τι να ενημερωθεί.
  ///
  /// Το [expected] είναι η εικόνα **που είχε φορτώσει η φόρμα**. Είναι
  /// υποχρεωτικό — και δεκτικό `null` μόνο ρητά — γιατί η αποθήκευση γράφει
  /// ολόκληρη τη γραμμή: χωρίς αφετηρία, ο δεύτερος διαχειριστής σβήνει ό,τι
  /// έδωσε ο πρώτος και κανείς δεν το μαθαίνει. Με προαιρετική παράμετρο ο
  /// επόμενος καλών θα την παρέλειπε χωρίς να το προσέξει.
  ///
  /// Με [force] `true` η εγγραφή περνά παρά τη διένεξη: ο χρήστης είδε τι
  /// άλλαξε και επέλεξε να κρατήσει τη δική του εικόνα.
  ///
  /// Πετά [OperatorStaleException] **πριν** γράψει οτιδήποτε.
  ///
  /// **Χωρίς ίχνος στο Ιστορικό.** Οι ενέργειες χρήστη περνούν από το
  /// [updateRecorded].
  Future<void> update(
    Operator operator, {
    required Operator? expected,
    bool force = false,
  }) async {
    final id = operator.id;
    if (id == null) {
      throw ArgumentError.value(
        operator,
        'operator',
        'Το προφίλ δεν έχει αποθηκευτεί ακόμη — δεν υπάρχει id για ενημέρωση.',
      );
    }
    if (!force && expected != null) {
      final conflict = await conflictFor(
        expected: expected,
        attempted: operator,
      );
      if (conflict != null) throw OperatorStaleException(conflict);
    }
    final data = Map<String, Object?>.from(operator.toMap())..remove('id');
    await db.update(tableName, data, where: 'id = ?', whereArgs: [id]);
  }

  /// Άλλαξε το προφίλ από τότε που το διάβασε η φόρμα; `null` = καθαρό.
  ///
  /// Δεν υπάρχει `updated_at` στα προφίλ, οπότε η διένεξη κρίνεται από τις
  /// **τιμές** — και είναι ακριβέστερο: ό,τι δεν άλλαξε δεν είναι διένεξη.
  ///
  /// Ζει χωριστά από το [update] ώστε ο καλών να μπορεί να ρωτήσει **πρώτος**,
  /// πριν από τους δικούς του κανόνες. Ένας έλεγχος που τρέχει μετά τους
  /// υπόλοιπους δίνει σωστή προστασία με λάθος αιτιολογία: ο χρήστης διαβάζει
  /// «πρέπει να μείνει ένας διαχειριστής» ενώ το πραγματικό θέμα είναι ότι η
  /// καρτέλα του είναι παλιά.
  Future<OperatorSaveConflict?> conflictFor({
    required Operator expected,
    required Operator attempted,
  }) async {
    final id = attempted.id ?? expected.id;
    if (id == null) return null;
    final current = await findById(id);
    if (current == null) return null;
    final conflict = OperatorSaveConflict(
      expected: expected,
      fresh: current,
      attempted: attempted,
    );
    return conflict.hasChanges ? conflict : null;
  }
}
