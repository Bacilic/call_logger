import 'package:intl/intl.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../features/calls/models/call_model.dart';
import '../../features/tasks/services/call_task_solution_bridge.dart';
import '../../features/calls/services/call_save_conflict.dart';
import '../errors/call_save_exception.dart';
import '../models/owner_filter.dart';
import '../services/current_operator.dart';
import 'audit_service.dart';
import 'call_entity_filters.dart';
import 'calls_audit_line.dart';
import 'calls_search_index.dart';
import 'directory_support.dart';
import 'call_department_deleted_flag.dart';
import '../utils/display_text_sort.dart';
import '../utils/search_text_normalizer.dart';

/// Εγγραφές και αναγνώσεις του πίνακα `calls` (δημιουργία, ενημέρωση,
/// κλωνοποίηση, ιστορικό, μετρήσεις).
///
/// Θεματικά αδέλφια με δικές τους κλάσεις: [CallsDeletionRepository] για
/// διαγραφές, [CallsDashboardRepository] για στατιστικά,
/// [CallsLansweeperRepository] για κατάσταση/links Lansweeper και
/// [CallsSearchIndex] για την επαναδόμηση του `search_index`.
class CallsRepository {
  CallsRepository(this.db)
    : _searchIndex = CallsSearchIndex(db),
      _auditLine = CallsAuditLine(db);

  final Database db;
  final CallsSearchIndex _searchIndex;
  final CallsAuditLine _auditLine;

  /// Η ωμή γραμμή της κλήσης [callId], ή `null` αν δεν υπάρχει.
  Future<Map<String, dynamic>?> getCallRowById(int callId) async {
    final rows = await db.query(
      'calls',
      where: 'id = ?',
      whereArgs: [callId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Ενημέρωση ενός FK πεδίου κλήσης (integrity fix — χωρίς audit, το κάνει ο caller).
  Future<Map<String, dynamic>?> integrityUpdateCallFk(
    DatabaseExecutor executor,
    int callId,
    String field,
    int? newValue,
  ) async {
    const allowed = {'caller_id', 'equipment_id', 'category_id'};
    if (!allowed.contains(field)) {
      throw ArgumentError('Άκυρο πεδίο κλήσης: $field');
    }
    final rows = await executor.query(
      'calls',
      where: 'id = ?',
      whereArgs: [callId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final oldRow = Map<String, dynamic>.from(rows.first);
    await executor.update(
      'calls',
      {field: newValue},
      where: 'id = ?',
      whereArgs: [callId],
    );
    return oldRow;
  }

  /// Κοινός χάρτης πεδίων εγγραφής κλήσης με ενιαίες προεπιλογές — insert
  /// και update δεν επιτρέπεται να διαφωνούν (ελλιπές μοντέλο δεν σκάει σε
  /// NOT NULL constraint). Τα date/time/is_deleted τα ορίζει η κάθε ροή.
  Map<String, dynamic> _callWriteMap(CallModel call) {
    return <String, dynamic>{
      'caller_id': call.callerId,
      'equipment_id': call.equipmentId,
      'caller_text': call.callerText,
      'phone_text': call.phoneText,
      'department_text': call.departmentText,
      'equipment_text': call.equipmentText,
      'issue': call.issue,
      'solution': call.solution,
      'title': call.title,
      'refined_source': call.refinedSource,
      'refined_at': call.refinedAt,
      'category_text': call.category,
      'category_id': call.categoryId,
      'status': call.status ?? 'completed',
      'duration': call.duration,
      'is_priority': call.isPriority ?? 0,
      'lansweeper_state': call.lansweeperState ?? 'unsent',
      'lansweeper_main_ticket_id': call.lansweeperMainTicketId,
      'lansweeper_last_sync_at': call.lansweeperLastSyncAt,
    };
  }

  Map<String, dynamic> _callInsertMap(CallModel call) {
    final now = DateTime.now();
    return <String, dynamic>{
      ..._callWriteMap(call),
      'date': call.date ?? DateFormat('yyyy-MM-dd').format(now),
      'time': call.time ?? DateFormat('HH:mm').format(now),
      'is_deleted': 0,
      // Η σφραγίδα «ποιος την κατέγραψε» ζει ΕΞΩ από το _callWriteMap ώστε
      // καμία διαδρομή ενημέρωσης να μην μπορεί να την ξαναγράψει — μια
      // διόρθωση κειμένου δεν αλλάζει ποιος σήκωσε το τηλέφωνο. Χωρίς
      // αναγνωρισμένο χειριστή μένει κενή: το κενό είναι τίμιο, ένα τυχαίο id
      // θα ήταν εφεύρεση.
      'created_by_operator_id':
          call.createdByOperatorId ?? CurrentOperator.active?.id,
    };
  }

  /// Εισαγωγή κλήσης σε υπάρχον [DatabaseExecutor] (π.χ. κοινό transaction με task).
  ///
  /// Αν δοθεί [afterCallInserted], εκτελείται μετά την κύρια εγγραφή ΔΗΜΙΟΥΡΓΙΑ ΚΛΗΣΗΣ
  /// και περνά suffix προέλευσης για παράγωγες εγγραφές καταλόγου (Φάση 3).
  /// Βλ. [DirectorySupport] — χάρτης αλυσίδας audit.
  Future<int> insertCallOnExecutor(
    DatabaseExecutor executor,
    CallModel call, {
    Future<void> Function(DatabaseExecutor txn, String auditOriginSuffix)?
    afterCallInserted,
  }) async {
    final map = _callInsertMap(call);
    map['search_index'] = await _searchIndex.buildCallSearchIndex(
      executor,
      map,
    );
    final id = await executor.insert('calls', map);
    final user = AuditService.performingUser();
    final nv = <String, dynamic>{};
    for (final k in kCallAuditFields) {
      if (map.containsKey(k) && map[k] != null) {
        nv[k] = map[k];
      }
    }
    final entityName = (await _auditLine.buildCallAuditDisplayLine(
      id,
      executor: executor,
    )).trim();
    await AuditService.log(
      executor,
      action: 'ΔΗΜΙΟΥΡΓΙΑ ΚΛΗΣΗΣ',
      userPerforming: user,
      details: 'calls id=$id',
      entityType: AuditEntityTypes.call,
      entityId: id,
      entityName: entityName.isEmpty ? null : entityName,
      newValues: nv.isEmpty ? null : nv,
    );
    if (afterCallInserted != null) {
      await afterCallInserted(
        executor,
        DirectorySupport.auditOriginSuffixFromCall(id),
      );
    }
    return id;
  }

  /// Εισάγει νέα κλήση. date/time τίθενται από τώρα αν δεν δοθούν.
  ///
  /// Κλήση + audit στο ίδιο transaction· σε αποτυχία rollback ([CallSaveException]).
  Future<int> insertCall(CallModel call) async {
    try {
      return await db.transaction((txn) => insertCallOnExecutor(txn, call));
    } catch (e) {
      if (e is CallSaveException) rethrow;
      throw CallSaveException('Η κλήση δεν αποθηκεύτηκε. Δοκιμάστε ξανά.');
    }
  }

  /// Ενημερώνει υπάρχουσα κλήση. Απαιτείται μη-null [CallModel.id].
  ///
  /// Κλήση + audit στο ίδιο transaction· σε αποτυχία rollback ([CallSaveException]).
  /// Το [expected] είναι η κλήση **όπως τη διάβασε η οθόνη**.
  ///
  /// Υποχρεωτικό — και δεκτικό `null` μόνο ρητά — γιατί η ενημέρωση γράφει
  /// ολόκληρη τη γραμμή, **μαζί με τα πεδία Lansweeper**: χωρίς αφετηρία, μια
  /// διόρθωση κειμένου επαναφέρει στην ουρά κλήση που ο συνάδελφος μόλις
  /// καταχώρησε, και το επόμενο πέρασμα ανοίγει δεύτερο αίτημα.
  ///
  /// Με [force] `true` η εγγραφή περνά παρά τη διένεξη: ο χρήστης είδε τι
  /// άλλαξε και επέλεξε να κρατήσει τη δική του εικόνα.
  ///
  /// Πετά [CallStaleException] **πριν** γράψει οτιδήποτε.
  Future<int> updateCall(
    CallModel call, {
    required CallModel? expected,
    bool force = false,
  }) async {
    final id = call.id;
    if (id == null) {
      throw ArgumentError('CallModel.id is required for updateCall');
    }
    if (!force && expected != null) {
      final conflict = await conflictFor(expected: expected, attempted: call);
      if (conflict != null) throw CallStaleException(conflict);
    }
    final map = <String, dynamic>{
      ..._callWriteMap(call),
      'date': call.date,
      'time': call.time,
      'is_deleted': call.isDeleted ? 1 : 0,
    };
    try {
      return await db.transaction((txn) async {
        // Το «πριν» του audit διαβάζεται ΜΕΣΑ στη συναλλαγή, ώστε σε
        // κοινόχρηστη βάση να μην παρεμβληθεί ξένη εγγραφή ανάμεσα.
        final oldRows = await txn.query(
          'calls',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        final oldRow = oldRows.isEmpty
            ? null
            : Map<String, dynamic>.from(oldRows.first);
        map['search_index'] = await _searchIndex.buildCallSearchIndex(txn, map);
        final n = await txn.update(
          'calls',
          map,
          where: 'id = ?',
          whereArgs: [id],
        );
        if (oldRow != null && n > 0) {
          final oldDiff = <String, dynamic>{};
          final newDiff = <String, dynamic>{};
          for (final k in kCallAuditFields) {
            final a = oldRow[k];
            final b = map[k];
            final sa = a?.toString() ?? '';
            final sb = b?.toString() ?? '';
            if (sa != sb) {
              oldDiff[k] = a;
              newDiff[k] = b;
            }
          }
          if (newDiff.isNotEmpty) {
            final user = AuditService.performingUser();
            final entityName = (await _auditLine.buildCallAuditDisplayLine(
              id,
              executor: txn,
            )).trim();
            await AuditService.log(
              txn,
              action: 'ΤΡΟΠΟΠΟΙΗΣΗ ΚΛΗΣΗΣ',
              userPerforming: user,
              details: 'calls id=$id',
              entityType: AuditEntityTypes.call,
              entityId: id,
              entityName: entityName.isEmpty ? null : entityName,
              oldValues: oldDiff,
              newValues: newDiff,
            );
          }
        }
        return n;
      });
    } catch (e) {
      if (e is CallSaveException) rethrow;
      throw CallSaveException('Η κλήση δεν ενημερώθηκε. Δοκιμάστε ξανά.');
    }
  }

  /// Προσθέτει στη λύση της κλήσης τη λύση της εκκρεμότητας που μόλις έκλεισε.
  ///
  /// **Δουλεύει μέσα στη συναλλαγή του καλούντος** ([executor]): το κλείσιμο
  /// της εκκρεμότητας και η ενημέρωση της κλήσης είναι μία πράξη — διακοπή στη
  /// μέση δεν αφήνει την εκκρεμότητα κλειστή με την κλήση να αγνοεί το γιατί.
  ///
  /// **Προσθέτει, δεν αντικαθιστά:** η λύση της κλήσης κρατά συνήθως τα πρώτα
  /// βήματα («Να γίνει αίτημα στην DataMed») και η εκκρεμότητα φέρνει το
  /// φινάλε· η αλυσίδα διαβάζεται ολόκληρη μόνο αν μείνουν και τα δύο.
  ///
  /// Δεν κάνει τίποτα όταν δεν υπάρχει τι να γραφτεί — κενή λύση, ή κείμενο
  /// που βρίσκεται ήδη εκεί από προηγούμενο κλείσιμο της ίδιας εκκρεμότητας.
  Future<void> appendSolutionFromTask(
    DatabaseExecutor executor, {
    required int callId,
    required String taskSolution,
  }) async {
    final rows = await executor.query(
      'calls',
      where: 'id = ?',
      whereArgs: [callId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final oldRow = Map<String, dynamic>.from(rows.first);

    final merged = callSolutionAfterTaskClose(
      existingCallSolution: oldRow['solution'] as String?,
      taskSolution: taskSolution,
    );
    if (merged == null) return;

    // Το ευρετήριο αναζήτησης χτίζεται από ΟΛΟΚΛΗΡΗ τη γραμμή: χωρίς αυτό η
    // νέα λύση θα γραφόταν στη βάση αλλά δεν θα βρισκόταν ποτέ με αναζήτηση.
    final map = Map<String, dynamic>.from(oldRow)..['solution'] = merged;
    map['search_index'] = await _searchIndex.buildCallSearchIndex(
      executor,
      map,
    );

    final n = await executor.update(
      'calls',
      {'solution': merged, 'search_index': map['search_index']},
      where: 'id = ?',
      whereArgs: [callId],
    );
    if (n == 0) return;

    final user = AuditService.performingUser();
    final entityName = (await _auditLine.buildCallAuditDisplayLine(
      callId,
      executor: executor,
    )).trim();
    await AuditService.log(
      executor,
      action: 'ΤΡΟΠΟΠΟΙΗΣΗ ΚΛΗΣΗΣ',
      userPerforming: user,
      details: 'calls id=$callId (κλείσιμο εκκρεμότητας)',
      entityType: AuditEntityTypes.call,
      entityId: callId,
      entityName: entityName.isEmpty ? null : entityName,
      oldValues: {'solution': oldRow['solution']},
      newValues: {'solution': merged},
    );
  }

  /// Άλλαξε η κλήση από τότε που τη διάβασε η οθόνη; `null` = καθαρή.
  ///
  /// Δεν υπάρχει `updated_at` στις κλήσεις, οπότε η διένεξη κρίνεται από τις
  /// **τιμές** — και είναι ακριβέστερο: ό,τι δεν άλλαξε δεν είναι διένεξη.
  ///
  /// Ζει χωριστά από το [updateCall] ώστε ο καλών να μπορεί να ρωτήσει πρώτος,
  /// πριν από τους δικούς του κανόνες.
  Future<CallSaveConflict?> conflictFor({
    required CallModel expected,
    required CallModel attempted,
  }) async {
    final id = attempted.id ?? expected.id;
    if (id == null) return null;
    final current = await getCallById(id);
    if (current == null) return null;
    final conflict = CallSaveConflict(
      expected: expected,
      fresh: current,
      attempted: attempted,
    );
    return conflict.hasChanges ? conflict : null;
  }

  /// Ποιος άγγιξε τελευταίος αυτή την κλήση, και πότε.
  ///
  /// Η γραμμή `calls` δεν κρατά «ποιος με άλλαξε» — το κρατά μόνο το Ιστορικό.
  /// Ζητείται όταν έχει διαπιστωθεί διένεξη, οπότε δεν επιβαρύνει την κανονική
  /// αποθήκευση, και πατά στο υπάρχον ευρετήριο `(entity_type, entity_id)`.
  ///
  /// **Η αποτυχία είναι σιωπή:** η ταυτότητα είναι συμπληρωματική, και μια
  /// διένεξη πρέπει να αναφέρεται ακόμη κι όταν το Ιστορικό δεν απαντά.
  Future<({String? who, DateTime? at})> lastActorFor(int callId) async {
    try {
      final rows = await db.query(
        'audit_log',
        columns: ['user_performing', 'timestamp'],
        where: 'entity_type = ? AND entity_id = ?',
        whereArgs: [AuditEntityTypes.call, callId],
        orderBy: 'id DESC',
        limit: 1,
      );
      if (rows.isEmpty) return (who: null, at: null);
      final who = (rows.first['user_performing'] as String?)?.trim();
      final at = DateTime.tryParse((rows.first['timestamp'] as String?) ?? '');
      return (who: (who == null || who.isEmpty) ? null : who, at: at);
    } catch (_) {
      return (who: null, at: null);
    }
  }

  Future<int> cloneCall(int sourceCallId) async {
    final source = await getCallById(sourceCallId);
    if (source == null) {
      throw StateError('Call not found: id=$sourceCallId');
    }
    final now = DateTime.now();
    final user = AuditService.performingUser();
    final map = <String, dynamic>{
      'date': DateFormat('yyyy-MM-dd').format(now),
      'time': DateFormat('HH:mm').format(now),
      'caller_id': source.callerId,
      'equipment_id': source.equipmentId,
      'caller_text': source.callerText,
      'phone_text': source.phoneText,
      'department_text': source.departmentText,
      'equipment_text': source.equipmentText,
      'issue': source.issue,
      'category_text': source.category,
      'category_id': source.categoryId,
      'status': source.status ?? 'completed',
      'duration': source.duration,
      'is_priority': source.isPriority ?? 0,
      'lansweeper_state': 'unsent',
      'lansweeper_main_ticket_id': null,
      'lansweeper_last_sync_at': null,
      // Ο κλώνος κρατά την Περιγραφή ως αφετηρία, αλλά ξεκινά χωρίς λύση,
      // χωρίς τίτλο και χωρίς ίχνη εξευγενισμού: εκείνα περιγράφουν το ticket
      // της αρχικής κλήσης, όχι το νέο περιστατικό που πάει να δουλευτεί εδώ.
      'solution': null,
      'title': null,
      'refined_source': null,
      'refined_at': null,
      'is_deleted': 0,
      // Ο κλώνος είναι νέο περιστατικό: τον χρεώνεται όποιος τον ανοίγει
      // τώρα, όχι όποιος κατέγραψε την αρχική κλήση.
      'created_by_operator_id': CurrentOperator.active?.id,
    };

    try {
      return await db.transaction((txn) async {
        map['search_index'] = await _searchIndex.buildCallSearchIndex(txn, map);
        final id = await txn.insert('calls', map);
        final nv = <String, dynamic>{};
        for (final k in kCallAuditFields) {
          if (map.containsKey(k) && map[k] != null) {
            nv[k] = map[k];
          }
        }
        final entityName = (await _auditLine.buildCallAuditDisplayLine(
          id,
          executor: txn,
        )).trim();
        await AuditService.log(
          txn,
          action: 'ΔΗΜΙΟΥΡΓΙΑ ΚΛΗΣΗΣ',
          userPerforming: user,
          details: 'calls id=$id',
          entityType: AuditEntityTypes.call,
          entityId: id,
          entityName: entityName.isEmpty ? null : entityName,
          newValues: nv.isEmpty ? null : nv,
        );
        return id;
      });
    } catch (e) {
      if (e is CallSaveException) rethrow;
      throw CallSaveException('Η κλήση δεν κλωνοποιήθηκε. Δοκιμάστε ξανά.');
    }
  }

  /// Επιστρέφει τις τελευταίες κλήσεις για καλούντα (calls.caller_id, κατά id DESC).
  Future<List<Map<String, dynamic>>> getRecentCallsByCallerId(
    int callerId, {
    int limit = 3,
  }) async {
    return db.rawQuery(
      '''
      SELECT calls.*,
        COALESCE(users.is_deleted, 0) AS caller_is_deleted,
        COALESCE(equipment.is_deleted, 0) AS equipment_is_deleted
      FROM calls
      LEFT JOIN users ON users.id = calls.caller_id
      LEFT JOIN equipment ON equipment.id = calls.equipment_id
      WHERE calls.caller_id = ? AND COALESCE(calls.is_deleted, 0) = 0
      ORDER BY calls.id DESC
      LIMIT ?
      ''',
      [callerId, limit],
    );
  }

  /// Επιστρέφει τις τελευταίες κλήσεις συνολικά (κατά id DESC).
  Future<List<Map<String, dynamic>>> getRecentCalls({int limit = 7}) async {
    return db.rawQuery(
      '''
      SELECT
        calls.*,
        CASE
          WHEN TRIM(COALESCE(calls.caller_text, '')) <> '' THEN calls.caller_text
          WHEN users.id IS NOT NULL THEN TRIM(
            COALESCE(users.first_name, '') || ' ' || COALESCE(users.last_name, '')
          )
          ELSE ''
        END AS caller_text,
        COALESCE(NULLIF(TRIM(calls.department_text), ''), departments.name, '') AS department_text,
        COALESCE(users.is_deleted, 0) AS caller_is_deleted,
        COALESCE(equipment.is_deleted, 0) AS equipment_is_deleted,
        $kCallDepartmentIsDeletedSql
      FROM calls
      LEFT JOIN users ON users.id = calls.caller_id
      LEFT JOIN departments ON departments.id = users.department_id
      LEFT JOIN equipment ON equipment.id = calls.equipment_id
      WHERE COALESCE(calls.is_deleted, 0) = 0
      ORDER BY calls.id DESC
      LIMIT ?
      ''',
      [limit],
    );
  }

  /// Επιστρέφει τις τελευταίες κλήσεις για συγκεκριμένο equipment code.
  ///
  /// Γίνεται ταύτιση τόσο με `equipment.code_equipment` (μέσω FK),
  /// όσο και με το snapshot κειμένου `calls.equipment_text` — κεφαλαία και
  /// τόνοι δεν μετρούν.
  ///
  /// Η ταύτιση γίνεται εδώ και όχι σε SQL, γιατί το `LOWER` της SQLite δεν
  /// καταλαβαίνει ελληνικά. Διαβάζεται σε μερίδες από τη νεότερη και σταματά
  /// μόλις συμπληρωθεί το [limit]: σε βάση δικτύου δεν διασχίζεται όλο το
  /// Ιστορικό για τρεις γραμμές.
  Future<List<Map<String, dynamic>>> getRecentCallsByEquipmentCode(
    String equipmentCode, {
    int limit = 3,
  }) async {
    final key = SearchTextNormalizer.normalizeForSearch(equipmentCode);
    if (key.isEmpty) return const <Map<String, dynamic>>[];
    const batch = 200;
    final verdicts = <String, bool>{};
    bool matches(Object? text) =>
        text is String &&
        verdicts.putIfAbsent(
          text,
          () => SearchTextNormalizer.normalizeForSearch(text) == key,
        );

    final found = <Map<String, dynamic>>[];
    int? before;
    while (true) {
      final rows = await db.rawQuery(
        '''
        SELECT calls.*,
          equipment.code_equipment AS code_equipment,
          COALESCE(users.is_deleted, 0) AS caller_is_deleted,
          COALESCE(equipment.is_deleted, 0) AS equipment_is_deleted,
          COALESCE(cat.is_deleted, 0) AS category_is_deleted
        FROM calls
        LEFT JOIN users ON users.id = calls.caller_id
        LEFT JOIN equipment ON equipment.id = calls.equipment_id
        LEFT JOIN categories cat ON cat.id = calls.category_id
        WHERE COALESCE(calls.is_deleted, 0) = 0
          AND (? IS NULL OR calls.id < ?)
        ORDER BY calls.id DESC
        LIMIT $batch
        ''',
        [before, before],
      );
      for (final row in rows) {
        if (!matches(row['code_equipment']) &&
            !matches(row['equipment_text'])) {
          continue;
        }
        found.add(row);
        if (found.length == limit) return found;
      }
      if (rows.length < batch) return found;
      before = rows.last['id'] as int;
    }
  }

  /// Ιστορικό κλήσεων με προαιρετικά φίλτρα. LEFT JOIN users και equipment.
  /// «Η κλήση έχει ζωντανή εκκρεμότητα» — ίδια έκφραση στο SELECT και στο
  /// WHERE, ώστε η ένδειξη της γραμμής και το φίλτρο να μη μπορούν να
  /// αποκλίνουν.
  static const String _openTaskExistsSql = '''
      (CASE WHEN EXISTS (
         SELECT 1 FROM tasks t
         WHERE t.call_id = calls.id AND COALESCE(t.is_deleted, 0) = 0
       ) THEN 1 ELSE 0 END)''';

  /// Η κατάσταση Lansweeper της κλήσης, κανονικοποιημένη.
  ///
  /// Ίδιος κανόνας με το `LansweeperSyncState.normalize`: κενό, `NULL` ή
  /// άγνωστη τιμή σημαίνει «ακαταχώρητη». Οι δύο διατυπώσεις — Dart και SQL —
  /// φυλάγονται μαζί από τεστ· αν αποκλίνουν, η ίδια κλήση εμφανίζεται σε άλλη
  /// κατηγορία στο Ιστορικό απ' ό,τι στην αναφορά.
  static const String _lansweeperStateSql = '''
      (CASE WHEN TRIM(COALESCE(calls.lansweeper_state, ''))
                 IN ('sent', 'excluded', 'failed')
            THEN TRIM(calls.lansweeper_state)
            ELSE 'unsent' END)''';

  /// Τα ids των χρηστών που έχουν καταγράψει έστω μία κλήση.
  ///
  /// Τροφοδοτεί τις επιλογές του φίλτρου «χρήστης» — μόνο ονόματα που όντως
  /// επιστρέφουν κάτι· τον τρέχοντα χρήστη τον προσθέτει ο καλών.
  Future<List<int>> getDistinctCallOwnerIds() async {
    final rows = await db.rawQuery(
      'SELECT DISTINCT created_by_operator_id FROM calls '
      'WHERE created_by_operator_id IS NOT NULL '
      'AND COALESCE(is_deleted, 0) = 0',
    );
    return rows
        .map((row) => row['created_by_operator_id'])
        .whereType<num>()
        .map((id) => id.toInt())
        .toList();
  }

  /// Οι καλούντες που εμφανίζονται στις κλήσεις, με τα τηλέφωνά τους.
  ///
  /// Τροφοδοτεί την αυτόματη συμπλήρωση του φίλτρου «υπάλληλος». Επιστρέφονται
  /// μόνο όσοι έχουν όντως κλήση: μια λίστα με ολόκληρο τον κατάλογο θα πρότεινε
  /// ονόματα που δίνουν άδεια οθόνη.
  ///
  /// Το τηλέφωνο ταξιδεύει μαζί με το όνομα επειδή ο χρήστης συχνά θυμάται τον
  /// αριθμό αντί για το επώνυμο — έτσι η αναζήτηση «2534» βρίσκει τον άνθρωπο,
  /// και το φίλτρο εφαρμόζεται με το όνομά του.
  Future<List<({String name, String phones})>> getCallerFilterOptions() async {
    final rows = await db.rawQuery('''
      SELECT DISTINCT $kCallCallerLabelExpr AS caller_name,
             COALESCE($kCallUserPhoneExpr, '') AS caller_phones
      FROM calls
      $kCallEntityFilterJoins
      WHERE COALESCE(calls.is_deleted, 0) = 0
      ORDER BY caller_name COLLATE NOCASE
      ''');
    return rows
        .map(
          (row) => (
            name: (row['caller_name'] as String?)?.trim() ?? '',
            phones: (row['caller_phones'] as String?)?.trim() ?? '',
          ),
        )
        .where((option) => option.name.isNotEmpty && option.name != '-')
        .toList();
  }

  /// Οι κωδικοί εξοπλισμού που εμφανίζονται στις κλήσεις.
  ///
  /// Ίδιος λόγος με τους καλούντες: προτείνονται μόνο κωδικοί που επιστρέφουν
  /// αποτέλεσμα.
  Future<List<String>> getEquipmentFilterOptions() async {
    final rows = await db.rawQuery('''
      SELECT DISTINCT $kCallEquipmentExpr AS equipment_code
      FROM calls
      $kCallEntityFilterJoins
      WHERE COALESCE(calls.is_deleted, 0) = 0
      ORDER BY equipment_code COLLATE NOCASE
      ''');
    return sortedForDisplay(
      rows
          .map((row) => (row['equipment_code'] as String?)?.trim() ?? '')
          .where((code) => code.isNotEmpty && code != '-'),
      (code) => [code],
    );
  }

  /// True όταν υπάρχει έστω μία κλήση χωρίς καταγεγραμμένο χρήστη.
  Future<bool> hasUnassignedCalls() async {
    final rows = await db.rawQuery(
      'SELECT 1 FROM calls WHERE created_by_operator_id IS NULL '
      'AND COALESCE(is_deleted, 0) = 0 LIMIT 1',
    );
    return rows.isNotEmpty;
  }

  /// Γραμμές ιστορικού με τα φίλτρα της οθόνης.
  ///
  /// Επιστρέφει και δύο ενδείξεις «ουράς» ανά κλήση — `has_open_task` και
  /// `lansweeper_state` — ώστε η λίστα να δείχνει ποιες κλήσεις άφησαν
  /// συνέχεια. Τα [onlyWithTask] / [lansweeperState] περιορίζουν σε αυτές·
  /// όταν ζητηθούν και τα δύο, ισχύουν αθροιστικά (ΚΑΙ, όχι Ή).
  ///
  /// Το [lansweeperState] δέχεται μία από τις τιμές του `LansweeperSyncState`·
  /// `null` σημαίνει «όλες οι καταστάσεις».
  ///
  /// Το [callIds] περιορίζει σε συγκεκριμένα αναγνωριστικά κλήσης (όροι «#N»
  /// της αναζήτησης). Ισχύει αθροιστικά με το [keyword], όπως στον Κατάλογο:
  /// «#276 εκτυπωτής» σημαίνει «η κλήση 276, ΑΝ περιέχει και το κείμενο».
  Future<List<Map<String, dynamic>>> getHistoryCalls({
    String? dateFrom,
    String? dateTo,
    String? category,
    String? keyword,
    String? department,
    String? userName,
    String? equipmentCode,
    bool onlyWithTask = false,
    String? lansweeperState,
    Iterable<int>? callIds,
    OwnerFilter owner = OwnerFilter.everyone,
  }) async {
    const userPhoneExpr = kCallUserPhoneExpr;
    final whereClauses = <String>[];
    final args = <dynamic>[];

    appendCallEntityFilters(
      whereClauses,
      args,
      department: department,
      userName: userName,
      equipmentCode: equipmentCode,
    );

    if (dateFrom != null && dateFrom.isNotEmpty) {
      whereClauses.add('calls.date >= ?');
      args.add(dateFrom);
    }
    if (dateTo != null && dateTo.isNotEmpty) {
      whereClauses.add('calls.date <= ?');
      args.add(dateTo);
    }
    appendCallCategoryFilter(whereClauses, args, category: category);
    appendCallSearchFilter(whereClauses, args, keyword: keyword);
    // Δύο διαφορετικά «#id» δεν μπορούν να δείχνουν την ίδια γραμμή: το ΚΑΙ
    // αδειάζει το αποτέλεσμα, ακριβώς όπως στον Κατάλογο.
    for (final id in callIds ?? const <int>[]) {
      whereClauses.add('calls.id = ?');
      args.add(id);
    }
    if (onlyWithTask) {
      whereClauses.add('$_openTaskExistsSql = 1');
    }
    final requestedState = (lansweeperState ?? '').trim();
    if (requestedState.isNotEmpty) {
      whereClauses.add('$_lansweeperStateSql = ?');
      args.add(requestedState);
    }
    if (owner.unassignedOnly) {
      whereClauses.add('calls.created_by_operator_id IS NULL');
    } else if (owner.operatorId != null) {
      whereClauses.add('calls.created_by_operator_id = ?');
      args.add(owner.operatorId);
    }

    whereClauses.insert(0, 'COALESCE(calls.is_deleted, 0) = 0');

    final whereSql = whereClauses.isEmpty
        ? ''
        : 'WHERE ${whereClauses.join(' AND ')}';
    final sql =
        '''
      SELECT calls.id, calls.date, calls.time, calls.caller_id, calls.equipment_id,
             calls.issue, calls.solution, calls.refined_source, calls.refined_at,
             calls.caller_text, calls.phone_text, calls.department_text, calls.equipment_text,
             COALESCE(cat.name, calls.category_text, '') AS category, calls.status, calls.duration, calls.is_priority,
             COALESCE(users.first_name, calls.caller_text, '') AS user_first_name,
             COALESCE(users.last_name, '') AS user_last_name,
             COALESCE(users.is_deleted, 0) AS caller_is_deleted,
             COALESCE(cat.is_deleted, 0) AS category_is_deleted,
             COALESCE(equipment.is_deleted, 0) AS equipment_is_deleted,
             $userPhoneExpr AS user_phone,
             $kCallDepartmentExpr AS user_department,
             $kCallDisplayedDepartmentIsDeletedSql,
             COALESCE(equipment.code_equipment, calls.equipment_text, '-') AS equipment_code,
             calls.created_by_operator_id,
             $_openTaskExistsSql AS has_open_task,
             $_lansweeperStateSql AS lansweeper_state,
             TRIM(COALESCE(calls.lansweeper_main_ticket_id, '')) AS lansweeper_ticket_id
      FROM calls
      LEFT JOIN categories cat ON cat.id = calls.category_id
$kCallEntityFilterJoins
      $whereSql
      ORDER BY calls.date DESC, calls.time DESC
    ''';

    return db.rawQuery(sql, args);
  }

  /// Συνολικό πλήθος μη διαγραμμένων εγγραφών στον πίνακα `calls`.
  Future<int> getTotalCallCount() async {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM calls WHERE COALESCE(is_deleted, 0) = 0',
    );
    return (rows.first['c'] as int?) ?? 0;
  }

  /// Πλήθος μη διαγραμμένων κλήσεων που αναφέρονται σε συγκεκριμένο εξοπλισμό.
  Future<int> countCallsForEquipment(int equipmentId) async {
    final rows = await db.rawQuery(
      '''
      SELECT COUNT(*) AS c FROM calls
      WHERE equipment_id = ? AND COALESCE(is_deleted, 0) = 0
      ''',
      [equipmentId],
    );
    return (rows.first['c'] as int?) ?? 0;
  }

  /// Πλήθος κλήσεων ιστορικού με φίλτρα ημερομηνίας και κατηγορίας (χωρίς keyword).
  Future<int> getHistoryCallCount({
    String? dateFrom,
    String? dateTo,
    String? category,
    String? department,
    String? userName,
    String? equipmentCode,
  }) async {
    final whereClauses = <String>[];
    final args = <dynamic>[];

    appendCallEntityFilters(
      whereClauses,
      args,
      department: department,
      userName: userName,
      equipmentCode: equipmentCode,
    );

    if (dateFrom != null && dateFrom.isNotEmpty) {
      whereClauses.add('calls.date >= ?');
      args.add(dateFrom);
    }
    if (dateTo != null && dateTo.isNotEmpty) {
      whereClauses.add('calls.date <= ?');
      args.add(dateTo);
    }
    appendCallCategoryFilter(whereClauses, args, category: category);

    whereClauses.insert(0, 'COALESCE(calls.is_deleted, 0) = 0');

    final whereSql = 'WHERE ${whereClauses.join(' AND ')}';
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM calls\n$kCallEntityFilterJoins\n$whereSql',
      args,
    );
    return (rows.first['c'] as int?) ?? 0;
  }

  /// Μία κλήση, **μαζί** με το αν ο καλών, ο εξοπλισμός, το τμήμα και η
  /// κατηγορία της έχουν διαγραφεί από τον Κατάλογο — όπως τη δείχνουν το
  /// Ιστορικό και οι Πρόσφατες κλήσεις.
  ///
  /// Κλήση χωρίς αποθηκευμένο όνομα καλούντα παίρνει το όνομα του
  /// συνδεδεμένου υπαλλήλου, ακόμη κι αν έχει διαγραφεί (ίδιος κανόνας με τις
  /// Πρόσφατες κλήσεις)· αλλιώς η Επεξεργασία κλήσης έδειχνε κενό πεδίο, αφού
  /// ψάχνει τον καλούντα μόνο στους ενεργούς υπαλλήλους.
  Future<CallModel?> getCallById(int callId) async {
    final rows = await db.rawQuery(
      '''
      SELECT
        calls.*,
        CASE
          WHEN TRIM(COALESCE(calls.caller_text, '')) <> '' THEN calls.caller_text
          WHEN users.id IS NOT NULL THEN TRIM(
            COALESCE(users.first_name, '') || ' ' || COALESCE(users.last_name, '')
          )
          ELSE calls.caller_text
        END AS caller_text,
        COALESCE(users.is_deleted, 0) AS caller_is_deleted,
        COALESCE(equipment.is_deleted, 0) AS equipment_is_deleted,
        COALESCE(cat.is_deleted, 0) AS category_is_deleted,
        $kCallDepartmentIsDeletedSql
      FROM calls
      LEFT JOIN users ON users.id = calls.caller_id
      LEFT JOIN equipment ON equipment.id = calls.equipment_id
      LEFT JOIN categories cat ON cat.id = calls.category_id
      WHERE calls.id = ?
      LIMIT 1
      ''',
      [callId],
    );
    if (rows.isEmpty) return null;
    return CallModel.fromMap(rows.first);
  }

  /// Γραμμή «τηλέφωνο - καλούντας - τμήμα - εξοπλισμός» όπως στο ιστορικό κλήσεων
  /// ([getHistoryCalls]): κενά παραλείπονται, χωρίς placeholder `-`.
  static String formatCallAuditLineFromHistoryQueryRow(
    Map<String, Object?> r,
  ) => CallsAuditLine.formatCallAuditLineFromHistoryQueryRow(r);

  /// Ίδια JOIN/COALESCE με [getHistoryCalls], για μία εγγραφή (π.χ. audit `entity_name`).
  Future<String> buildCallAuditDisplayLine(
    int callId, {
    DatabaseExecutor? executor,
  }) => _auditLine.buildCallAuditDisplayLine(callId, executor: executor);
}
