import '../../../core/utils/search_text_normalizer.dart';
import '../models/lansweeper_inventory_asset.dart';

/// Το αποτέλεσμα της ανάγνωσης ενός CSV της αναφοράς.
///
/// Είτε [error] (το αρχείο δεν είναι η αναφορά εξοπλισμού), είτε οι συσκευές.
class LansweeperInventoryParseResult {
  const LansweeperInventoryParseResult._({
    this.assets = const [],
    this.skippedRows = 0,
    this.error,
  });

  const LansweeperInventoryParseResult.failure(String message)
    : this._(error: message);

  const LansweeperInventoryParseResult.success(
    List<LansweeperInventoryAsset> assets, {
    required int skippedRows,
  }) : this._(assets: assets, skippedRows: skippedRows);

  final List<LansweeperInventoryAsset> assets;

  /// Γραμμές χωρίς αριθμό AssetID ή με αριθμό που επαναλαμβάνεται.
  final int skippedRows;
  final String? error;

  bool get isFailure => error != null;
}

/// Οι στήλες της αναφοράς και τα ονόματα με τα οποία αναγνωρίζονται.
///
/// Τα ελληνικά είναι οι τίτλοι που έδωσε η αναφορά του νοσοκομείου
/// («Εξοπλισμός (IP και AssetId)», 08/12/2026)· τα αγγλικά είναι τα ονόματα
/// των πεδίων του Lansweeper, για την περίπτωση που η αναφορά ξαναγραφτεί
/// χωρίς ελληνικούς τίτλους.
enum _Column {
  assetId(['Αριθμός AssetID', 'AssetID']),
  link(['Σύνδεσμος', 'Link']),
  name(['Όνομα', 'AssetName', 'Name']),
  type(['Τύπος', 'AssetType', 'Type']),
  ip(['Διεύθυνση IP', 'IPAddress', 'IP Address']),
  mac(['Διεύθυνση MAC', 'Mac', 'MAC Address']),
  manufacturer(['Κατασκευαστής', 'Manufacturer']),
  model(['Μοντέλο', 'Model']),
  serial(['Σειριακός αριθμός', 'Serialnumber', 'Serial number']),
  os(['Λειτουργικό σύστημα', 'OS']),
  domain(['Τομέας', 'Domain']),
  ipLocation(['Τοποθεσία IP', 'IPLocation', 'IP Location']),
  status(['Κατάσταση', 'State', 'Status']),
  description(['Περιγραφή', 'Description']),
  firstSeen(['Πρώτη καταγραφή', 'Firstseen', 'First seen']),
  lastScan(['Τελευταία επιτυχής σάρωση', 'Lastseen', 'Last seen']);

  const _Column(this.titles);

  final List<String> titles;
}

/// Χωρίς αυτές το αρχείο δεν είναι η αναφορά εξοπλισμού.
const List<_Column> _required = [_Column.assetId, _Column.name, _Column.ip];

final RegExp _assetIdInLink = RegExp(r'assetid=(\d+)', caseSensitive: false);

/// Διαβάζει το κείμενο ενός CSV της αναφοράς εξοπλισμού του Lansweeper.
///
/// - Διαχωριστικό `;` ή `,` (όποιο κυριαρχεί στη γραμμή των τίτλων).
/// - Πεδία σε εισαγωγικά, με διπλά εισαγωγικά μέσα τους και αλλαγές γραμμής
///   (οι περιγραφές πιάνουν πολλές γραμμές).
/// - Ο αριθμός διαβάζεται από τη στήλη του· αν λείπει, από το `AssetID=` του
///   συνδέσμου. Γραμμή χωρίς αριθμό, ή με αριθμό που ήδη υπάρχει, παραλείπεται
///   και μετριέται.
LansweeperInventoryParseResult parseLansweeperInventoryCsv(String content) {
  var text = content;
  if (text.startsWith('﻿')) text = text.substring(1);
  if (text.trim().isEmpty) {
    return const LansweeperInventoryParseResult.failure(
      'Το αρχείο είναι κενό.',
    );
  }
  final firstLine = text.split(RegExp(r'\r?\n')).first;
  final delimiter =
      ';'.allMatches(firstLine).length >= ','.allMatches(firstLine).length
      ? ';'
      : ',';
  final records = _splitCsv(text, delimiter);
  if (records.isEmpty) {
    return const LansweeperInventoryParseResult.failure(
      'Το αρχείο είναι κενό.',
    );
  }

  final header = records.first;
  final positions = <_Column, int>{};
  for (var i = 0; i < header.length; i++) {
    final key = _titleKey(header[i]);
    if (key.isEmpty) continue;
    for (final column in _Column.values) {
      if (positions.containsKey(column)) continue;
      if (column.titles.any((t) => _titleKey(t) == key)) {
        positions[column] = i;
        break;
      }
    }
  }
  final missing = [
    for (final c in _required)
      if (!positions.containsKey(c)) '«${c.titles.first}»',
  ];
  if (missing.isNotEmpty) {
    return LansweeperInventoryParseResult.failure(
      'Το αρχείο δεν έχει ${missing.length == 1 ? 'τη στήλη' : 'τις στήλες'} '
      '${missing.join(', ')}. Δεν φαίνεται να είναι η αναφορά εξοπλισμού '
      'του Lansweeper.',
    );
  }

  final assets = <LansweeperInventoryAsset>[];
  final seen = <int>{};
  var skipped = 0;
  for (final record in records.skip(1)) {
    if (record.every((cell) => cell.trim().isEmpty)) continue;
    String cell(_Column column) {
      final index = positions[column];
      if (index == null || index >= record.length) return '';
      return record[index].trim();
    }

    final id =
        _positiveInt(cell(_Column.assetId)) ??
        _positiveInt(_assetIdInLink.firstMatch(cell(_Column.link))?[1] ?? '');
    if (id == null || !seen.add(id)) {
      skipped++;
      continue;
    }
    assets.add(
      LansweeperInventoryAsset(
        assetId: id,
        link: cell(_Column.link),
        name: cell(_Column.name),
        type: cell(_Column.type),
        ip: cell(_Column.ip),
        mac: cell(_Column.mac),
        manufacturer: cell(_Column.manufacturer),
        model: cell(_Column.model),
        serial: cell(_Column.serial),
        os: cell(_Column.os),
        domain: cell(_Column.domain),
        ipLocation: cell(_Column.ipLocation),
        status: cell(_Column.status),
        description: cell(_Column.description),
        firstSeen: cell(_Column.firstSeen),
        lastScan: cell(_Column.lastScan),
      ),
    );
  }
  if (assets.isEmpty) {
    return const LansweeperInventoryParseResult.failure(
      'Το αρχείο δεν έχει καμία συσκευή με αριθμό AssetID.',
    );
  }
  return LansweeperInventoryParseResult.success(assets, skippedRows: skipped);
}

String _titleKey(String title) =>
    SearchTextNormalizer.normalizeForSearch(title.trim())
        .replaceAll(RegExp(r'\s+'), ' ');

int? _positiveInt(String raw) {
  final value = int.tryParse(raw.trim());
  return value != null && value > 0 ? value : null;
}

/// Χωρίζει το κείμενο σε εγγραφές και πεδία (RFC 4180 με δικό του
/// διαχωριστικό).
List<List<String>> _splitCsv(String text, String delimiter) {
  final records = <List<String>>[];
  var record = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var i = 0;
  void endField() {
    record.add(field.toString());
    field.clear();
  }

  void endRecord() {
    endField();
    records.add(record);
    record = <String>[];
  }

  while (i < text.length) {
    final ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i += 2;
          continue;
        }
        inQuotes = false;
      } else {
        field.write(ch);
      }
      i++;
      continue;
    }
    if (ch == '"') {
      inQuotes = true;
    } else if (ch == delimiter) {
      endField();
    } else if (ch == '\r' || ch == '\n') {
      endRecord();
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
    } else {
      field.write(ch);
    }
    i++;
  }
  if (field.isNotEmpty || record.isNotEmpty) endRecord();
  return records;
}
