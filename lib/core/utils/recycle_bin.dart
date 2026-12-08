import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Μεταφέρει το αρχείο [path] στον **Κάδο Ανακύκλωσης** των Windows.
///
/// Όχι οριστική διαγραφή, επίτηδες: αν ο χρήστης το πάτησε κατά λάθος, το
/// παίρνει πίσω από τον Κάδο. `true` μόνο όταν το αρχείο έφυγε πράγματι από
/// τη θέση του.
///
/// Χωρίς δικό της παράθυρο επιβεβαίωσης ή σφάλματος: την ερώτηση την έχει
/// κάνει ήδη η εφαρμογή, και την αποτυχία τη λέει με δικό της μήνυμα.
Future<bool> moveFileToRecycleBin(String path) async {
  if (!Platform.isWindows) return false;
  final file = File(path);
  if (!file.existsSync()) return false;
  final op = calloc<SHFILEOPSTRUCT>();
  // Η λίστα αρχείων του SHFileOperation τελειώνει με ΔΥΟ μηδενικά: το ένα το
  // βάζει το toPwstr, το άλλο το γράφουμε εμείς.
  final from = '${file.absolute.path}\u0000'.toPwstr(allocator: calloc);
  try {
    op.ref
      ..wFunc = FO_DELETE
      ..pFrom = from
      ..fFlags =
          FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_SILENT | FOF_NOERRORUI;
    final result = SHFileOperation(op);
    return result.value == 0 && !file.existsSync();
  } finally {
    calloc.free(from);
    calloc.free(op);
  }
}
