import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/utils/file_path_identity.dart';

import 'backup_location_hints.dart';

/// Προειδοποιήσεις τοποθεσίας προορισμού backup σε σχέση με τη βάση.
class BackupDestinationLocationWarnings {
  BackupDestinationLocationWarnings._();

  /// True αν ο φάκελος προορισμού είναι ο ίδιος με το φάκελο του αρχείου βάσης
  /// ή βρίσκεται **μέσα** σε αυτόν (υποφάκελος).
  static bool colocatedWithDatabase({
    required String databaseFilePath,
    required String destinationDirectory,
  }) {
    // Η κοινή κανονική μορφή διαδρομής: πιάνει πεζά/κεφαλαία, και τις δύο
    // καθέτους, και δικτυακές διαδρομές γραμμένες `//SRV/Share`.
    final dbKey = filePathKey(databaseFilePath);
    final destKey = filePathKey(destinationDirectory);
    if (dbKey.isEmpty || destKey.isEmpty) return false;

    final folderKey = p.dirname(dbKey);
    if (destKey == folderKey) return true;
    final prefix = folderKey.endsWith(p.separator)
        ? folderKey
        : '$folderKey${p.separator}';
    return destKey.startsWith(prefix);
  }

  /// True αν και οι δύο διαδρομές έχουν γράμμα τόμου Windows και είναι ίδιο.
  /// Σε UNC ή μη Windows / χωρίς γράμμα επιστρέφει false.
  static bool sameWindowsVolume({
    required String databasePath,
    required String destinationDirectory,
  }) {
    if (!Platform.isWindows) return false;
    final a = BackupLocationHints.windowsDriveLetterFromPath(databasePath);
    final b = BackupLocationHints.windowsDriveLetterFromPath(
      destinationDirectory,
    );
    if (a == null || b == null) return false;
    return a == b;
  }
}
