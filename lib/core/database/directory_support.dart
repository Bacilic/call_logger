import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../utils/search_text_normalizer.dart';
import 'audit_service.dart';
import 'calls_search_index.dart';

/// Οι ιστορικές συνδέσεις ενός τηλεφώνου ή εξοπλισμού: πόσες είναι και πότε
/// ήταν η τελευταία της κάθε κατηγορίας.
typedef AssetHistoryLinkCounts = ({
  int tasks,
  int calls,
  DateTime? lastTaskAt,
  DateTime? lastCallAt,
});

/// Κοινοί βοηθοί persistence καταλόγου — κοινό υπόβαθρο των repositories καταλόγου.
class DirectorySupport {
  DirectorySupport(this.db);

  final Database db;

  static const String notDeletedClause = 'COALESCE(is_deleted, 0) = 0';

  Future<String?> getSetting(String key, {DatabaseExecutor? executor}) async {
    final e = executor ?? db;
    final rows = await e.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  String sqlPlaceholders(int count) => List.filled(count, '?').join(',');

  Future<Set<String>> phoneColumnNames(DatabaseExecutor e) async =>
      (await e.rawQuery('PRAGMA table_info(phones)'))
          .map((r) => r['name'] as String)
          .toSet();

  Future<void> ensurePhonesDepartmentColumn(DatabaseExecutor executor) async {
    final names = await phoneColumnNames(executor);
    if (!names.contains('department_id')) {
      await executor.execute(
        'ALTER TABLE phones ADD COLUMN department_id INTEGER',
      );
    }
  }

  Future<void> ensurePhonesIsDeletedColumn(DatabaseExecutor executor) async {
    final names = await phoneColumnNames(executor);
    if (!names.contains('is_deleted')) {
      await executor.execute(
        'ALTER TABLE phones ADD COLUMN is_deleted INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  static String phoneDigitsOnly(String s) =>
      s.replaceAll(RegExp(r'[^0-9]'), '');

  /// Η τιμή μιας στήλης χρονοσήμανσης ως [DateTime] — τυπικά αποτέλεσμα `MAX(...)`.
  ///
  /// Δέχεται και σκέτη ημερομηνία («2026-06-12», όπως γράφεται το `calls.date`)
  /// και πλήρες ISO8601 («2026-06-12T09:41:00.000», όπως το `tasks.created_at`).
  /// Κενή ή μη αναγνωρίσιμη τιμή επιστρέφει null.
  static DateTime? readTimestamp(
    List<Map<String, dynamic>> rows,
    String column,
  ) {
    if (rows.isEmpty) return null;
    final raw = rows.first[column]?.toString().trim() ?? '';
    if (raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  /// Ο ενεργός χρήστης, για τη στήλη `user_performing` του Ιστορικού.
  ///
  /// **Δεν έχει δική του απάντηση** — προωθεί στην ίδια πηγή με όλα τα
  /// υπόλοιπα. Δύο σημεία που απαντούν στο ίδιο ερώτημα κάποια μέρα θα
  /// διαφωνήσουν σιωπηλά.
  String auditPerformingUser() => AuditService.performingUser();

  String userDisplayNameFromRow(Map<String, dynamic>? r) {
    if (r == null) return '';
    final fn = (r['first_name'] as String?)?.trim() ?? '';
    final ln = (r['last_name'] as String?)?.trim() ?? '';
    return '$fn $ln'.trim();
  }

  Future<Map<String, dynamic>?> userRowById(DatabaseExecutor e, int id) async {
    final rows = await e.query(
      'users',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<Map<String, dynamic>> departmentAuditSnapshot(
    DatabaseExecutor e,
    int? departmentId,
  ) async {
    if (departmentId == null) {
      return const {'department_id': null};
    }
    final rows = await e.query(
      'departments',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [departmentId],
      limit: 1,
    );
    final name = rows.isEmpty ? null : (rows.first['name'] as String?)?.trim();
    return {
      'department_id': departmentId,
      if (name != null && name.isNotEmpty) 'department_text': name,
    };
  }

  Future<void> applyDepartmentAuditText(
    DatabaseExecutor e,
    Map<String, dynamic> map,
  ) async {
    if (!map.containsKey('department_id')) return;
    final raw = map['department_id'];
    final id = raw is int ? raw : int.tryParse('$raw');
    if (id == null) {
      map.remove('department_text');
      return;
    }
    final snap = await departmentAuditSnapshot(e, id);
    map['department_id'] = snap['department_id'];
    if (snap.containsKey('department_text')) {
      map['department_text'] = snap['department_text'];
    } else {
      map.remove('department_text');
    }
  }

  Future<Set<int>> userPhoneIds(DatabaseExecutor e, int userId) async {
    final rows = await e.rawQuery(
      'SELECT phone_id FROM user_phones WHERE user_id = ?',
      [userId],
    );
    return rows.map((r) => r['phone_id'] as int).toSet();
  }

  // ── Συνδέσεις υπαλλήλου ↔ εξοπλισμού ─────────────────────────────────────
  //
  // Μία φορά εδώ, για τον Εξοπλισμό και τους Υπαλλήλους: τα στιγμιότυπα γράφονται
  // στο Ιστορικό ως «πριν» και «μετά» κάθε σύνδεσης, και δύο αντίγραφα θα
  // κατέγραφαν την ίδια σύνδεση διαφορετικά ανάλογα με τη φόρμα.

  /// Ποιον εξοπλισμό κρατά ο υπάλληλος (ids), μαζί με τον διαγραμμένο.
  Future<Set<int>> equipmentIdsForUser(DatabaseExecutor e, int userId) async {
    final rows = await e.query(
      'user_equipment',
      columns: ['equipment_id'],
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    return rows.map((r) => r['equipment_id'] as int?).whereType<int>().toSet();
  }

  /// Ο ενεργός εξοπλισμός του υπαλλήλου, όπως γράφεται στο Ιστορικό.
  Future<List<Map<String, dynamic>>> linkedEquipmentSnapshotsForUser(
    DatabaseExecutor e,
    int userId,
  ) async {
    final rows = await e.rawQuery(
      '''
      SELECT e.id AS id, e.code_equipment AS code
      FROM user_equipment ue
      JOIN equipment e ON e.id = ue.equipment_id
      WHERE ue.user_id = ? AND COALESCE(e.is_deleted, 0) = 0
      ORDER BY e.code_equipment COLLATE NOCASE ASC
      ''',
      [userId],
    );
    return rows
        .map((r) => <String, dynamic>{'id': r['id'], 'code': r['code']})
        .toList();
  }

  /// Οι ενεργοί κάτοχοι του εξοπλισμού, όπως γράφονται στο Ιστορικό.
  Future<List<Map<String, dynamic>>> linkedUserSnapshotsForEquipment(
    DatabaseExecutor e,
    int equipmentId,
  ) async {
    final rows = await e.rawQuery(
      '''
      SELECT u.id AS id, u.first_name AS first_name, u.last_name AS last_name
      FROM user_equipment ue
      JOIN users u ON u.id = ue.user_id
      WHERE ue.equipment_id = ? AND COALESCE(u.is_deleted, 0) = 0
      ORDER BY u.last_name COLLATE NOCASE ASC, u.first_name COLLATE NOCASE ASC
      ''',
      [equipmentId],
    );
    return rows
        .map(
          (r) => <String, dynamic>{
            'id': r['id'],
            'first_name': r['first_name'],
            'last_name': r['last_name'],
          },
        )
        .toList();
  }

  Future<Map<int, String>> idLabelMap(
    DatabaseExecutor e,
    String table,
    String labelColumn,
    Set<int> ids,
  ) async {
    if (ids.isEmpty) return {};
    final placeholders = sqlPlaceholders(ids.length);
    final rows = await e.rawQuery(
      'SELECT id, $labelColumn AS label FROM $table WHERE id IN ($placeholders)',
      ids.toList(),
    );
    final out = <int, String>{};
    for (final r in rows) {
      final id = r['id'] as int?;
      final label = r['label'] as String?;
      if (id != null && label != null) out[id] = label;
    }
    return out;
  }

  Future<Map<int, String>> phoneNumbersByIds(
    DatabaseExecutor e,
    Set<int> ids,
  ) => idLabelMap(e, 'phones', 'number', ids);

  Future<Map<int, String>> equipmentCodesByIds(
    DatabaseExecutor e,
    Set<int> ids,
  ) => idLabelMap(e, 'equipment', 'code_equipment', ids);

  static bool auditValuesEqual(dynamic a, dynamic b) =>
      AuditService.valuesEqual(a, b);

  /// Ενώνει βασικές λεπτομέρειες audit με ονομαστικές γραμμές συνδέσεων.
  static String mergeAuditDetailLines(String base, List<String> extras) {
    final parts = <String>[
      base,
      ...extras,
    ].map((s) => s.trim()).where((s) => s.isNotEmpty);
    return parts.join(' · ');
  }

  // ---------------------------------------------------------------------------
  // Φάση 3 — προέλευση παράγωγων εγγραφών audit (χωρίς αλλαγή σχήματος audit_log)
  //
  // Χάρτης αλυσίδας κατά υποβολή κλήσης (ενιαία συναλλαγή, call_id πρώτα):
  //   1. insertCallOnExecutor → ΔΗΜΙΟΥΡΓΙΑ ΚΛΗΣΗΣ (κύρια · χωρίς προέλευση)
  //   2. getOrCreateDepartmentIdByName → ΔΗΜΙΟΥΡΓΙΑ ΤΜΗΜΑΤΟΣ (παράγωγη)
  //   3. insertUser → ΔΗΜΙΟΥΡΓΙΑ ΧΡΗΣΤΗ + σύνδεση τηλεφώνων (παράγωγη)
  //   4. updateAssociationsIfNeeded → συσχέτιση εξοπλισμού/τηλεφώνου (παράγωγη)
  //   5. addDepartmentDirectPhoneInTxn → ΤΡΟΠΟΠΟΙΗΣΗ ΤΗΛΕΦΩΝΟΥ (παράγωγη, αν χρειάζεται)
  //   6. createFromCallOnExecutor → ΔΗΜΙΟΥΡΓΙΑ ΕΚΚΡΕΜΟΤΗΤΑΣ (κύρια · χωρίς προέλευση)
  //
  // Ροή UI (associate πριν submit): τα βήματα 2–4 μπορεί να τρέξουν ΠΡΙΝ το id κλήσης·
  // τότε καταγράφονται χωρίς suffix και ενημερώνονται στο τέλος της ίδιας συναλλαγής
  // μέσω [PendingAuditOriginRows.applyOriginSuffix].
  // ---------------------------------------------------------------------------

  static String auditOriginSuffixFromCall(int callId) =>
      ' — από κλήση #$callId';

  static String auditOriginSuffixFromTask(int taskId) =>
      ' — από εκκρεμότητα #$taskId';

  static final RegExp _auditOriginSuffixPattern = RegExp(
    r' — από (κλήση|εκκρεμότητα) #(\d+)$',
  );

  /// Προσθέτει ενιαίο suffix προέλευσης στο τέλος των `details` (idempotent).
  static String appendAuditOriginSuffix(String? base, String? suffix) {
    if (suffix == null || suffix.trim().isEmpty) {
      return base?.trim() ?? '';
    }
    // ΜΗΝ κάνουμε trim στο suffix — το « — » πρέπει να διατηρηθεί.
    final s = suffix.startsWith(' — ') ? suffix : ' — ${suffix.trim()}';
    final b = base?.trim() ?? '';
    if (b.isEmpty) return s;
    if (b.endsWith(s) || b.contains(s)) return b;
    return '$b$s';
  }

  /// Αφαιρεί το suffix προέλευσης από `details` (εμφάνιση UI).
  static String stripAuditOriginSuffix(String? details) {
    final t = details?.trim() ?? '';
    if (t.isEmpty) return t;
    return t.replaceFirst(_auditOriginSuffixPattern, '').trim();
  }

  /// Γραμμή «Προέλευση: Κλήση #N» / «Προέλευση: Εκκρεμότητα #N» για UI.
  static String? auditOriginDisplayLine(String? details) {
    final m = _auditOriginSuffixPattern.firstMatch(details?.trim() ?? '');
    if (m == null) return null;
    final kind = m.group(1)!;
    final id = m.group(2)!;
    if (kind == 'κλήση') return 'Προέλευση: Κλήση #$id';
    return 'Προέλευση: Εκκρεμότητα #$id';
  }

  /// Καταγραφή audit + επιστροφή id (για deferred stamping στην ίδια συναλλαγή).
  static Future<int?> auditLogReturnId(
    DatabaseExecutor executor, {
    required String action,
    required String userPerforming,
    String? details,
    String? entityType,
    int? entityId,
    String? entityName,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
    String? auditOriginSuffix,
  }) async {
    final mergedDetails = appendAuditOriginSuffix(details, auditOriginSuffix);
    await AuditService.log(
      executor,
      action: action,
      userPerforming: userPerforming,
      details: mergedDetails.isEmpty ? null : mergedDetails,
      entityType: entityType,
      entityId: entityId,
      entityName: entityName,
      oldValues: oldValues,
      newValues: newValues,
    );
    final rows = await executor.rawQuery('SELECT last_insert_rowid() AS id');
    if (rows.isEmpty) return null;
    final raw = rows.first['id'];
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse('$raw');
  }

  Future<List<String>> describeUserEntityLinkDeltaInTxn(
    DatabaseExecutor txn, {
    required int userId,
    required Set<int> beforeIds,
    required Set<int> afterIds,
    required String table,
    required String labelColumn,
    required String entityType,
  }) async {
    final removed = beforeIds.difference(afterIds);
    final added = afterIds.difference(beforeIds);
    if (removed.isEmpty && added.isEmpty) return const [];
    final ids = removed.union(added);
    final labels = switch ((table, labelColumn)) {
      ('phones', 'number') => await phoneNumbersByIds(txn, ids),
      ('equipment', 'code_equipment') => await equipmentCodesByIds(txn, ids),
      _ => await idLabelMap(txn, table, labelColumn, ids),
    };
    final lines = <String>[];
    for (final id in removed) {
      final label = labels[id] ?? '#$id';
      lines.add(_userEntityLinkDetailLine(entityType, label, linked: false));
    }
    for (final id in added) {
      final label = labels[id] ?? '#$id';
      lines.add(_userEntityLinkDetailLine(entityType, label, linked: true));
    }
    return lines;
  }

  /// «Αποσύνδεση από υπάλληλο …» για κάθε ενεργό υπάλληλο που συνδέεται με
  /// την εγγραφή [id] μέσω του [linkTable] — **πριν** σβηστούν οι συνδέσεις.
  ///
  /// Για διαγραφές τηλεφώνου ή εξοπλισμού: η εγγραφή που χάνεται γράφει στο
  /// δικό της Ιστορικό ποιους ανθρώπους άφησε πίσω.
  Future<List<String>> describeLostUsersInTxn(
    DatabaseExecutor txn, {
    required String linkTable,
    required String linkColumn,
    required int id,
  }) async {
    final rows = await txn.rawQuery(
      'SELECT u.first_name, u.last_name FROM $linkTable l '
      'JOIN users u ON u.id = l.user_id '
      'WHERE l.$linkColumn = ? AND COALESCE(u.is_deleted, 0) = 0 '
      'ORDER BY u.last_name, u.first_name',
      [id],
    );
    return [
      for (final r in rows)
        if (userDisplayNameFromRow(r).isNotEmpty)
          'Αποσύνδεση από υπάλληλο ${userDisplayNameFromRow(r)}',
    ];
  }

  /// «Αποσύνδεση από τμήμα …» για κάθε ενεργό τμήμα που έχει το τηλέφωνο
  /// [phoneId] ως κοινόχρηστο — **πριν** σβηστούν οι συνδέσεις.
  Future<List<String>> describeLostDepartmentsOfPhoneInTxn(
    DatabaseExecutor txn,
    int phoneId,
  ) async {
    final rows = await txn.rawQuery(
      'SELECT d.name FROM department_phones dp '
      'JOIN departments d ON d.id = dp.department_id '
      'WHERE dp.phone_id = ? AND COALESCE(d.is_deleted, 0) = 0 '
      'ORDER BY d.name',
      [phoneId],
    );
    return [
      for (final r in rows)
        if (((r['name'] as String?)?.trim() ?? '').isNotEmpty)
          'Αποσύνδεση από τμήμα ${(r['name'] as String).trim()}',
    ];
  }

  static String _userEntityLinkDetailLine(
    String entityType,
    String label, {
    required bool linked,
  }) {
    switch (entityType) {
      case AuditEntityTypes.phone:
        return linked
            ? 'Προσθήκη τηλεφώνου $label'
            : 'Αποσύνδεση τηλεφώνου $label';
      case AuditEntityTypes.equipment:
        return linked
            ? 'Προσθήκη εξοπλισμού $label'
            : 'Αποσύνδεση εξοπλισμού $label';
      default:
        return linked
            ? 'Προσθήκη $entityType $label'
            : 'Αποσύνδεση $entityType $label';
    }
  }

  Future<List<String>> auditPhoneUserLinkDeltaInTxn(
    DatabaseExecutor txn,
    String userPerforming,
    int userId,
    Set<int> beforeIds,
    Set<int> afterIds,
  ) => describeUserEntityLinkDeltaInTxn(
    txn,
    userId: userId,
    beforeIds: beforeIds,
    afterIds: afterIds,
    table: 'phones',
    labelColumn: 'number',
    entityType: AuditEntityTypes.phone,
  );

  Future<List<String>> auditEquipmentUserLinkDeltaInTxn(
    DatabaseExecutor txn,
    String userPerforming,
    int userId,
    Set<int> beforeIds,
    Set<int> afterIds,
  ) => describeUserEntityLinkDeltaInTxn(
    txn,
    userId: userId,
    beforeIds: beforeIds,
    afterIds: afterIds,
    table: 'equipment',
    labelColumn: 'code_equipment',
    entityType: AuditEntityTypes.equipment,
  );

  /// Ποιο ενεργό μηχάνημα **έχει** τον κωδικό [code]· `null` όταν κανένα.
  ///
  /// Ίδιο κριτήριο με το `LookupService.findEquipmentByCode`: κεφαλαία και τόνοι
  /// δεν μετρούν, και όταν δύο διαφέρουν μόνο σε αυτά προηγείται ο ίδιος
  /// γραπτός. Η ταύτιση γίνεται εδώ και όχι σε SQL, γιατί το `LOWER`/`NOCASE`
  /// της SQLite καταλαβαίνει μόνο λατινικά.
  ///
  /// Με [departmentId] μόνο ανάμεσα στα μηχανήματα αυτού του τμήματος.
  Future<Map<String, Object?>?> activeEquipmentByCode(
    DatabaseExecutor e,
    String code, {
    int? departmentId,
  }) async {
    final written = code.trim();
    if (written.isEmpty) return null;
    final scope = departmentId == null
        ? notDeletedClause
        : '$notDeletedClause AND department_id = ?';
    final exact = await e.query(
      'equipment',
      where: 'code_equipment = ? AND $scope',
      whereArgs: [written, ?departmentId],
      limit: 1,
    );
    if (exact.isNotEmpty) return exact.first;
    final key = SearchTextNormalizer.normalizeForSearch(written);
    final rows = await e.query(
      'equipment',
      columns: ['id', 'code_equipment'],
      where: scope,
      whereArgs: [?departmentId],
      orderBy: 'id',
    );
    for (final row in rows) {
      final own = row['code_equipment'] as String? ?? '';
      if (SearchTextNormalizer.normalizeForSearch(own) != key) continue;
      final full = await e.query(
        'equipment',
        where: 'id = ?',
        whereArgs: [row['id']],
      );
      return full.first;
    }
    return null;
  }

  /// Το id του τηλεφώνου [number] για **σύνδεση** — σε υπάλληλο ή σε τμήμα·
  /// δημιουργείται αν δεν υπάρχει.
  ///
  /// Αριθμός που είχε διαγραφεί επανέρχεται ενεργός: όποιος τον συνδέει τον
  /// χρησιμοποιεί, και μια σύνδεση με διαγραμμένο τηλέφωνο θα ήταν «ορφανή»
  /// για τον Έλεγχο ακεραιότητας.
  Future<int?> upsertPhoneIdByNumber(
    DatabaseExecutor txn,
    String number,
  ) async {
    final t = number.trim();
    if (t.isEmpty) return null;
    await txn.insert('phones', {
      'number': t,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    final r = await txn.query(
      'phones',
      columns: ['id', 'is_deleted'],
      where: 'number = ?',
      whereArgs: [t],
      limit: 1,
    );
    if (r.isEmpty) return null;
    final id = r.first['id'] as int;
    if ((r.first['is_deleted'] as int? ?? 0) != 0) {
      await txn.update(
        'phones',
        {'is_deleted': 0},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    return id;
  }

  Future<void> replaceUserPhonesInTxn(
    DatabaseExecutor txn,
    int userId,
    List<String> numbers,
  ) async {
    await txn.delete('user_phones', where: 'user_id = ?', whereArgs: [userId]);
    for (final raw in numbers) {
      final pid = await upsertPhoneIdByNumber(txn, raw);
      if (pid == null) continue;
      await txn.insert('user_phones', {
        'user_id': userId,
        'phone_id': pid,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await CallsSearchIndex(db)
        .rebuildSearchIndexForCallsByCallerId(txn, userId);
  }

  /// Λύνει συνδέσεις υπαλλήλου–τηλεφώνου και επιστρέφει πόσες λύθηκαν.
  ///
  /// Με [userId] μόνο του συγκεκριμένου υπαλλήλου, αλλιώς όλων των κατόχων.
  /// Μαζί με την [replaceUserPhonesInTxn] είναι οι ΜΟΝΕΣ πόρτες που αλλάζουν
  /// τα τηλέφωνα ενός υπαλλήλου: το κείμενο αναζήτησης των κλήσεών του τα
  /// περιέχει και ξαναχτίζεται εδώ, ώστε κανένας καλών να μην το ξεχνά.
  Future<int> deleteUserPhoneLinksInTxn(
    DatabaseExecutor txn, {
    required int phoneId,
    int? userId,
  }) async {
    final where = userId == null
        ? 'phone_id = ?'
        : 'phone_id = ? AND user_id = ?';
    final args = [phoneId, ?userId];
    final owners = await txn.query(
      'user_phones',
      columns: ['user_id'],
      distinct: true,
      where: where,
      whereArgs: args,
    );
    final removed = await txn.delete(
      'user_phones',
      where: where,
      whereArgs: args,
    );
    final index = CallsSearchIndex(db);
    for (final owner in owners) {
      if (owner['user_id'] case final int id) {
        await index.rebuildSearchIndexForCallsByCallerId(txn, id);
      }
    }
    return removed;
  }

  Future<void> addDepartmentPhoneInTxn(
    DatabaseExecutor txn,
    int departmentId,
    String phoneNumber,
  ) async {
    final pid = await upsertPhoneIdByNumber(txn, phoneNumber);
    if (pid == null) return;
    await txn.update(
      'phones',
      {'department_id': departmentId, 'is_deleted': 0},
      where: 'id = ?',
      whereArgs: [pid],
    );
    await txn.delete(
      'department_phones',
      where: 'phone_id = ?',
      whereArgs: [pid],
    );
    await txn.insert('department_phones', {
      'department_id': departmentId,
      'phone_id': pid,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> addDepartmentDirectPhoneInTxn(
    DatabaseExecutor txn,
    int departmentId,
    String phoneNumber, {
    String? auditOriginSuffix,
  }) async {
    final t = phoneNumber.trim();
    if (t.isEmpty) return;
    final beforeDp = await txn.rawQuery(
      '''
      SELECT dp.department_id AS d FROM department_phones dp
      JOIN phones p ON p.id = dp.phone_id
      WHERE p.number = ? AND dp.department_id = ?
      LIMIT 1
      ''',
      [t, departmentId],
    );
    if (beforeDp.isNotEmpty) return;
    await addDepartmentPhoneInTxn(txn, departmentId, phoneNumber);
    final pr = await txn.query(
      'phones',
      columns: ['id'],
      where: 'number = ?',
      whereArgs: [t],
      limit: 1,
    );
    if (pr.isEmpty) return;
    final pid = pr.first['id'] as int;
    final ap = auditPerformingUser();
    await AuditService.log(
      txn,
      action: AuditActions.modifyPhone,
      userPerforming: ap,
      details: appendAuditOriginSuffix(
        'phones id=$pid (τμήμα $departmentId)',
        auditOriginSuffix,
      ),
      entityType: AuditEntityTypes.phone,
      entityId: pid,
      entityName: t,
      newValues: {
        ...await departmentAuditSnapshot(txn, departmentId),
        'via': 'department_phones',
      },
    );
  }

  Future<void> removePhoneFromAllUsersInTxn(
    DatabaseExecutor txn,
    String phoneNumber,
  ) async {
    final t = phoneNumber.trim();
    if (t.isEmpty) return;
    final rows = await txn.query(
      'phones',
      columns: ['id'],
      where: 'number = ?',
      whereArgs: [t],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final pid = rows.first['id'] as int?;
    if (pid == null) return;
    final userRows = await txn.rawQuery(
      'SELECT user_id FROM user_phones WHERE phone_id = ?',
      [pid],
    );
    if (userRows.isEmpty) return;
    await deleteUserPhoneLinksInTxn(txn, phoneId: pid);
    final ap = auditPerformingUser();
    for (final ur in userRows) {
      final uid = ur['user_id'] as int?;
      if (uid == null) continue;
      await AuditService.log(
        txn,
        action: AuditActions.modifyPhone,
        userPerforming: ap,
        details: 'phones id=$pid (αφαίρεση από υπάλληλο $uid)',
        entityType: AuditEntityTypes.phone,
        entityId: pid,
        entityName: t,
        oldValues: {'linked_user_id': uid},
        newValues: {'linked_user_id': null},
      );
    }
  }
}

/// Συλλέκτης id audit που γράφτηκαν πριν υπάρξει id κλήσης/εκκρεμότητας.
class PendingAuditOriginRows {
  final Set<int> _ids = {};

  /// Το τελευταίο id του `audit_log` — σημείο εκκίνησης για τον εντοπισμό των
  /// παράγωγων εγγραφών που θα γραφτούν στη συνέχεια.
  ///
  /// Ζει εδώ και όχι στον provider: το SQL ανήκει στο `core/database/`, και
  /// αυτή η κλάση είναι ήδη ο κάτοχος της ανάγνωσης/εγγραφής του `audit_log`
  /// για τη σφράγιση προέλευσης.
  static Future<int> maxAuditLogId(DatabaseExecutor executor) async {
    final rows = await executor.rawQuery('SELECT MAX(id) AS m FROM audit_log');
    return (rows.first['m'] as int?) ?? 0;
  }

  /// Οι εγγραφές audit μετά το [sinceId] — id και action, για το φιλτράρισμα
  /// των παράγωγων από τις κύριες. Ίδιος κάτοχος με το [maxAuditLogId].
  static Future<List<Map<String, dynamic>>> auditRowsSince(
    DatabaseExecutor executor,
    int sinceId,
  ) {
    return executor.query(
      'audit_log',
      columns: ['id', 'action'],
      where: 'id > ?',
      whereArgs: [sinceId],
    );
  }

  void track(int? auditLogId) {
    if (auditLogId != null) _ids.add(auditLogId);
  }

  bool get isEmpty => _ids.isEmpty;

  void clear() => _ids.clear();

  Future<void> applyOriginSuffix(
    DatabaseExecutor txn,
    String originSuffix,
  ) async {
    if (_ids.isEmpty) return;
    for (final auditId in _ids) {
      final rows = await txn.query(
        'audit_log',
        columns: ['details'],
        where: 'id = ?',
        whereArgs: [auditId],
        limit: 1,
      );
      if (rows.isEmpty) continue;
      final updated = DirectorySupport.appendAuditOriginSuffix(
        rows.first['details'] as String?,
        originSuffix,
      );
      await txn.update(
        'audit_log',
        {'details': updated.isEmpty ? null : updated},
        where: 'id = ?',
        whereArgs: [auditId],
      );
      await AuditService.rebuildAndPersistSearchText(txn, auditId);
    }
    _ids.clear();
  }
}
