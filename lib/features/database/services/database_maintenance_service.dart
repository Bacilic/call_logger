import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/database/database_file_bundle.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/database/database_maintenance_repository.dart';
import '../../../core/database/audit_service.dart';
import '../../../core/services/settings_service.dart';
import '../../tasks/models/task.dart';
import 'active_backup_settings.dart';
import 'backup_run_gate.dart';
import 'database_backup_audit.dart';
import 'database_backup_service.dart';
import '../../../core/utils/file_path_identity.dart';

/// Αποτέλεσμα προσπάθειας αντιγράφου πριν από επικίνδυνη ενέργεια.
enum MaintenanceBackupPrecheck {
  /// Επιτυχές αντίγραφο ή δεν απαιτήθηκε επειδή δεν ήταν ενεργό.
  ok,

  /// Απενεργοποιημένο ή άδειος προορισμός — χρειάζεται επιβεβαίωση χρήστη.
  notConfigured,

  /// Σφάλμα εκτέλεσης backup.
  failed,
}

/// Αποτέλεσμα αντικατάστασης της τρέχουσας βάσης με νέο κενό αρχείο (ίδια διαδρομή).
class ReplaceDatabaseResult {
  const ReplaceDatabaseResult._({
    required this.success,
    this.errorMessage,
    this.renameFailedFilePath,
    this.renameFailedFolder,
    this.sourceDbPathForLockDiagnostic,
  });

  const ReplaceDatabaseResult.success() : this._(success: true);

  const ReplaceDatabaseResult.failure(String message)
    : this._(success: false, errorMessage: message);

  /// Η μετονομασία απέτυχε· εμφάνιση διαδρομής και άνοιγμα φακέλου.
  const ReplaceDatabaseResult.renameFailed({
    required String filePath,
    required String folderPath,
    String? sourceDbPathForLockDiagnostic,
  }) : this._(
         success: false,
         renameFailedFilePath: filePath,
         renameFailedFolder: folderPath,
         sourceDbPathForLockDiagnostic: sourceDbPathForLockDiagnostic,
         errorMessage: 'Δεν ήταν δυνατή η μετονομασία του τρέχοντος αρχείου (π.χ. κλειδωμένο από άλλη διεργασία).',
       );

  final bool success;
  final String? errorMessage;
  final String? renameFailedFilePath;
  final String? renameFailedFolder;

  /// Διαδρομή αρχείου πριν τη μετονομασία (για `LockDiagnosticService`).
  final String? sourceDbPathForLockDiagnostic;
}

/// Λειτουργίες συντήρησης βάσης (εκκαθάριση whitelist, VACUUM/REINDEX, νέα βάση).
class DatabaseMaintenanceService {
  DatabaseMaintenanceService();

  /// Πίνακες επιτρεπτοί για πλήρες `DELETE` / στοχευμένη εκκαθάριση (όχι κλήσεις/χρήστες κ.λπ.).
  static const Set<String> purgeableTables = {
    'audit_log',
    'tasks',
    'knowledge_base',
    'user_dictionary',
  };

  static const List<String> purgeableTablesUiOrder = [
    'audit_log',
    'tasks',
    'knowledge_base',
    'user_dictionary',
  ];

  static bool isPurgeableTable(String name) => purgeableTables.contains(name);

  /// Ξεκινά backup αν είναι ενεργό και υπάρχει προορισμός.
  ///
  /// Οι ρυθμίσεις έρχονται από την [ActiveBackupSettings] — το αντίγραφο
  /// ασφαλείας πριν από συντήρηση πηγαίνει στον φάκελο που βλέπει και ο
  /// συνδεδεμένος χρήστης στην οθόνη του, όχι σε παγωμένη παλιά τιμή.
  Future<({MaintenanceBackupPrecheck kind, String? message})>
  runPreMaintenanceBackup() async {
    try {
      final settings = await ActiveBackupSettings.read();
      if (!settings.backupOnExit ||
          settings.destinationDirectory.trim().isEmpty) {
        await DatabaseBackupAudit.log(
          trigger: BackupAuditTrigger.maintenance,
          outcome: BackupAuditOutcome.skipped,
          details: !settings.backupOnExit
              ? 'Παραλείφθηκε αντίγραφο πριν από συντήρηση: τα αντίγραφα είναι απενεργοποιημένα ή δεν έχει οριστεί προορισμός.'
              : 'Παραλείφθηκε αντίγραφο πριν από συντήρηση: δεν έχει οριστεί φάκελος προορισμού.',
          destination: settings.destinationDirectory.trim(),
        );
        return (kind: MaintenanceBackupPrecheck.notConfigured, message: null);
      }
      // Η συντήρηση θέλει δικό της φρέσκο αντίγραφο, όχι όποιο έτρεχε ήδη και
      // μπορεί να μην έχει τις τελευταίες αλλαγές.
      await BackupRunGate.whenIdle();
      final r = await DatabaseBackupService.runBackup(
        settings,
        auditTrigger: BackupAuditTrigger.maintenance,
      );
      if (r.success) {
        return (kind: MaintenanceBackupPrecheck.ok, message: r.message);
      }
      return (
        kind: MaintenanceBackupPrecheck.failed,
        message: r.message ?? 'Άγνωστο σφάλμα αντιγράφου.',
      );
    } catch (e) {
      return (kind: MaintenanceBackupPrecheck.failed, message: e.toString());
    }
  }

  Future<void> runVacuum() async {
    final repo = await DatabaseMaintenanceRepositoryFactory.fromHelper();
    await repo.vacuum();
    try {
      final user = AuditService.performingUser();
      await AuditService.log(
        repo.db,
        action: 'VACUUM ΒΑΣΗΣ',
        userPerforming: user,
        entityType: AuditEntityTypes.maintenance,
        details: 'VACUUM',
      );
    } catch (_) {}
  }

  Future<void> runReindex() async {
    final repo = await DatabaseMaintenanceRepositoryFactory.fromHelper();
    await repo.reindex();
    try {
      final user = AuditService.performingUser();
      await AuditService.log(
        repo.db,
        action: 'REINDEX ΒΑΣΗΣ',
        userPerforming: user,
        entityType: AuditEntityTypes.maintenance,
        details: 'REINDEX',
      );
    } catch (_) {}
  }

  /// Πλήρες άδειασμα επιτρεπτού πίνακα (`DELETE FROM`, όχι `DROP`).
  Future<int> clearTableFull(String tableName) async {
    if (!isPurgeableTable(tableName)) {
      throw ArgumentError(
        'Ο πίνακας δεν επιτρέπεται για εκκαθάριση: $tableName',
      );
    }
    final db = await DatabaseHelper.instance.database;
    // Εκκαθάριση και ίχνος σε μία συναλλαγή: αν το Ιστορικό δεν γράφεται,
    // δεν σβήνεται τίποτα (απόφαση Διευθυντή 22/11/2026).
    return db.transaction((txn) async {
      final n = await DatabaseMaintenanceRepository(db)
          .deleteAllRows(tableName, executor: txn);
      if (tableName != 'audit_log') {
        await AuditService.log(
          txn,
          action: 'ΠΛΗΡΗΣ ΕΚΚΑΘΑΡΙΣΗ ΠΙΝΑΚΑ',
          userPerforming: AuditService.performingUser(),
          entityType: AuditEntityTypes.maintenance,
          details: 'table=$tableName',
          newValues: {'table': tableName, 'rows_deleted': n},
        );
      }
      return n;
    });
  }

  /// Διαγραφή εγγραφών audit με `timestamp` (ISO) παλαιότερες από [cutoff].
  Future<int> deleteAuditLogOlderThan(DateTime cutoff) async {
    if (!isPurgeableTable('audit_log')) {
      throw StateError('audit_log not purgeable');
    }
    final db = await DatabaseHelper.instance.database;
    final iso = cutoff.toIso8601String();
    return db.transaction((txn) async {
      final n = await DatabaseMaintenanceRepository(db)
          .deleteAuditLogRowsBefore(iso, executor: txn);
      await AuditService.log(
        txn,
        action: 'ΕΚΚΑΘΑΡΙΣΗ ΠΑΛΑΙΩΝ ΕΓΓΡΑΦΩΝ AUDIT',
        userPerforming: AuditService.performingUser(),
        entityType: AuditEntityTypes.maintenance,
        details: 'deleteAuditLogOlderThan',
        newValues: {'removed': n, 'cutoff': iso},
      );
      return n;
    });
  }

  /// Διαγραφή μόνο κλειστών εκκρεμοτήτων με `updated_at` πριν το [cutoff].
  Future<int> deleteClosedTasksOlderThan(DateTime cutoff) async {
    if (!isPurgeableTable('tasks')) {
      throw StateError('tasks not purgeable');
    }
    final db = await DatabaseHelper.instance.database;
    final closed = TaskStatus.closed.toDbValue;
    final iso = cutoff.toIso8601String();
    return db.transaction((txn) async {
      final n = await DatabaseMaintenanceRepository(db).deleteClosedTasksBefore(
        closedStatus: closed,
        isoCutoff: iso,
        executor: txn,
      );
      if (n > 0) {
        await AuditService.log(
          txn,
          action: 'ΔΙΑΓΡΑΦΗ ΠΑΛΑΙΩΝ ΚΛΕΙΣΤΩΝ ΕΚΚΡΕΜΟΤΗΤΩΝ',
          userPerforming: AuditService.performingUser(),
          entityType: AuditEntityTypes.maintenance,
          details: 'deleteClosedTasksOlderThan',
          newValues: {'removed': n, 'cutoff': iso},
        );
      }
      return n;
    });
  }

  /// Αφαίρεση ημερολογιακών μηνών (π.χ. audit «παλαιότερα από N μήνες»).
  static DateTime subtractCalendarMonths(DateTime from, int months) {
    var y = from.year;
    var m = from.month - months;
    while (m < 1) {
      m += 12;
      y -= 1;
    }
    var day = from.day;
    while (day > DateTime(y, m + 1, 0).day) {
      day--;
    }
    return DateTime(
      y,
      m,
      day,
      from.hour,
      from.minute,
      from.second,
      from.millisecond,
    );
  }

  /// Αντίστοιχο της οδηγίας «6 μήνες» για κλειστά tasks.
  Future<int> deleteClosedTasksOlderThanSixMonths() =>
      deleteClosedTasksOlderThan(subtractCalendarMonths(DateTime.now(), 6));

  /// Π.χ. `call_logger.db` → `call_logger_old_25-07-2026.db` (μοναδικό στον φάκελο).
  ///
  /// Ίδια συνάρτηση με αυτήν που ανακοινώνει το όνομα στο UI πριν την πράξη.
  String _desiredOldDatabaseBackupName(String currentDbPath) =>
      resolveRenamedOldDatabaseFileName(currentDatabasePath: currentDbPath);

  Future<void> _renameSqliteBundle(String dbPath, String newMainFileName) =>
      renameDatabaseBundle(dbPath, newMainFileName);

  /// Μεταφορά σε νέο αρχείο: **μόνο μετονομασία** της τρέχουσας βάσης (`όνομα_old_YYYY-MM-DD.db`),
  /// χωρίς διαγραφή της παλιάς. Αν στον στόχο υπάρχει ήδη αρχείο (και δεν είναι η τρέχουσα βάση), επιστρέφει σφάλμα.
  ///
  /// Αν ο στόχος ταυτίζεται με την ενεργή διαδρομή → [replaceCurrentDatabaseWithNew].
  Future<ReplaceDatabaseResult> createNewDatabaseAtChosenPath(
    String targetAbsolutePath,
  ) async {
    final settings = SettingsService();
    final configuredPath = (await settings.getDatabasePath()).trim();
    if (configuredPath.isEmpty) {
      return const ReplaceDatabaseResult.failure(
        'Δεν έχει οριστεί διαδρομή βάσης στις ρυθμίσεις.',
      );
    }

    final dbPath = (await DatabaseHelper.instance.database).path;
    if (!pathsReferToSameFile(dbPath, configuredPath)) {
      return ReplaceDatabaseResult.failure(
        'Η ενεργή βάση (${p.basename(dbPath)}) δεν ταιριάζει με τη ρυθμισμένη διαδρομή.',
      );
    }

    final normTarget = p.normalize(p.absolute(targetAbsolutePath.trim()));
    if (normTarget.isEmpty) {
      return const ReplaceDatabaseResult.failure('Κενή διαδρομή προορισμού.');
    }

    if (pathsReferToSameFile(normTarget, dbPath)) {
      return replaceCurrentDatabaseWithNew();
    }

    if (await File(normTarget).exists()) {
      return const ReplaceDatabaseResult.failure(
        'Στον στόχο υπάρχει ήδη αρχείο. Δεν διαγράφουμε υπάρχοντα αρχεία· '
        'μετονομάστε ή μετακινήστε το χειροκίνητα και δοκιμάστε ξανά.',
      );
    }

    final dir = p.dirname(dbPath);
    final oldName = _desiredOldDatabaseBackupName(dbPath);
    final oldFullPath = p.join(dir, oldName);
    final sourceForDiagnostic = dbPath;

    await DatabaseHelper.instance.closeConnection();

    try {
      await _renameSqliteBundle(dbPath, oldName);
    } catch (_) {
      try {
        await DatabaseHelper.instance.initializeDatabase();
      } catch (_) {}
      return ReplaceDatabaseResult.renameFailed(
        filePath: oldFullPath,
        folderPath: dir,
        sourceDbPathForLockDiagnostic: sourceForDiagnostic,
      );
    }

    try {
      await DatabaseHelper.instance.createNewDatabaseFile(normTarget);
      await settings.setDatabasePath(normTarget);
      await DatabaseHelper.instance.initializeDatabase();
      await settings.recordVerifiedDatabasePath(normTarget);
    } catch (e) {
      try {
        await DatabaseHelper.instance.initializeDatabase();
      } catch (_) {}
      return ReplaceDatabaseResult.failure(
        'Αποτυχία δημιουργίας ή αποθήκευσης νέας διαδρομής: $e',
      );
    }

    try {
      final dbLog = await DatabaseHelper.instance.database;
      final user = AuditService.performingUser();
      await AuditService.log(
        dbLog,
        action: 'ΝΕΑ ΒΑΣΗ ΣΕ ΕΠΙΛΕΓΜΕΝΗ ΔΙΑΔΡΟΜΗ',
        userPerforming: user,
        entityType: AuditEntityTypes.maintenance,
        details: 'createNewDatabaseAtChosenPath',
        newValues: {'path': normTarget, 'previous_renamed_to': oldName},
      );
    } catch (_) {}

    return const ReplaceDatabaseResult.success();
  }

  /// Κλείνει σύνδεση, μετονομάζει τρέχον bundle σε `{όνομα}_old_YYYY-MM-DD.db`, δημιουργεί νέο κενό αρχείο στην ίδια διαδρομή ρύθμισης.
  Future<ReplaceDatabaseResult> replaceCurrentDatabaseWithNew() async {
    final settings = SettingsService();
    final configuredPath = (await settings.getDatabasePath()).trim();
    if (configuredPath.isEmpty) {
      return const ReplaceDatabaseResult.failure(
        'Δεν έχει οριστεί διαδρομή βάσης στις ρυθμίσεις.',
      );
    }

    final dbPath = (await DatabaseHelper.instance.database).path;
    if (!pathsReferToSameFile(dbPath, configuredPath)) {
      return ReplaceDatabaseResult.failure(
        'Η ενεργή βάση (${p.basename(dbPath)}) δεν ταιριάζει με τη ρυθμισμένη διαδρομή.',
      );
    }

    final dir = p.dirname(dbPath);
    final oldName = _desiredOldDatabaseBackupName(dbPath);
    final oldFullPath = p.join(dir, oldName);
    final sourceForDiagnostic = dbPath;

    await DatabaseHelper.instance.closeConnection();

    try {
      await _renameSqliteBundle(dbPath, oldName);
    } catch (e) {
      try {
        await DatabaseHelper.instance.initializeDatabase();
      } catch (_) {}
      return ReplaceDatabaseResult.renameFailed(
        filePath: oldFullPath,
        folderPath: dir,
        sourceDbPathForLockDiagnostic: sourceForDiagnostic,
      );
    }

    try {
      await DatabaseHelper.instance.createNewDatabaseFile(dbPath);
    } catch (e) {
      try {
        await DatabaseHelper.instance.initializeDatabase();
      } catch (_) {}
      return ReplaceDatabaseResult.failure(
        'Μετά τη μετονομασία απέτυχε η δημιουργία νέας βάσης: $e',
      );
    }

    try {
      await DatabaseHelper.instance.initializeDatabase();
    } catch (e) {
      return ReplaceDatabaseResult.failure(
        'Η νέα βάση δημιουργήθηκε αλλά απέτυχε το άνοιγμα: $e',
      );
    }

    try {
      final dbLog = await DatabaseHelper.instance.database;
      final user = AuditService.performingUser();
      await AuditService.log(
        dbLog,
        action: 'ΑΝΤΙΚΑΤΑΣΤΑΣΗ ΤΡΕΧΟΥΣΑΣ ΒΑΣΗΣ ΜΕ ΝΕΑ',
        userPerforming: user,
        entityType: AuditEntityTypes.maintenance,
        details: 'replaceCurrentDatabaseWithNew',
        newValues: {'path': dbPath, 'previous_bundle_renamed_to': oldName},
      );
    } catch (_) {}

    return const ReplaceDatabaseResult.success();
  }

  /// Άνοιγμα εξερευνητή αρχείων στη θέση αρχείου (Windows: `/select`, macOS: `-R`).
  static Future<void> revealFileInExplorer(String filePath) async {
    final norm = p.normalize(filePath);
    if (Platform.isWindows) {
      await Process.run('explorer', ['/select,', norm]);
    } else if (Platform.isMacOS) {
      await Process.run('open', ['-R', norm]);
    } else {
      final dir = File(norm).parent.path;
      await Process.run('xdg-open', [dir]);
    }
  }

  static Future<void> openFolderInExplorer(String folderPath) async {
    final norm = p.normalize(folderPath);
    if (Platform.isWindows) {
      await Process.run('explorer', [norm]);
    } else if (Platform.isMacOS) {
      await Process.run('open', [norm]);
    } else {
      await Process.run('xdg-open', [norm]);
    }
  }

  /// Άνοιγμα αρχείου με την προεπιλεγμένη εφαρμογή του συστήματος
  /// (π.χ. ένα `.log` στο Σημειωματάριο).
  static Future<void> openFileInDefaultApp(String filePath) async {
    final norm = p.normalize(filePath);
    if (Platform.isWindows) {
      await Process.run('explorer', [norm]);
    } else if (Platform.isMacOS) {
      await Process.run('open', [norm]);
    } else {
      await Process.run('xdg-open', [norm]);
    }
  }
}
