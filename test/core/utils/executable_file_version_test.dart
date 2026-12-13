// Η έκδοση που είναι γραμμένη μέσα σε ένα εκτελέσιμο των Windows.
//
//   flutter test test/core/utils/executable_file_version_test.dart

import 'dart:io';

import 'package:call_logger/core/utils/executable_file_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('εκτελέσιμο των Windows: επιστρέφει έκδοση «X.Y.Z»', () {
    final version = executableFileVersion(
      '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}'
      r'\System32\notepad.exe',
    );
    expect(version, matches(RegExp(r'^\d+\.\d+\.\d+$')));
  }, skip: !Platform.isWindows);

  test('αρχείο που λείπει: καμία έκδοση, κανένα σφάλμα', () {
    expect(executableFileVersion(r'C:\δεν\υπάρχει\call_logger.exe'), isNull);
  });

  test('αρχείο χωρίς στοιχεία έκδοσης: καμία έκδοση', () async {
    final dir = await Directory.systemTemp.createTemp('exe_version_');
    addTearDown(() => dir.delete(recursive: true));
    final fake = File('${dir.path}${Platform.pathSeparator}fake.exe')
      ..writeAsStringSync('όχι εκτελέσιμο');
    expect(executableFileVersion(fake.path), isNull);
  });
}
