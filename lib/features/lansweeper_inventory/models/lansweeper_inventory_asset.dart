/// Μία συσκευή της αναφοράς εξοπλισμού του Lansweeper.
///
/// **Όλα τα πεδία ως κείμενο, όπως ήταν στο αρχείο** — χωρίς διόρθωση ή
/// μετατροπή. Μόνο ο [assetId] είναι αριθμός, γιατί είναι το κλειδί της
/// συσκευής στο Lansweeper (το `AssetID=` της σελίδας της).
class LansweeperInventoryAsset {
  const LansweeperInventoryAsset({
    required this.assetId,
    this.link = '',
    this.name = '',
    this.type = '',
    this.ip = '',
    this.mac = '',
    this.manufacturer = '',
    this.model = '',
    this.serial = '',
    this.os = '',
    this.domain = '',
    this.ipLocation = '',
    this.status = '',
    this.description = '',
    this.firstSeen = '',
    this.lastScan = '',
  });

  final int assetId;
  final String link;
  final String name;
  final String type;
  final String ip;
  final String mac;
  final String manufacturer;
  final String model;
  final String serial;
  final String os;
  final String domain;
  final String ipLocation;
  final String status;
  final String description;
  final String firstSeen;
  final String lastScan;

  /// Οι στήλες του πίνακα `lansweeper_inventory_assets`, χωρίς το `report_id`.
  Map<String, Object?> toRow() => {
    'asset_id': assetId,
    'link': link,
    'name': name,
    'type': type,
    'ip': ip,
    'mac': mac,
    'manufacturer': manufacturer,
    'model': model,
    'serial': serial,
    'os': os,
    'domain': domain,
    'ip_location': ipLocation,
    'status': status,
    'description': description,
    'first_seen': firstSeen,
    'last_scan': lastScan,
  };

  factory LansweeperInventoryAsset.fromRow(Map<String, Object?> row) {
    String text(String key) => (row[key] as String?) ?? '';
    return LansweeperInventoryAsset(
      assetId: row['asset_id'] as int,
      link: text('link'),
      name: text('name'),
      type: text('type'),
      ip: text('ip'),
      mac: text('mac'),
      manufacturer: text('manufacturer'),
      model: text('model'),
      serial: text('serial'),
      os: text('os'),
      domain: text('domain'),
      ipLocation: text('ip_location'),
      status: text('status'),
      description: text('description'),
      firstSeen: text('first_seen'),
      lastScan: text('last_scan'),
    );
  }
}

/// Μία αναφορά που εισήχθη: πότε, από ποιον, πόσες συσκευές είχε.
class LansweeperInventoryReport {
  const LansweeperInventoryReport({
    required this.id,
    required this.exportedAt,
    required this.importedAt,
    required this.importedBy,
    required this.fileName,
    required this.assetCount,
  });

  final int id;

  /// Πότε κατέβηκε το αρχείο — η ημερομηνία με την οποία φαίνεται παντού.
  final DateTime exportedAt;
  final DateTime importedAt;
  final String? importedBy;
  final String fileName;
  final int assetCount;

  factory LansweeperInventoryReport.fromRow(Map<String, Object?> row) {
    return LansweeperInventoryReport(
      id: row['id'] as int,
      exportedAt: DateTime.parse(row['exported_at'] as String),
      importedAt: DateTime.parse(row['imported_at'] as String),
      importedBy: row['imported_by'] as String?,
      fileName: row['file_name'] as String,
      assetCount: row['asset_count'] as int,
    );
  }
}
