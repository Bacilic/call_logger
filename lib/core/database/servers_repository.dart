import 'package:sqflite_common/sqlite_api.dart';

import '../../features/directory/services/directory_save_conflict.dart';
import '../models/managed_server.dart';
import 'audit_service.dart';
import 'database_helper.dart';

/// Ανάγνωση/εγγραφή του πίνακα `servers`.
///
/// Οι διαγραφές είναι **soft**: μια εγγραφή που έφυγε μπορεί να αναφέρεται
/// ακόμη από ιστορικό ή από ανοιχτό διάλογο, και η σκληρή διαγραφή θα άφηνε
/// τον διάλογο να δείχνει κενό όνομα.
class ServersRepository {
  ServersRepository(this._db);

  final DatabaseHelper _db;

  Future<Database> get _database => _db.database;

  static int _compareSortOrder(ManagedServer a, ManagedServer b) {
    final c = a.sortOrder.compareTo(b.sortOrder);
    if (c != 0) return c;
    final n = a.name.compareTo(b.name);
    if (n != 0) return n;
    return a.id.compareTo(b.id);
  }

  /// Όλοι οι μη διαγραμμένοι, ταξινομημένοι.
  Future<List<ManagedServer>> getAll() async {
    final rows = await (await _database).query(
      'servers',
      where: 'deleted_at IS NULL',
      orderBy: 'sort_order ASC, name ASC',
    );
    return rows.map(ManagedServer.fromMap).toList();
  }

  Future<ManagedServer?> getById(int id) async {
    final rows = await (await _database).query(
      'servers',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ManagedServer.fromMap(rows.first);
  }

  Future<int> insert(ManagedServer server) async {
    final db = await _database;
    final all = await getAll();
    final nextOrder = all.isEmpty
        ? 1
        : (all.map((s) => s.sortOrder).reduce((a, b) => a > b ? a : b) + 1);
    final id = await db.transaction((txn) async {
      final id = await txn.insert(
        'servers',
        server.copyWith(sortOrder: nextOrder).toInsertMap(),
      );
      await _log(txn, AuditActions.createServer, id, server.name);
      if (server.isDefault) await _markDefault(txn, id);
      return id;
    });
    return id;
  }

  /// Μία γραμμή Ιστορικού: όνομα, ποιος και πότε — **ποτέ τιμές**, ο
  /// διακομιστής κουβαλά τον κωδικό του διαχειριστή.
  static Future<void> _log(
    DatabaseExecutor executor,
    String action,
    int id,
    String? name,
  ) => AuditService.log(
    executor,
    action: action,
    userPerforming: AuditService.performingUser(),
    entityType: AuditEntityTypes.server,
    entityId: id,
    entityName: name,
  );

  static Future<String?> _nameOf(DatabaseExecutor executor, int id) async {
    final rows = await executor.query(
      'servers',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['name'] as String?;
  }

  static Future<void> _markDefault(DatabaseExecutor txn, int id) async {
    await txn.update('servers', {'is_default': 0}, where: 'is_default = 1');
    await txn.update(
      'servers',
      {'is_default': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Γράφει ολόκληρη την καρτέλα. Με [expected] (η εικόνα που άνοιξε η
  /// φόρμα) σταματά με [DirectoryStaleException] **πριν γράψει**, αν κάποιος
  /// άλλος άλλαξε στο μεταξύ πεδίο που θα ξαναγραφτεί — και το «διαγραμμένο
  /// στις», ώστε ένας διακομιστής που αφαιρέθηκε να μην επανέρχεται σιωπηλά.
  /// Το [force] γράφει από πάνω, όταν ο χρήστης επιμείνει.
  Future<void> update(
    ManagedServer server, {
    ManagedServer? expected,
    bool force = false,
  }) async {
    final attempted = server.toInsertMap();
    await (await _database).transaction((txn) async {
      if (!force && expected != null) {
        final rows = await txn.query(
          'servers',
          where: 'id = ?',
          whereArgs: [server.id],
          limit: 1,
        );
        final conflict = DirectorySaveConflict.between(
          entityType: AuditEntityTypes.server,
          expected: expected.toInsertMap(),
          fresh: rows.isEmpty ? null : rows.first,
          attempted: attempted,
        );
        if (conflict != null) throw DirectoryStaleException(conflict);
      }
      await txn.update(
        'servers',
        attempted,
        where: 'id = ?',
        whereArgs: [server.id],
      );
      await _log(txn, AuditActions.modifyServer, server.id, server.name);
      // Η σήμανση «προεπιλεγμένος» μέσα από τη φόρμα είναι μέρος της ίδιας
      // τροποποίησης· δεν γράφει δεύτερη γραμμή.
      if (server.isDefault) await _markDefault(txn, server.id);
    });
  }

  /// Ένας και μόνο προεπιλεγμένος: η σήμανση καθαρίζεται από όλους τους άλλους
  /// στην ίδια δοσοληψία, ώστε να μη μείνουν ποτέ δύο «προεπιλογές».
  Future<void> setDefault(int id) async {
    final db = await _database;
    await db.transaction((txn) async {
      await _markDefault(txn, id);
      await _log(txn, AuditActions.defaultServer, id, await _nameOf(txn, id));
    });
  }

  /// Soft delete + συμπύκνωση σειράς ώστε το `sort_order` να μένει 1..n.
  ///
  /// Αν έφυγε ο προεπιλεγμένος, η προεπιλογή περνά στον πρώτο που απομένει —
  /// αλλιώς η επίλυση στόχου θα έμενε χωρίς εφεδρεία.
  Future<void> softDelete(int id) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.update(
        'servers',
        {'deleted_at': DateTime.now().toUtc().toIso8601String()},
        where: 'id = ?',
        whereArgs: [id],
      );
      await _log(txn, AuditActions.deleteServer, id, await _nameOf(txn, id));
      final rows = await txn.query('servers', where: 'deleted_at IS NULL');
      final remaining = rows.map(ManagedServer.fromMap).toList()
        ..sort(_compareSortOrder);
      for (var i = 0; i < remaining.length; i++) {
        await txn.update(
          'servers',
          {'sort_order': i + 1},
          where: 'id = ?',
          whereArgs: [remaining[i].id],
        );
      }
      if (remaining.isNotEmpty && !remaining.any((s) => s.isDefault)) {
        await txn.update(
          'servers',
          {'is_default': 1},
          where: 'id = ?',
          whereArgs: [remaining.first.id],
        );
      }
    });
  }
}
