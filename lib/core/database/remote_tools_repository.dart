import 'package:sqflite_common/sqlite_api.dart';

import '../../features/directory/services/directory_save_conflict.dart';
import '../models/remote_tool.dart';
import '../models/remote_tool_role.dart';
import 'audit_service.dart';
import 'database_helper.dart';

/// Ονόματα όλων των εργαλείων ανά id — και των διαγραμμένων: οι εγγραφές audit
/// αναφέρουν εργαλεία που μπορεί να μην υπάρχουν πια.
///
/// Δέχεται executor ώστε να δουλεύει και με ήδη ανοιχτή σύνδεση (οθόνη audit).
Future<Map<int, String>> loadRemoteToolNamesById(DatabaseExecutor db) async {
  final rows = await db.query('remote_tools', columns: ['id', 'name']);
  final out = <int, String>{};
  for (final row in rows) {
    final idRaw = row['id'];
    final id = idRaw is int ? idRaw : int.tryParse('$idRaw');
    if (id == null) continue;
    final name = (row['name'] as String?)?.trim() ?? '';
    if (name.isNotEmpty) out[id] = name;
  }
  return out;
}

/// Ανάγνωση/ενημέρωση `remote_tools` + επίλυση τιμών από `remote_params` εξοπλισμού.
class RemoteToolsRepository {
  RemoteToolsRepository(this._db);

  final DatabaseHelper _db;

  Future<Database> get _database => _db.database;

  /// `equipment.default_remote_tool` αποθηκεύεται ως TEXT· επιστρέφει null αν δεν είναι έγκυρο ακέραιο id.
  static int? parseDefaultRemoteToolId(String? stored) {
    final t = stored?.trim() ?? '';
    if (t.isEmpty) return null;
    return int.tryParse(t);
  }

  static String? defaultRemoteToolIdToDbString(int? id) =>
      id == null ? null : '$id';

  /// Πρώτο ενεργό εργαλείο με τον ρόλο (ταξινόμηση `sort_order`, `name`) — **fallback** όταν δεν υπάρχει συγκεκριμένο id.
  Future<RemoteTool?> getFirstActiveByRole(ToolRole role) async {
    final rows = await (await _database).query(
      'remote_tools',
      where: 'is_active = ? AND deleted_at IS NULL AND role = ?',
      whereArgs: [1, role.dbValue],
      orderBy: 'sort_order ASC, name ASC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return RemoteTool.fromMap(rows.first);
  }

  Future<List<RemoteTool>> getActiveByRole(ToolRole role) async {
    final rows = await (await _database).query(
      'remote_tools',
      where: 'is_active = ? AND deleted_at IS NULL AND role = ?',
      whereArgs: [1, role.dbValue],
      orderBy: 'sort_order ASC, name ASC',
    );
    return rows.map(RemoteTool.fromMap).toList();
  }

  Future<RemoteTool?> getById(int id) async {
    final rows = await (await _database).query(
      'remote_tools',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return RemoteTool.fromMap(rows.first);
  }

  /// Ενεργά εργαλεία (χωρίς soft delete), ταξινόμηση `sort_order`, μετά `name`.
  Future<List<RemoteTool>> getActiveTools() async {
    final rows = await (await _database).query(
      'remote_tools',
      where: 'is_active = ? AND deleted_at IS NULL',
      whereArgs: [1],
      orderBy: 'sort_order ASC, name ASC',
    );
    return rows.map(RemoteTool.fromMap).toList();
  }

  /// Όλα τα εργαλεία συμπεριλαμβανομένων soft-deleted (επίλυση id, διαχείριση).
  Future<List<RemoteTool>> getAllTools() async {
    final rows = await (await _database).query(
      'remote_tools',
      orderBy: 'sort_order ASC, name ASC',
    );
    return rows.map(RemoteTool.fromMap).toList();
  }

  /// Μόνο μη διαγραμμένα (για λίστα ρυθμίσεων όπου τα soft-deleted κρύβονται).
  Future<List<RemoteTool>> getAllNonDeletedTools() async {
    final rows = await (await _database).query(
      'remote_tools',
      where: 'deleted_at IS NULL',
      orderBy: 'sort_order ASC, name ASC',
    );
    return rows.map(RemoteTool.fromMap).toList();
  }

  /// Πρώτο ενεργό εργαλείο (default primary όταν `calls_primary_tool_id` είναι null).
  Future<RemoteTool?> getFirstActiveTool() async {
    final list = await getActiveTools();
    return list.isEmpty ? null : list.first;
  }

  /// Τιμή στόχου από `remote_params` — μόνο κλειδί `remote_tools.id` ως string.
  String? resolveParamValue({
    required Map<String, String> remoteParams,
    required RemoteTool tool,
  }) {
    final v = remoteParams[tool.id.toString()]?.trim();
    if (v != null && v.isNotEmpty) return v;
    return null;
  }

  /// Προαιρετικό username: μόνο `remote_params['<id>_user']` (plaintext credentials live in arguments).
  String? resolveUsername({
    required Map<String, String> remoteParams,
    required RemoteTool tool,
  }) {
    final u = remoteParams['${tool.id}_user']?.trim();
    if (u != null && u.isNotEmpty) return u;
    return null;
  }

  /// Αντιστοίχιση εμφανιζόμενου ονόματος (π.χ. από `default_remote_tool`) → εργαλείο.
  Future<RemoteTool?> findByNameLoose(String? name) async {
    if (name == null) return null;
    final t = name.trim();
    if (t.isEmpty) return null;
    final lower = t.toLowerCase();
    final all = await getAllTools();
    for (final tool in all) {
      if (tool.name.trim().toLowerCase() == lower) return tool;
    }
    for (final tool in all) {
      if (tool.role.dbValue == lower) return tool;
    }
    if (lower.contains('anydesk')) {
      return getFirstActiveByRole(ToolRole.anydesk);
    }
    if (lower.contains('vnc')) {
      return getFirstActiveByRole(ToolRole.vnc);
    }
    if (lower.contains('rdp') || lower.contains('remote desktop')) {
      return getFirstActiveByRole(ToolRole.rdp);
    }
    return null;
  }

  Future<int> insertTool(RemoteTool tool) async {
    return (await _database).transaction((txn) async {
      final id = await txn.insert('remote_tools', tool.toInsertMap());
      await _log(txn, AuditActions.createRemoteTool, id, tool.name);
      return id;
    });
  }

  /// Μία γραμμή Ιστορικού: όνομα, ποιος και πότε — καμία τιμή.
  static Future<void> _log(
    DatabaseExecutor executor,
    String action,
    int id,
    String? name,
  ) => AuditService.log(
    executor,
    action: action,
    userPerforming: AuditService.performingUser(),
    entityType: AuditEntityTypes.remoteTool,
    entityId: id,
    entityName: name,
  );

  static Future<String?> _nameOf(DatabaseExecutor executor, int id) async {
    final rows = await executor.query(
      'remote_tools',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['name'] as String?;
  }

  /// Γράφει ολόκληρο το εργαλείο. Με [expected] (η εικόνα που άνοιξε η
  /// φόρμα) σταματά με [DirectoryStaleException] **πριν γράψει**, αν κάποιος
  /// άλλος άλλαξε στο μεταξύ πεδίο που θα ξαναγραφτεί — και το «διαγραμμένο
  /// στις», ώστε ένα εργαλείο που αφαιρέθηκε να μην επανέρχεται σιωπηλά.
  /// Το [force] γράφει από πάνω, όταν ο χρήστης επιμείνει.
  Future<void> updateTool(
    RemoteTool tool, {
    RemoteTool? expected,
    bool force = false,
  }) async {
    final attempted = tool.toInsertMap();
    await (await _database).transaction((txn) async {
      if (!force && expected != null) {
        final rows = await txn.query(
          'remote_tools',
          where: 'id = ?',
          whereArgs: [tool.id],
          limit: 1,
        );
        final conflict = DirectorySaveConflict.between(
          entityType: AuditEntityTypes.remoteTool,
          expected: expected.toInsertMap(),
          fresh: rows.isEmpty ? null : rows.first,
          attempted: attempted,
        );
        if (conflict != null) throw DirectoryStaleException(conflict);
      }
      await txn.update(
        'remote_tools',
        attempted,
        where: 'id = ?',
        whereArgs: [tool.id],
      );
      await _log(txn, AuditActions.modifyRemoteTool, tool.id, tool.name);
    });
  }

  /// Soft delete: το εξάρτημα παραμένει στη βάση για επιλύσεις id σε εξοπλισμό/κλήσεις.
  /// Μετά την απομάκρυνση, αναριθμεί τα υπόλοιπα μη διαγραμμένα ώστε `sort_order`
  /// να είναι 1..n χωρίς κενά (όσα ήταν στη θέση > διαγραμμένη μετακινούνται κατά -1).
  Future<void> deleteTool(int id) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.update(
        'remote_tools',
        {'deleted_at': DateTime.now().toUtc().toIso8601String()},
        where: 'id = ?',
        whereArgs: [id],
      );
      await _log(
        txn,
        AuditActions.deleteRemoteTool,
        id,
        await _nameOf(txn, id),
      );
      await _compactSortOrderNonDeletedInTransaction(txn);
    });
  }

  static int _compareSortOrder(RemoteTool a, RemoteTool b) {
    final c = a.sortOrder.compareTo(b.sortOrder);
    if (c != 0) return c;
    final n = a.name.compareTo(b.name);
    if (n != 0) return n;
    return a.id.compareTo(b.id);
  }

  Future<void> _compactSortOrderNonDeletedInTransaction(Transaction txn) async {
    final rows = await txn.query('remote_tools', where: 'deleted_at IS NULL');
    if (rows.isEmpty) return;
    final tools = rows.map(RemoteTool.fromMap).toList()
      ..sort(_compareSortOrder);
    for (var i = 0; i < tools.length; i++) {
      await txn.update(
        'remote_tools',
        {'sort_order': i + 1},
        where: 'id = ?',
        whereArgs: [tools[i].id],
      );
    }
  }

  /// Ενημέρωση διαδρομής εκτελέσιμου για όλα τα ενεργά εργαλεία με τον ρόλο (π.χ. μαζική ενημέρωση από ρυθμίσεις).
  Future<void> updateExecutablePathByRole(ToolRole role, String path) async {
    const where = 'LOWER(role) = ? AND is_active = ? AND deleted_at IS NULL';
    final whereArgs = [role.dbValue, 1];
    final next = path.trim();
    await (await _database).transaction((txn) async {
      final touched = await txn.query(
        'remote_tools',
        columns: ['id', 'name', 'executable_path'],
        where: where,
        whereArgs: whereArgs,
      );
      await txn.update(
        'remote_tools',
        {'executable_path': next},
        where: where,
        whereArgs: whereArgs,
      );
      for (final row in touched) {
        if (row['executable_path'] == next) continue;
        await _log(
          txn,
          AuditActions.modifyRemoteTool,
          row['id'] as int,
          row['name'] as String?,
        );
      }
    });
  }

  /// Τοποθετεί το εργαλείο στη θέση `positionOneBased` (1..n) και αναριθμεί όλα τα
  /// μη διαγραμμένα ώστε `sort_order` να είναι 1..n χωρίς κενά ή διπλότυπα.
  Future<void> reorderToolToPosition({
    required int toolId,
    required int positionOneBased,
  }) async {
    final all = await getAllNonDeletedTools();
    if (all.isEmpty) return;
    final sorted = [...all]..sort(_compareSortOrder);
    final ids = sorted.map((t) => t.id).toList();
    if (!ids.contains(toolId)) return;
    ids.remove(toolId);
    final maxPos = ids.length + 1;
    final pos = (positionOneBased.clamp(1, maxPos)) - 1;
    ids.insert(pos, toolId);
    final db = await _database;
    await db.transaction((txn) async {
      for (var i = 0; i < ids.length; i++) {
        await txn.update(
          'remote_tools',
          {'sort_order': i + 1},
          where: 'id = ?',
          whereArgs: [ids[i]],
        );
      }
    });
  }

  /// Ανταλλάσσει τις θέσεις ταξινόμησης δύο μη διαγραμμένων εργαλείων και
  /// αναριθμεί όλα ώστε `sort_order` να είναι 1..n χωρίς κενά ή διπλότυπα.
  /// Πρώτο εργαλείο με `deleted_at` set και ίδιο όνομα (trim, case-insensitive).
  /// [excludeToolId]: αγνόηση (π.χ. τρέχουσα επεξεργασία).
  Future<RemoteTool?> findFirstSoftDeletedByNameInsensitive(
    String name, {
    int? excludeToolId,
  }) async {
    final n = RemoteTool.nameKey(name);
    if (n.isEmpty) return null;
    final rows = await (await _database).query(
      'remote_tools',
      where: 'deleted_at IS NOT NULL',
    );
    for (final row in rows) {
      final t = RemoteTool.fromMap(row);
      if (excludeToolId != null && t.id == excludeToolId) continue;
      if (RemoteTool.nameKey(t.name) == n) return t;
    }
    return null;
  }

  /// Μετονομασία soft-deleted γραμμής ώστε να ελευθερωθεί το εμφανιζόμενο όνομα για νέο/ενημέρωση.
  Future<void> disambiguateSoftDeletedToolName(int id) async {
    final rows = await (await _database).query(
      'remote_tools',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final t = RemoteTool.fromMap(rows.first);
    var newName = '${t.name.trim()} · διεγραμμένο #${t.id}';
    final all = await getAllTools();
    final taken = {for (final x in all) x.name.trim().toLowerCase()};
    var u = 0;
    while (taken.contains(newName.trim().toLowerCase())) {
      u++;
      newName = '${t.name.trim()} · διεγραμμένο #${t.id} ($u)';
    }
    await (await _database).update(
      'remote_tools',
      {'name': newName},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Επαναφορά soft-deleted: πλήρης ενημέρωση πεδίων και `deleted_at = NULL`.
  Future<void> restoreToolClearDeleted(RemoteTool tool) async {
    final cleared = tool.copyWith(clearDeletedAt: true);
    await (await _database).transaction((txn) async {
      await txn.update(
        'remote_tools',
        cleared.toInsertMap(),
        where: 'id = ?',
        whereArgs: [tool.id],
      );
      await _log(txn, AuditActions.restoreRemoteTool, tool.id, tool.name);
    });
  }

  Future<void> swapSortOrderBetweenTools({
    required int toolIdA,
    required int toolIdB,
  }) async {
    if (toolIdA == toolIdB) return;
    final all = await getAllNonDeletedTools();
    if (all.length < 2) return;
    final sorted = [...all]..sort(_compareSortOrder);
    final ids = sorted.map((t) => t.id).toList();
    final ia = ids.indexOf(toolIdA);
    final ib = ids.indexOf(toolIdB);
    if (ia < 0 || ib < 0) return;
    final tmp = ids[ia];
    ids[ia] = ids[ib];
    ids[ib] = tmp;
    final db = await _database;
    await db.transaction((txn) async {
      for (var i = 0; i < ids.length; i++) {
        await txn.update(
          'remote_tools',
          {'sort_order': i + 1},
          where: 'id = ?',
          whereArgs: [ids[i]],
        );
      }
    });
  }
}
