/// Γράφει την εξαγωγή των Στατιστικών σε αρχείο Excel.
///
/// Ένα φύλλο ανά πίνακα. Το πρώτο φύλλο ξεκινά με τον τίτλο και τα φίλτρα της
/// στιγμής: το αρχείο ταξιδεύει μακριά από την οθόνη που το γέννησε, οπότε
/// πρέπει να λέει μόνο του τι δείχνει.
library;

import 'dart:typed_data';

import '../../../core/utils/xlsx_writer.dart';

import 'dashboard_export_document.dart';

/// Το όνομα φύλλου του Excel δεν αντέχει τα πάντα: μέχρι 31 χαρακτήρες, και
/// χωρίς τα σημεία που το ίδιο το Excel κρατά για τις αναφορές του.
String sanitizeExcelSheetName(String title) {
  var name = title;
  for (final forbidden in const [r'\', '/', '*', '?', ':', '[', ']']) {
    name = name.replaceAll(forbidden, ' ');
  }
  name = name.trim();
  if (name.isEmpty) name = 'Φύλλο';
  return name.length <= 31 ? name : name.substring(0, 31);
}

/// Τα bytes ενός `.xlsx` με το περιεχόμενο του [document].
Uint8List buildDashboardExcel(DashboardExportDocument document) {
  final sheets = <XlsxSheet>[];
  final usedNames = <String>{};
  for (final table in document.tables) {
    var sheetName = sanitizeExcelSheetName(table.title);
    // Δύο πίνακες με το ίδιο κομμένο όνομα θα έγραφαν ο ένας πάνω στον άλλον.
    var suffix = 2;
    while (!usedNames.add(sheetName)) {
      final tail = ' ($suffix)';
      final head = sanitizeExcelSheetName(table.title);
      sheetName =
          (head.length + tail.length <= 31
              ? head
              : head.substring(0, 31 - tail.length)) +
          tail;
      suffix++;
    }

    final sheet = XlsxSheet(sheetName);
    sheets.add(sheet);

    if (sheets.length == 1) _writeDocumentHeader(sheet, document);

    sheet.addRow([
      for (final column in table.columns)
        XlsxCell(column, style: XlsxCellStyle.bold),
    ]);

    if (table.isEmpty) {
      sheet.addRow([const XlsxCell('Δεν υπάρχουν δεδομένα.')]);
      continue;
    }

    for (final row in table.rows) {
      sheet.addRow([for (final value in row) XlsxCell(value)]);
    }
  }

  return encodeXlsx(sheets);
}

/// Ο τίτλος και τα φίλτρα της στιγμής, στην κορυφή του πρώτου φύλλου.
void _writeDocumentHeader(XlsxSheet sheet, DashboardExportDocument document) {
  sheet
    ..addRow([XlsxCell(document.title, style: XlsxCellStyle.title)])
    ..addRow([
      const XlsxCell('Διάστημα', style: XlsxCellStyle.bold),
      XlsxCell(document.rangeLabel),
    ])
    ..addRow([
      const XlsxCell('Δημιουργήθηκε', style: XlsxCellStyle.bold),
      XlsxCell(document.generatedAtLabel),
    ])
    ..addRow([
      const XlsxCell('Ενεργά φίλτρα', style: XlsxCellStyle.bold),
      XlsxCell(document.activeFilterLabels.join(' · ')),
    ])
    ..addRow(const []);
}
