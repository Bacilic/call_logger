// Μετατροπή βάσης από πριν την εφαρμογή 1.0 (έκδοση 84, ή 85 στο σπίτι) στη v1.
//
// Τρέξιμο από τη ρίζα του έργου:
//
//   Πρόβα — γράφει δίπλα ένα «<όνομα>.v1.db» και δεν πειράζει τίποτα άλλο:
//     dart run tool/convert_to_v1.dart "<διαδρομή βάσης>"
//
//   Ημέρα μετάβασης — η v1 παίρνει τη θέση της παλιάς βάσης, και η παλιά
//   μένει δίπλα, ανέγγιχτη, ως «<όνομα>.pre-v1.db»:
//     dart run tool/convert_to_v1.dart "<διαδρομή βάσης>" --replace
//
// Πριν γράψει, δείχνει τους σταθμούς που άνοιξαν τη βάση τις τελευταίες 30
// ημέρες και ζητά επιβεβαίωση. Κάθε σταθμός της λίστας πρέπει να έχει ήδη την
// εφαρμογή 1.0: μια παλαιότερη έκδοση που θα έβρισκε τη v1 θα τη νόμιζε παλιά
// και θα την «αναβάθμιζε».

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'convert_to_v1/legacy_v84_converter.dart';

Future<void> main(List<String> args) async {
  final replace = args.contains('--replace');
  final paths = args.where((a) => !a.startsWith('--')).toList();
  if (paths.length != 1) {
    stderr.writeln(
      'Χρήση: dart run tool/convert_to_v1.dart "<διαδρομή βάσης>" [--replace]',
    );
    exit(64);
  }
  final sourcePath = p.normalize(p.absolute(paths.single));
  if (!File(sourcePath).existsSync()) {
    stderr.writeln('Δεν βρέθηκε η βάση: $sourcePath');
    exit(66);
  }
  if (File('$sourcePath-journal').existsSync() ||
      File('$sourcePath-wal').existsSync()) {
    stderr.writeln(
      'Δίπλα στη βάση υπάρχει αρχείο ημερολογίου (-journal ή -wal): κάποιος '
      'σταθμός γράφει ή έκλεισε απότομα. Κλείσε την εφαρμογή παντού και '
      'άνοιξε/κλείσε μία φορά τη βάση πριν ξαναδοκιμάσεις.',
    );
    exit(75);
  }

  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  final inspection = await inspectLegacyDatabase(factory, sourcePath);
  stdout.writeln('Βάση: $sourcePath');
  stdout.writeln('Έκδοση: ${inspection.userVersion}');
  stdout.writeln('');
  stdout.writeln('Σταθμοί που άνοιξαν τη βάση τις τελευταίες 30 ημέρες:');
  if (inspection.stations.isEmpty) {
    stdout.writeln('  (κανένας)');
  }
  for (final s in inspection.stations) {
    stdout.writeln(
      '  • ${s.station} — έκδοση ${s.appVersion.isEmpty ? '?' : s.appVersion}'
      ', τελευταία φορά ${_dateTime(s.lastSeenAt)}',
    );
  }
  if (inspection.droppedValues.isNotEmpty) {
    stdout.writeln('');
    stdout.writeln('Τιμές που δεν περνούν στη v1 (καταργημένα πεδία):');
    inspection.droppedValues.forEach((column, count) {
      stdout.writeln('  • $column: $count');
    });
  }
  if (!inspection.canConvert) {
    stdout.writeln('');
    stderr.writeln('Η μετατροπή ΔΕΝ μπορεί να γίνει:');
    for (final problem in inspection.problems) {
      stderr.writeln('  ✗ $problem');
    }
    exit(65);
  }

  stdout.writeln('');
  if (replace) {
    stdout.writeln(
      'Η v1 θα πάρει τη θέση της βάσης. Η παλιά θα μείνει δίπλα, ανέγγιχτη.',
    );
    stdout.writeln(
      'Έχουν όλοι οι παραπάνω σταθμοί την εφαρμογή 1.0, και είναι κλειστή '
      'παντού; Γράψε nai για συνέχεια.',
    );
  } else {
    stdout.writeln(
      'Πρόβα: θα γραφτεί ένα νέο αρχείο δίπλα. Γράψε nai για συνέχεια.',
    );
  }
  // Λατινικά επίτηδες: ελληνικοί χαρακτήρες από την κονσόλα των Windows
  // φτάνουν αλλοιωμένοι, ανάλογα με τη σελίδα κωδικών της.
  final answer = stdin.readLineSync()?.trim().toLowerCase() ?? '';
  if (answer != 'nai') {
    stdout.writeln('Ακυρώθηκε — τίποτα δεν γράφτηκε.');
    exit(0);
  }

  final dir = p.dirname(sourcePath);
  final stem = p.basenameWithoutExtension(sourcePath);
  final ext = p.extension(sourcePath);
  final targetPath = replace
      ? p.join(dir, '$stem.v1-tmp$ext')
      : p.join(dir, '$stem.v1$ext');
  final archivePath = p.join(dir, '$stem.pre-v1$ext');
  if (replace && File(archivePath).existsSync()) {
    stderr.writeln('Υπάρχει ήδη το $archivePath — δεν το αντικαθιστώ.');
    exit(73);
  }

  final watch = Stopwatch()..start();
  final result = await convertLegacyDatabase(
    factory,
    sourcePath: sourcePath,
    targetPath: targetPath,
  );
  if (!result.ok) {
    stderr.writeln('Η μετατροπή απέτυχε — η βάση έμεινε όπως ήταν:');
    for (final problem in [...result.inspection.problems, ...result.problems]) {
      stderr.writeln('  ✗ $problem');
    }
    exit(70);
  }

  stdout.writeln('');
  stdout.writeln('Γραμμές ανά πίνακα στη v1 (ίδιες με την παλιά):');
  result.rowCounts.forEach((table, count) {
    if (count > 0) stdout.writeln('  $table: $count');
  });

  if (replace) {
    File(sourcePath).renameSync(archivePath);
    File(targetPath).renameSync(sourcePath);
    stdout.writeln('');
    stdout.writeln('✓ Η βάση είναι πλέον v1: $sourcePath');
    stdout.writeln('  Η παλιά βάση φυλάχτηκε: $archivePath');
  } else {
    stdout.writeln('');
    stdout.writeln('✓ Η πρόβα πέτυχε: $targetPath');
  }
  stdout.writeln(
    '  Χρόνος: ${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)}″',
  );
}

String _dateTime(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}
