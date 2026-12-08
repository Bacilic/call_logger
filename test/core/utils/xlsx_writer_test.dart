// Το εργαλείο που γράφει αρχεία Excel: τα φύλλα, τα κείμενα και τα έντονα
// φτάνουν στο αρχείο, και κανένα κείμενο δεν το χαλά.
//
//   flutter test test/core/utils/xlsx_writer_test.dart

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:call_logger/core/utils/xlsx_writer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

/// Το αρχείο ως λεξικό «διαδρομή → XML», όπως θα το διάβαζε το Excel.
Map<String, XmlDocument> _open(List<int> bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  return {
    for (final file in archive.files)
      if (file.isFile)
        file.name: XmlDocument.parse(utf8.decode(file.content as List<int>)),
  };
}

/// Τα κελιά ενός φύλλου: αναφορά («A1») → (κείμενο, αριθμός στυλ).
Map<String, (String, String?)> _cells(XmlDocument sheet) => {
  for (final c in sheet.findAllElements('c'))
    c.getAttribute('r')!: (
      c.findAllElements('t').single.innerText,
      c.getAttribute('s'),
    ),
};

void main() {
  test('τα φύλλα γράφονται με τη σειρά και τα ονόματά τους', () {
    final parts = _open(
      encodeXlsx([XlsxSheet('Σύνοψη'), XlsxSheet('Ανά τμήμα')]),
    );

    final names = parts['xl/workbook.xml']!
        .findAllElements('sheet')
        .map((s) => s.getAttribute('name'))
        .toList();
    expect(names, ['Σύνοψη', 'Ανά τμήμα']);
    expect(parts, contains('xl/worksheets/sheet2.xml'));
  });

  test('ελληνικά, έντονα και τίτλος φτάνουν ακέραια στα κελιά', () {
    final sheet = XlsxSheet('Φύλλο')
      ..addRow([const XlsxCell('Στατιστικά', style: XlsxCellStyle.title)])
      ..addRow(const [])
      ..addRow([
        const XlsxCell('Τμήμα', style: XlsxCellStyle.bold),
        const XlsxCell('Κλήσεις'),
      ]);

    final cells = _cells(
      _open(encodeXlsx([sheet]))['xl/worksheets/sheet1.xml']!,
    );

    expect(cells['A1'], ('Στατιστικά', '2'));
    expect(cells['A3'], ('Τμήμα', '1'));
    expect(cells['B3'], ('Κλήσεις', null));
    expect(cells.keys, isNot(contains('A2')));
  });

  test('οι στήλες ανοίγουν στο πλάτος του μακρύτερου κειμένου τους', () {
    final sheet = XlsxSheet('Φύλλο')
      ..addRow([
        const XlsxCell(
          'Ένας πολύ μακρύς τίτλος που δεν φαρδαίνει τη στήλη',
          style: XlsxCellStyle.title,
        ),
      ])
      ..addRow([const XlsxCell('Α'), const XlsxCell('Συνολικές κλήσεις')])
      ..addRow([const XlsxCell('Β'), XlsxCell('χ' * 200)]);

    final widths = xlsxColumnWidths(sheet);

    expect(widths[0], xlsxMinColumnWidth);
    expect(widths[1], xlsxMaxColumnWidth);

    final cols = _open(encodeXlsx([sheet]))['xl/worksheets/sheet1.xml']!
        .findAllElements('col')
        .map((c) => c.getAttribute('width'))
        .toList();
    expect(cols, ['8.0', '60.0']);
  });

  test('σύμβολα της XML και χαρακτήρες ελέγχου δεν χαλάνε το αρχείο', () {
    final sheet = XlsxSheet('Α & Β')
      ..addRow([const XlsxCell('<Medico> & "PACS"\u0007 τέλος')]);

    final parts = _open(encodeXlsx([sheet]));

    expect(
      parts['xl/workbook.xml']!
          .findAllElements('sheet')
          .single
          .getAttribute('name'),
      'Α & Β',
    );
    expect(
      _cells(parts['xl/worksheets/sheet1.xml']!)['A1']!.$1,
      '<Medico> & "PACS" τέλος',
    );
  });

  test('οι στήλες μετά το Z συνεχίζουν AA, AB…', () {
    expect(xlsxColumnName(0), 'A');
    expect(xlsxColumnName(25), 'Z');
    expect(xlsxColumnName(26), 'AA');
    expect(xlsxColumnName(27), 'AB');
    expect(xlsxColumnName(701), 'ZZ');
    expect(xlsxColumnName(702), 'AAA');
  });
}
