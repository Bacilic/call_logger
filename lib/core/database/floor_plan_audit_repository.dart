import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/audit_retention_class.dart';
import 'audit_service.dart';

/// Οι ενέργειες του Χάρτη στο Ιστορικό που δεν βγαίνουν από μία κίνηση
/// σχεδίασης. Οι χωριστές γραμμές των κινήσεων έχουν τις δικές τους στο
/// `FloorPlanAuditEventKind`.
abstract final class FloorPlanAuditActions {
  /// Η γραμμή-σύνοψη μιας συνεδρίας σχεδίασης.
  static const String session = 'ΣΧΕΔΙΑΣΗ ΧΑΡΤΗ';
  static const String createFloor = 'ΔΗΜΙΟΥΡΓΙΑ ΟΡΟΦΟΥ';
  static const String activateFloor = 'ΕΝΕΡΓΟΠΟΙΗΣΗ ΟΡΟΦΟΥ';

  /// **Μόνιμη** εγγραφή: μόλις σβηστεί ο όροφος, τίποτα άλλο δεν θυμάται ότι
  /// υπήρξε (απόφαση 10/12/2026).
  static const String deleteFloor = kFloorDeletionAction;
}

/// Οι γραμμές του Χάρτη στο Ιστορικό.
///
/// Η σύνοψη μιας συνεδρίας είναι **μία** γραμμή που ξαναγράφεται όσο κρατά η
/// συνεδρία, ώστε ό,τι έγινε να μένει γραμμένο και αν η εφαρμογή κλείσει
/// απότομα.
class FloorPlanAuditRepository {
  FloorPlanAuditRepository(this.db);

  final Database db;

  /// Γράφει τη σύνοψη μιας νέας συνεδρίας και επιστρέφει το id της.
  Future<int> insertSession({
    required int floorId,
    required String floorLabel,
    required DateTime startedAt,
    required String details,
    required Map<String, dynamic> counts,
  }) {
    final row = <String, dynamic>{
      'action': FloorPlanAuditActions.session,
      'timestamp': startedAt.toIso8601String(),
      'user_performing': AuditService.performingUser(),
      'details': details,
      'entity_type': AuditEntityTypes.buildingMap,
      'entity_id': floorId,
      'entity_name': floorLabel,
      'old_values_json': null,
      'new_values_json': counts.isEmpty ? null : jsonEncode(counts),
    };
    row['search_text'] = AuditService.rebuildSearchTextForRow(row);
    return db.insert('audit_log', row);
  }

  /// Ξαναγράφει τη σύνοψη [id] με τα νέα νούμερα.
  Future<void> updateSession(
    int id, {
    required String details,
    required Map<String, dynamic> counts,
  }) async {
    final rows = await db.query(
      'audit_log',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final row = Map<String, dynamic>.from(rows.first)
      ..['details'] = details
      ..['new_values_json'] = counts.isEmpty ? null : jsonEncode(counts);
    await db.update(
      'audit_log',
      {
        'details': row['details'],
        'new_values_json': row['new_values_json'],
        'search_text': AuditService.rebuildSearchTextForRow(row),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Μία χωριστή γραμμή: θέση Καταλόγου, καλώδιο, αντικείμενο με όνομα.
  Future<void> logEvent({
    required int floorId,
    required String floorLabel,
    required String action,
    required String name,
    String? details,
  }) => AuditService.log(
    db,
    action: action,
    userPerforming: AuditService.performingUser(),
    entityType: AuditEntityTypes.buildingMap,
    entityId: floorId,
    entityName: name,
    details: [
      'Όροφος: $floorLabel.',
      if (details != null && details.isNotEmpty) details,
    ].join(' '),
  );

  /// Γέννηση, ενεργοποίηση ή διαγραφή ορόφου.
  Future<void> logFloor({
    required String action,
    required int floorId,
    required String floorLabel,
  }) => logFloorWith(
    db,
    action: action,
    floorId: floorId,
    floorLabel: floorLabel,
  );

  /// Όπως το [logFloor], μέσα στη συναλλαγή της ίδιας της αλλαγής.
  static Future<void> logFloorWith(
    DatabaseExecutor executor, {
    required String action,
    required int floorId,
    String? floorLabel,
  }) async {
    final label = floorLabel ?? await floorLabelOf(executor, floorId);
    await AuditService.log(
      executor,
      action: action,
      userPerforming: AuditService.performingUser(),
      entityType: AuditEntityTypes.buildingMap,
      entityId: floorId,
      entityName: label,
    );
  }

  static Future<String> floorLabelOf(
    DatabaseExecutor executor,
    int floorId,
  ) async {
    final rows = await executor.query(
      'building_map_floors',
      columns: ['label'],
      where: 'id = ?',
      whereArgs: [floorId],
      limit: 1,
    );
    final label = rows.isEmpty ? null : rows.first['label'] as String?;
    return (label == null || label.trim().isEmpty)
        ? 'Όροφος #$floorId'
        : label.trim();
  }
}
