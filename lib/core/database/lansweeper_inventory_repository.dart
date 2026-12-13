import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../features/directory/models/department_kind.dart';
import '../../features/lansweeper_inventory/models/lansweeper_inventory_asset.dart';
import '../../features/lansweeper_inventory/models/lansweeper_inventory_finding.dart';
import 'equipment_repository.dart';
import 'floor_plan_objects_repository.dart';
import 'settings_repository.dart';

/// Η πρώτη γραμμή μιας εισαγωγής, πριν πάρει αριθμό.
class LansweeperInventoryReportHeader {
  const LansweeperInventoryReportHeader({
    required this.exportedAt,
    required this.importedAt,
    required this.importedBy,
    required this.fileName,
    required this.contentHash,
  });

  final DateTime exportedAt;
  final DateTime importedAt;
  final String? importedBy;
  final String fileName;
  final String contentHash;
}

/// Ένα κομμάτι εξοπλισμού, όσο χρειάζεται η διασταύρωση.
///
/// [outsideHospital]: ανήκει σε εταιρεία ή εξωτερική μονάδα (π.χ. Κέντρο
/// Υγείας) — τέτοιος εξοπλισμός δεν μπαίνει στο «Δεν υπάρχουν στο Lansweeper».
typedef LansweeperEquipmentRow = ({
  int id,
  String code,
  String? lansweeperName,
  int? assetId,
  bool outsideHospital,
});

/// Μία συσκευή του χάρτη με όνομα Lansweeper, όσο χρειάζεται η διασταύρωση.
typedef LansweeperMapObjectRow = ({
  int id,
  String name,
  String lansweeperName,
  int? assetId,
  String ip,
  String model,
  String floorLabel,
  String kindName,
});

/// Πόσες αλλαγές γράφτηκαν και πόσες παραλείφθηκαν επειδή το πεδίο άλλαξε
/// στο μεταξύ από άλλον σταθμό.
typedef LansweeperApplyOutcome = ({int applied, int skipped});

/// Persistence των αναφορών εξοπλισμού του Lansweeper και των εγγραφών που
/// κάνει η διασταύρωση στον εξοπλισμό και στον χάρτη.
class LansweeperInventoryRepository {
  LansweeperInventoryRepository(this.db);

  final Database db;

  static const String _reports = 'lansweeper_inventory_reports';
  static const String _assets = 'lansweeper_inventory_assets';
  static const String _kept = 'lansweeper_inventory_kept_values';

  /// Η διεύθυνση της αναφοράς στο Lansweeper — κοινή για όλους τους σταθμούς.
  static const String reportUrlSettingKey = 'lansweeper_inventory_report_url';

  /// Η αναφορά «Εξοπλισμός (IP και AssetId)» του νοσοκομείου (08/12/2026).
  static const String defaultReportUrl =
      'http://10.10.201.22:81/Report/report.aspx?det=web50rep25d7cca6979242e7ba9af20f6bf0a9c5';

  Future<String> reportUrl() async {
    final stored = await SettingsRepository(db).getSetting(reportUrlSettingKey);
    final trimmed = stored?.trim() ?? '';
    return trimmed.isEmpty ? defaultReportUrl : trimmed;
  }

  Future<void> saveReportUrl(String url) =>
      SettingsRepository(db).saveSetting(reportUrlSettingKey, url.trim());

  /// Η αναφορά που έχει ήδη το αποτύπωμα [contentHash], αν υπάρχει.
  Future<LansweeperInventoryReport?> reportWithHash(String contentHash) async {
    final rows = await db.query(
      _reports,
      where: 'content_hash = ?',
      whereArgs: [contentHash],
      limit: 1,
    );
    return rows.isEmpty ? null : LansweeperInventoryReport.fromRow(rows.first);
  }

  /// Γράφει μία αναφορά με όλες τις συσκευές της σε **μία** συναλλαγή.
  ///
  /// `null` όταν το ίδιο αρχείο είχε ήδη εισαχθεί (ο έλεγχος γίνεται μέσα στη
  /// συναλλαγή, ώστε δύο σταθμοί να μην το περάσουν μαζί).
  Future<LansweeperInventoryReport?> insertReport(
    LansweeperInventoryReportHeader header,
    List<LansweeperInventoryAsset> assets,
  ) {
    return db.transaction((txn) async {
      final existing = await txn.query(
        _reports,
        columns: ['id'],
        where: 'content_hash = ?',
        whereArgs: [header.contentHash],
        limit: 1,
      );
      if (existing.isNotEmpty) return null;
      final id = await txn.insert(_reports, {
        'exported_at': header.exportedAt.toIso8601String(),
        'imported_at': header.importedAt.toIso8601String(),
        'imported_by': header.importedBy,
        'file_name': header.fileName,
        'asset_count': assets.length,
        'content_hash': header.contentHash,
      });
      final batch = txn.batch();
      for (final asset in assets) {
        batch.insert(_assets, {'report_id': id, ...asset.toRow()});
      }
      await batch.commit(noResult: true);
      return LansweeperInventoryReport(
        id: id,
        exportedAt: header.exportedAt,
        importedAt: header.importedAt,
        importedBy: header.importedBy,
        fileName: header.fileName,
        assetCount: assets.length,
      );
    });
  }

  /// Όλες οι αναφορές, η νεότερη πρώτη (κατά ημερομηνία εξαγωγής).
  Future<List<LansweeperInventoryReport>> listReports() async {
    final rows = await db.query(_reports, orderBy: 'exported_at DESC, id DESC');
    return [for (final row in rows) LansweeperInventoryReport.fromRow(row)];
  }

  /// Οι συσκευές της αναφοράς [reportId], κατά αριθμό.
  Future<List<LansweeperInventoryAsset>> assetsOf(int reportId) async {
    final rows = await db.query(
      _assets,
      where: 'report_id = ?',
      whereArgs: [reportId],
      orderBy: 'asset_id ASC',
    );
    return [for (final row in rows) LansweeperInventoryAsset.fromRow(row)];
  }

  /// Ο εξοπλισμός που δεν έχει διαγραφεί, με το είδος του τμήματός του.
  Future<List<LansweeperEquipmentRow>> equipmentRows() async {
    final rows = await db.query(
      'equipment AS e LEFT JOIN departments AS d ON d.id = e.department_id',
      columns: [
        'e.id AS id',
        'e.code_equipment AS code_equipment',
        'e.lansweeper_asset_name AS lansweeper_asset_name',
        'e.lansweeper_asset_id AS lansweeper_asset_id',
        'd.kind AS department_kind',
      ],
      where: 'COALESCE(e.is_deleted, 0) = 0',
      orderBy: 'e.code_equipment COLLATE NOCASE ASC',
    );
    return [
      for (final r in rows)
        (
          id: r['id'] as int,
          code: (r['code_equipment'] as String?)?.trim() ?? '',
          lansweeperName: r['lansweeper_asset_name'] as String?,
          assetId: r['lansweeper_asset_id'] as int?,
          outsideHospital: !DepartmentKind.fromDbValue(r['department_kind'])
              .belongsToHospital,
        ),
    ];
  }

  /// Οι συσκευές του χάρτη που έχουν όνομα Lansweeper — μόνο αυτές
  /// ταυτίζονται με την αναφορά.
  Future<List<LansweeperMapObjectRow>> mapObjectRows() async {
    final rows = await db.query(
      'building_map_objects AS o '
      'LEFT JOIN building_map_floors AS f ON f.id = o.floor_id '
      'LEFT JOIN building_map_object_kinds AS k ON k.id = o.kind_id',
      columns: [
        'o.id AS id',
        'o.name AS name',
        'o.lansweeper_name AS lansweeper_name',
        'o.lansweeper_asset_id AS lansweeper_asset_id',
        'o.ip AS ip',
        'o.model AS model',
        'f.label AS floor_label',
        'k.name AS kind_name',
      ],
      where: "TRIM(COALESCE(o.lansweeper_name, '')) <> ''",
      orderBy: 'o.lansweeper_name COLLATE NOCASE ASC',
    );
    return [
      for (final r in rows)
        (
          id: r['id'] as int,
          name: (r['name'] as String?)?.trim() ?? '',
          lansweeperName: (r['lansweeper_name'] as String).trim(),
          assetId: r['lansweeper_asset_id'] as int?,
          ip: (r['ip'] as String?)?.trim() ?? '',
          model: (r['model'] as String?)?.trim() ?? '',
          floorLabel: (r['floor_label'] as String?)?.trim() ?? '',
          kindName: (r['kind_name'] as String?)?.trim() ?? '',
        ),
    ];
  }

  /// Όλες οι αποφάσεις «κράτα τη δική μου τιμή». Γραμμές με είδος ή πεδίο
  /// που δεν αναγνωρίζει αυτή η έκδοση αγνοούνται.
  Future<List<LansweeperKeptValue>> keptValues() async {
    final rows = await db.query(_kept);
    final out = <LansweeperKeptValue>[];
    for (final r in rows) {
      final kind = LansweeperSubjectKind.values.asNameMap()[r['subject_kind']];
      final field = LansweeperField.values.asNameMap()[r['field']];
      if (kind == null || field == null) continue;
      out.add(
        LansweeperKeptValue(
          kind: kind,
          subjectId: r['subject_id'] as int,
          field: field,
          keptValue: r['kept_value'] as String? ?? '',
          lansweeperValue: r['lansweeper_value'] as String? ?? '',
        ),
      );
    }
    return out;
  }

  /// Γράφει την απόφαση [kept]· αντικαθιστά παλιότερη για το ίδιο πεδίο.
  Future<void> keepValue(
    LansweeperKeptValue kept, {
    required String? keptBy,
    required DateTime keptAt,
  }) {
    return db.insert(_kept, {
      'subject_kind': kept.kind.name,
      'subject_id': kept.subjectId,
      'field': kept.field.name,
      'kept_value': kept.keptValue,
      'lansweeper_value': kept.lansweeperValue,
      'kept_at': keptAt.toIso8601String(),
      'kept_by': keptBy,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Γράφει τις [changes] σε **μία** συναλλαγή.
  ///
  /// Κάθε αλλαγή γράφεται μόνο αν το πεδίο έχει ακόμη την τιμή που είδε ο
  /// χρήστης· αλλιώς παραλείπεται. Ο εξοπλισμός γράφεται από τη δική του
  /// διαδρομή ([EquipmentRepository.updateEquipment]), ώστε να μπαίνει στο
  /// Ιστορικό και να ξαναχτίζεται η αναζήτηση των κλήσεων.
  Future<LansweeperApplyOutcome> applyChanges(
    List<LansweeperFieldChange> changes,
  ) {
    if (changes.isEmpty) {
      return Future.value((applied: 0, skipped: 0));
    }
    final equipment = EquipmentRepository(db);
    return db.transaction((txn) async {
      var applied = 0;
      var skipped = 0;
      for (final change in changes) {
        final table = switch (change.kind) {
          LansweeperSubjectKind.equipment => 'equipment',
          LansweeperSubjectKind.mapObject => 'building_map_objects',
        };
        final column = _columnOf(change);
        if (column == null) {
          skipped++;
          continue;
        }
        final rows = await txn.query(
          table,
          columns: [column],
          where: 'id = ?',
          whereArgs: [change.subjectId],
          limit: 1,
        );
        if (rows.isEmpty || !_sameValue(rows.first[column], change.expected)) {
          skipped++;
          continue;
        }
        final values = {column: change.value};
        final n = switch (change.kind) {
          LansweeperSubjectKind.equipment => await equipment.updateEquipment(
            change.subjectId,
            values,
            expected: null,
            executor: txn,
          ),
          LansweeperSubjectKind.mapObject =>
            await FloorPlanObjectsRepository.updateColumnsInTxn(
              txn,
              change.subjectId,
              values,
            ),
        };
        if (n > 0) {
          applied++;
          // Η τιμή του Lansweeper γράφτηκε: η παλιά απόφαση «κράτα τη δική
          // μου» δεν αφορά πια τίποτα.
          await txn.delete(
            _kept,
            where: 'subject_kind = ? AND subject_id = ? AND field = ?',
            whereArgs: [change.kind.name, change.subjectId, change.field.name],
          );
        } else {
          skipped++;
        }
      }
      return (applied: applied, skipped: skipped);
    });
  }

  /// Ο εξοπλισμός έχει μόνο τον αριθμό· IP και μοντέλο ζουν στον χάρτη.
  static String? _columnOf(LansweeperFieldChange change) {
    return switch ((change.kind, change.field)) {
      (_, LansweeperField.assetId) => 'lansweeper_asset_id',
      (LansweeperSubjectKind.mapObject, LansweeperField.ip) => 'ip',
      (LansweeperSubjectKind.mapObject, LansweeperField.model) => 'model',
      _ => null,
    };
  }

  /// Κενό κείμενο και `null` λογαριάζονται ίδια· το κείμενο συγκρίνεται χωρίς
  /// τα κενά των άκρων.
  static bool _sameValue(Object? stored, Object? expected) {
    Object? norm(Object? v) {
      if (v is String) {
        final t = v.trim();
        return t.isEmpty ? null : t;
      }
      return v;
    }

    return norm(stored) == norm(expected);
  }
}
