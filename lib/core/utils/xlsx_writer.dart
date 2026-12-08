/// Γράφει απλό αρχείο Excel (`.xlsx`): φύλλα με γραμμές κειμένου, με κελιά
/// απλά, έντονα ή τίτλου.
///
/// Ένα `.xlsx` είναι αρχείο ZIP με λίγα κείμενα XML μέσα. Η εφαρμογή χρειάζεται
/// μόνο πίνακες κειμένου, οπότε δεν κουβαλά βιβλιοθήκη Excel: μια τέτοια
/// κρατούσε πίσω τις εκδόσεις άλλων πακέτων.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:characters/characters.dart';

/// Η εμφάνιση ενός κελιού.
enum XlsxCellStyle {
  normal,

  /// Έντονα γράμματα — επικεφαλίδες και ετικέτες.
  bold,

  /// Έντονα, μεγαλύτερα γράμματα — ο τίτλος του εγγράφου.
  title,
}

/// Ένα κελί κειμένου.
class XlsxCell {
  const XlsxCell(this.text, {this.style = XlsxCellStyle.normal});

  final String text;
  final XlsxCellStyle style;
}

/// Ένα φύλλο: όνομα και γραμμές. Κενή γραμμή = άδεια σειρά στο φύλλο.
class XlsxSheet {
  XlsxSheet(this.name);

  final String name;
  final List<List<XlsxCell>> rows = [];

  void addRow(List<XlsxCell> cells) => rows.add(cells);
}

/// Τα bytes ενός `.xlsx` με τα [sheets], με τη σειρά τους.
///
/// Τα ονόματα φύλλων πρέπει να είναι ήδη έγκυρα για το Excel (μοναδικά, ως 31
/// χαρακτήρες, χωρίς `\ / * ? : [ ]`): αυτό το εργαλείο δεν τα αλλάζει, για να
/// μη βρεθεί ο καλών με φύλλο που δεν ονόμασε.
Uint8List encodeXlsx(List<XlsxSheet> sheets) {
  if (sheets.isEmpty) {
    throw ArgumentError.value(
      sheets,
      'sheets',
      'Χρειάζεται τουλάχιστον ένα φύλλο.',
    );
  }
  final archive = Archive();
  void add(String path, String xml) {
    final bytes = utf8.encode(xml);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  add('[Content_Types].xml', _contentTypes(sheets.length));
  add('_rels/.rels', _rootRels);
  add('xl/workbook.xml', _workbook(sheets));
  add('xl/_rels/workbook.xml.rels', _workbookRels(sheets.length));
  add('xl/styles.xml', _styles);
  for (var i = 0; i < sheets.length; i++) {
    add('xl/worksheets/sheet${i + 1}.xml', _worksheet(sheets[i]));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// Η στήλη του Excel για τη θέση [index] (από 0): 0 → A, 25 → Z, 26 → AA.
String xlsxColumnName(int index) {
  var n = index + 1;
  var name = '';
  while (n > 0) {
    name = String.fromCharCode(65 + (n - 1) % 26) + name;
    n = (n - 1) ~/ 26;
  }
  return name;
}

const _xmlHeader = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
const _mainNs = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _relNs =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

/// Κείμενο ασφαλές μέσα σε XML. Οι χαρακτήρες ελέγχου που απαγορεύει η XML
/// (εκτός από tab και αλλαγή γραμμής) φεύγουν: αλλιώς το Excel ζητά
/// «επιδιόρθωση» του αρχείου.
String _escape(String text) {
  final out = StringBuffer();
  for (final rune in text.runes) {
    switch (rune) {
      case 0x26:
        out.write('&amp;');
      case 0x3C:
        out.write('&lt;');
      case 0x3E:
        out.write('&gt;');
      case 0x22:
        out.write('&quot;');
      case 0x09 || 0x0A || 0x0D:
        out.writeCharCode(rune);
      default:
        if (rune < 0x20 || rune == 0xFFFE || rune == 0xFFFF) continue;
        out.writeCharCode(rune);
    }
  }
  return out.toString();
}

String _contentTypes(int sheetCount) {
  final b = StringBuffer(_xmlHeader)
    ..write(
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" '
      'ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>',
    );
  for (var i = 1; i <= sheetCount; i++) {
    b.write(
      '<Override PartName="/xl/worksheets/sheet$i.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
    );
  }
  b.write('</Types>');
  return b.toString();
}

const _rootRels =
    '$_xmlHeader<Relationships '
    'xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" '
    'Type="$_relNs/officeDocument" Target="xl/workbook.xml"/>'
    '</Relationships>';

String _workbook(List<XlsxSheet> sheets) {
  final b = StringBuffer(_xmlHeader)
    ..write('<workbook xmlns="$_mainNs" xmlns:r="$_relNs"><sheets>');
  for (var i = 0; i < sheets.length; i++) {
    b.write(
      '<sheet name="${_escape(sheets[i].name)}" sheetId="${i + 1}" '
      'r:id="rId${i + 1}"/>',
    );
  }
  b.write('</sheets></workbook>');
  return b.toString();
}

String _workbookRels(int sheetCount) {
  final b = StringBuffer(_xmlHeader)
    ..write(
      '<Relationships '
      'xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    );
  for (var i = 1; i <= sheetCount; i++) {
    b.write(
      '<Relationship Id="rId$i" Type="$_relNs/worksheet" '
      'Target="worksheets/sheet$i.xml"/>',
    );
  }
  b.write(
    '<Relationship Id="rId${sheetCount + 1}" Type="$_relNs/styles" '
    'Target="styles.xml"/>'
    '</Relationships>',
  );
  return b.toString();
}

/// Τρεις γραμματοσειρές, μία ανά [XlsxCellStyle], με τη σειρά του enum: η θέση
/// του στυλ στο `cellXfs` είναι το `index` του.
const _styles =
    '$_xmlHeader<styleSheet xmlns="$_mainNs">'
    '<fonts count="3">'
    '<font><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="14"/><name val="Calibri"/><family val="2"/></font>'
    '</fonts>'
    '<fills count="2"><fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill></fills>'
    '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/>'
    '</border></borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" '
    'borderId="0"/></cellStyleXfs>'
    '<cellXfs count="3">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" '
    'applyFont="1"/>'
    '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" '
    'applyFont="1"/>'
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/>'
    '</cellStyles>'
    '</styleSheet>';

/// Το πλάτος κάθε στήλης, σε χαρακτήρες: όσο το μακρύτερο κείμενό της, ώστε να
/// μη χρειάζεται ο αναγνώστης να φαρδύνει στήλες με το χέρι.
///
/// Ο τίτλος δεν μετρά: είναι μόνος στη γραμμή του και απλώνεται στα διπλανά
/// κενά κελιά, ενώ αν μετρούσε θα φάρδαινε άσκοπα την πρώτη στήλη. Τα έντονα
/// πιάνουν λίγο περισσότερο χώρο. Ένα πολύ μακρύ κείμενο σταματά στο
/// [xlsxMaxColumnWidth], για να μην πετάξει τις επόμενες στήλες εκτός οθόνης.
List<double> xlsxColumnWidths(XlsxSheet sheet) {
  final widths = <double>[];
  for (final row in sheet.rows) {
    for (var c = 0; c < row.length; c++) {
      final cell = row[c];
      if (cell.style == XlsxCellStyle.title) continue;
      final longestLine = cell.text
          .split('\n')
          .map((line) => line.characters.length)
          .fold(0, (a, b) => a > b ? a : b);
      final factor = cell.style == XlsxCellStyle.bold ? 1.1 : 1.0;
      final width = (longestLine * factor + 2).clamp(
        xlsxMinColumnWidth,
        xlsxMaxColumnWidth,
      );
      while (widths.length <= c) {
        widths.add(xlsxMinColumnWidth);
      }
      if (width > widths[c]) widths[c] = width;
    }
  }
  return widths;
}

/// Το στενότερο και το φαρδύτερο πλάτος στήλης, σε χαρακτήρες.
const double xlsxMinColumnWidth = 8;
const double xlsxMaxColumnWidth = 60;

String _worksheet(XlsxSheet sheet) {
  final b = StringBuffer(_xmlHeader)..write('<worksheet xmlns="$_mainNs">');
  final widths = xlsxColumnWidths(sheet);
  if (widths.isNotEmpty) {
    b.write('<cols>');
    for (var c = 0; c < widths.length; c++) {
      b.write(
        '<col min="${c + 1}" max="${c + 1}" '
        'width="${widths[c].toStringAsFixed(1)}" customWidth="1"/>',
      );
    }
    b.write('</cols>');
  }
  b.write('<sheetData>');
  for (var r = 0; r < sheet.rows.length; r++) {
    final row = sheet.rows[r];
    final rowNumber = r + 1;
    if (row.isEmpty) {
      b.write('<row r="$rowNumber"/>');
      continue;
    }
    b.write('<row r="$rowNumber">');
    for (var c = 0; c < row.length; c++) {
      final cell = row[c];
      final style = cell.style.index == 0 ? '' : ' s="${cell.style.index}"';
      b.write(
        '<c r="${xlsxColumnName(c)}$rowNumber" t="inlineStr"$style>'
        '<is><t xml:space="preserve">${_escape(cell.text)}</t></is></c>',
      );
    }
    b.write('</row>');
  }
  b.write('</sheetData></worksheet>');
  return b.toString();
}
