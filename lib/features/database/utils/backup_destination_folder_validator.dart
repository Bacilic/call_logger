import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'backup_destination_reachability.dart';

/// Γιατί ο φάκελος δεν έχει να προσφέρει αρχείο επαναφοράς — ή ότι έχει.
enum BackupFolderSurveyKind {
  /// Δεν έχει οριστεί φάκελος αντιγράφων.
  folderNotSet,

  /// Ορίστηκε, αλλά δεν είναι προσβάσιμος τώρα (σβήστηκε, ή άφταστο δίκτυο).
  folderUnavailable,

  /// Υπάρχει και διαβάζεται, αλλά δεν έχει κανένα `.zip`.
  noZipFiles,

  /// Υπάρχουν αρχεία προς επαναφορά.
  ok,
}

/// Τι βρέθηκε στον φάκελο αντιγράφων, με τη ματιά της επαναφοράς.
class BackupFolderSurvey {
  const BackupFolderSurvey({
    required this.kind,
    this.totalZipCount = 0,
    this.matchingZipCount = 0,
    this.latestZip,
    this.latestModified,
    this.latestMatchesCurrentBase = false,
  });

  final BackupFolderSurveyKind kind;

  /// Όλα τα `.zip` του φακέλου — όποια βάση κι αν αφορούν.
  final int totalZipCount;

  /// Όσα φέρουν το όνομα της τρέχουσας βάσης. Δεν φιλτράρει τίποτα: μπαίνει
  /// στο μήνυμα, ώστε ο χρήστης να ξέρει ότι τα υπόλοιπα είναι αλλουνού.
  final int matchingZipCount;

  /// Το αρχείο που προτείνεται πρώτο: το πιο πρόσφατο **της τρέχουσας βάσης**
  /// όταν υπάρχει, αλλιώς το πιο πρόσφατο του φακέλου.
  ///
  /// Η προτίμηση δεν κρύβει τα υπόλοιπα — το [totalZipCount] τα δηλώνει όλα —
  /// αλλά απαντά στο σύνηθες: εννέα στις δέκα φορές ο χρήστης θέλει πίσω τη
  /// βάση που δουλεύει.
  final File? latestZip;
  final DateTime? latestModified;

  /// `false` όταν ο φάκελος δεν έχει κανένα αντίγραφο της τρέχουσας βάσης και
  /// το [latestZip] είναι αναγκαστικά αλλουνού.
  final bool latestMatchesCurrentBase;
}

/// Κατάσταση φακέλου προορισμού ως προς ύπαρξη και αρχεία αντιγράφου.
enum BackupDestinationContentKind {
  /// Δεν έχει οριστεί καθόλου φάκελος προορισμού.
  ///
  /// Χωριστό από το [folderMissing] επίτηδες: τα δύο θέλουν εντελώς
  /// διαφορετική αντίδραση από τον χρήστη — στο ένα ψάχνει τι απέγινε ο
  /// φάκελος (αποσυνδεδεμένος δίσκος; διαγραφή;), στο άλλο απλώς ορίζει έναν.
  folderNotSet,
  folderMissing,
  folderEmptyNoFiles,
  folderOk,
}

class BackupDestinationContentResult {
  const BackupDestinationContentResult({
    required this.kind,
    this.matchingBackupFileCount = 0,
    this.latestBackupModified,
    this.dbBaseName = '',
  });

  final BackupDestinationContentKind kind;
  final int matchingBackupFileCount;
  final DateTime? latestBackupModified;

  /// Το όνομα βάσης με το οποίο ταιριάστηκαν τα αρχεία — τα μηνύματα προς τον
  /// χρήστη το αναφέρουν ώστε να είναι σαφές ποια βάση αφορά ο έλεγχος.
  final String dbBaseName;
}

/// Αποτέλεσμα ελέγχου διαδρομής φακέλου αντιγράφων ασφαλείας.
enum BackupDestinationValidationKind {
  ok,
  invalidPath,
  missingDirectory,
  notADirectory,
  accessDenied,
}

class BackupDestinationValidationResult {
  const BackupDestinationValidationResult(this.kind);

  final BackupDestinationValidationKind kind;

  static const BackupDestinationValidationResult ok =
      BackupDestinationValidationResult(BackupDestinationValidationKind.ok);

  String? get errorMessage => switch (kind) {
    BackupDestinationValidationKind.ok => null,
    BackupDestinationValidationKind.invalidPath => 'Δώστε έγκυρη διαδρομή',
    BackupDestinationValidationKind.missingDirectory => 'Ο φάκελος δεν υπάρχει',
    BackupDestinationValidationKind.notADirectory =>
      'Η διαδρομή δεν είναι φάκελος',
    BackupDestinationValidationKind.accessDenied =>
      'Δεν επιτρέπεται η πρόσβαση',
  };
}

/// Έλεγχος διαδρομής προορισμού backup (κενό = χωρίς φάκελο).
class BackupDestinationFolderValidator {
  BackupDestinationFolderValidator._();

  static const _forbiddenCharsWindows = '<>"|?*/';

  /// Κενό μετά το trim → έγκυρο (χωρίς ορισμό φακέλου).
  static Future<BackupDestinationValidationResult> validate(
    String raw, {
    Duration timeout = kBackupDestinationProbeTimeout,
    @visibleForTesting
    BackupDestinationValidationResult Function(String path)? probe,

    /// `false` μόνο σε τεστ οθόνης: το τεχνητό ρολόι τους δεν αφήνει την
    /// ξεχωριστή εργασία να τελειώσει, και ο φάκελος εκεί είναι τοπικός.
    @visibleForTesting bool inBackground = true,
  }) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return BackupDestinationValidationResult.ok;
    }

    if (Platform.isWindows) {
      if (_isWindowsDotRelative(trimmed)) {
        return const BackupDestinationValidationResult(
          BackupDestinationValidationKind.invalidPath,
        );
      }
      for (var i = 0; i < trimmed.length; i++) {
        if (_forbiddenCharsWindows.contains(trimmed[i])) {
          return const BackupDestinationValidationResult(
            BackupDestinationValidationKind.invalidPath,
          );
        }
      }
      if (_hasInvalidWindowsColonUse(trimmed)) {
        return const BackupDestinationValidationResult(
          BackupDestinationValidationKind.invalidPath,
        );
      }
    }

    // Ο έλεγχος αγγίζει τον δίσκο με σύγχρονες κλήσεις, και ο δίσκος μπορεί να
    // είναι δικτύου: μετρημένο 23/11/2026, ο φάκελος σε διακομιστή που χάθηκε
    // άργησε 72″ να απαντήσει. Τρέχει σε ξεχωριστή εργασία με όριο χρόνου,
    // ώστε η οθόνη να μένει ζωντανή· μετά το όριο ο φάκελος «δεν είναι εδώ
    // τώρα» — η ίδια απάντηση με τον άφταστο δίσκο που απαντά αμέσως.
    final check = probe ?? _validateFilesystem;
    if (!inBackground) return check(trimmed);
    try {
      return await Isolate.run(() => check(trimmed)).timeout(timeout);
    } on TimeoutException {
      return const BackupDestinationValidationResult(
        BackupDestinationValidationKind.missingDirectory,
      );
    }
  }

  /// `.\\` ή `./` στην αρχή (Windows) — μη έγκυρη διαδρομή.
  static bool _isWindowsDotRelative(String path) {
    if (path.length < 2) return false;
    if (path.codeUnitAt(0) != 0x2e /* . */ ) return false;
    final s1 = path.codeUnitAt(1);
    return s1 == 0x5c /* \ */ || s1 == 0x2f /* / */;
  }

  /// Επιτρέπεται μόνο `X:` ως δεύτερος χαρακτήρας (γράμμα τόμου).
  static bool _hasInvalidWindowsColonUse(String path) {
    final idx = path.indexOf(':');
    if (idx < 0) return false;
    if (idx != 1) return true;
    final c0 = path.codeUnitAt(0);
    final isLetter = (c0 >= 0x41 && c0 <= 0x5a) || (c0 >= 0x61 && c0 <= 0x7a);
    if (!isLetter) return true;
    return path.indexOf(':', 2) >= 0;
  }

  static BackupDestinationValidationResult _validateFilesystem(String path) {
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
      return const BackupDestinationValidationResult(
        BackupDestinationValidationKind.invalidPath,
      );
    }

    Directory dir;
    try {
      dir = Directory(path);
    } catch (_) {
      return const BackupDestinationValidationResult(
        BackupDestinationValidationKind.invalidPath,
      );
    }

    // Ο έλεγχος ΕΙΔΟΥΣ προηγείται της ύπαρξης, και δεν είναι λεπτομέρεια:
    // το `Directory.existsSync()` απαντά `false` και όταν στη διαδρομή κάθεται
    // **αρχείο**. Με την ανάποδη σειρά η απάντηση ήταν «λείπει ο φάκελος», ο
    // καλών πρόσφερε «να τον δημιουργήσω;», και η δημιουργία αποτύγχανε πάνω
    // στο αρχείο του χρήστη. Το `notADirectory` ήταν νεκρός κώδικας.
    //
    // Σιωπηλό σε αποτυχία: σε άφταστη διαδρομή δικτύου το `typeSync` πετάει
    // όπως και το `existsSync`, και η ταξινόμηση ανήκει στον έλεγχο από κάτω —
    // εδώ μιλάμε μόνο όταν είμαστε σίγουροι ότι βλέπουμε αρχείο.
    try {
      if (FileSystemEntity.typeSync(path, followLinks: true) ==
          FileSystemEntityType.file) {
        return const BackupDestinationValidationResult(
          BackupDestinationValidationKind.notADirectory,
        );
      }
    } on FileSystemException {
      // Δεν απαντήθηκε το είδος — ο έλεγχος ύπαρξης ξέρει τι να πει.
    }

    bool exists;
    try {
      exists = dir.existsSync();
    } on FileSystemException {
      // Άφταστη διαδρομή (π.χ. UNC εκτός δικτύου, OS error 53): στα Windows το
      // existsSync ΠΕΤΑΕΙ αντί να απαντήσει false. Για τον χρήστη η κατάσταση
      // είναι μία — «ο φάκελος δεν υπάρχει τώρα».
      return const BackupDestinationValidationResult(
        BackupDestinationValidationKind.missingDirectory,
      );
    }
    if (!exists) {
      return const BackupDestinationValidationResult(
        BackupDestinationValidationKind.missingDirectory,
      );
    }

    try {
      final type = FileSystemEntity.typeSync(path, followLinks: true);
      if (type == FileSystemEntityType.file) {
        return const BackupDestinationValidationResult(
          BackupDestinationValidationKind.notADirectory,
        );
      }
      if (type != FileSystemEntityType.directory) {
        return const BackupDestinationValidationResult(
          BackupDestinationValidationKind.invalidPath,
        );
      }
    } on FileSystemException {
      return const BackupDestinationValidationResult(
        BackupDestinationValidationKind.invalidPath,
      );
    }

    if (!_probeWriteAccess(dir)) {
      return const BackupDestinationValidationResult(
        BackupDestinationValidationKind.accessDenied,
      );
    }

    return BackupDestinationValidationResult.ok;
  }

  /// Έλεγχος ύπαρξης φακέλου και αρχείων αντιγράφου (μορφή ονομασίας backup).
  static Future<BackupDestinationContentResult> inspectDestinationContent({
    required String destinationDirectory,
    required String dbBaseName,
  }) async {
    final dest = destinationDirectory.trim();
    if (dest.isEmpty) {
      return const BackupDestinationContentResult(
        kind: BackupDestinationContentKind.folderNotSet,
      );
    }

    // Ολόκληρη η προσπέλαση υπό προστασία: σε άφταστη διαδρομή δικτύου το
    // exists() ΠΕΤΑΕΙ (δεν απαντά false), και το list() μπορεί να κοπεί στη
    // μέση αν το δίκτυο χαθεί κατά την απαρίθμηση. Και στις δύο περιπτώσεις η
    // απάντηση προς τους καλούντες είναι μία: ο φάκελος δεν είναι διαθέσιμος.
    var count = 0;
    DateTime? newest;
    try {
      final dir = Directory(dest);
      if (!await dir.exists()) {
        return BackupDestinationContentResult(
          kind: BackupDestinationContentKind.folderMissing,
          dbBaseName: dbBaseName,
        );
      }

      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!isBackupArtifactFileName(name, dbBaseName)) continue;
        count++;
        try {
          final modified = await entity.lastModified();
          if (newest == null || modified.isAfter(newest)) {
            newest = modified;
          }
        } catch (_) {}
      }
    } on FileSystemException {
      return BackupDestinationContentResult(
        kind: BackupDestinationContentKind.folderMissing,
        dbBaseName: dbBaseName,
      );
    }

    if (count == 0) {
      return BackupDestinationContentResult(
        kind: BackupDestinationContentKind.folderEmptyNoFiles,
        dbBaseName: dbBaseName,
      );
    }
    return BackupDestinationContentResult(
      kind: BackupDestinationContentKind.folderOk,
      matchingBackupFileCount: count,
      latestBackupModified: newest,
      dbBaseName: dbBaseName,
    );
  }

  /// Απογραφή ΟΛΩΝ των `.zip` του φακέλου — για την ερώτηση «τι μπορώ να
  /// επαναφέρω;».
  ///
  /// Διαφέρει σκόπιμα από την [inspectDestinationContent], που απαντά στην
  /// ερώτηση «παίρνονται αντίγραφα της βάσης που δουλεύω τώρα;» και γι' αυτό
  /// μετρά μόνο όσα φέρουν το όνομά της. Η επαναφορά δεν φιλτράρει με το
  /// όνομα: ένα αντίγραφο άλλης βάσης είναι εξίσου επαναφέρσιμο, και το
  /// κρύψιμό του θα έκρυβε δεδομένα που ο χρήστης θέλει πίσω.
  static Future<BackupFolderSurvey> surveyRestorableZips({
    required String destinationDirectory,
    required String dbBaseName,
  }) async {
    final dest = destinationDirectory.trim();
    if (dest.isEmpty) {
      return const BackupFolderSurvey(
        kind: BackupFolderSurveyKind.folderNotSet,
      );
    }

    var total = 0;
    var matching = 0;
    File? latestAny;
    DateTime? newestAny;
    File? latestMine;
    DateTime? newestMine;
    try {
      final dir = Directory(dest);
      if (!await dir.exists()) {
        return const BackupFolderSurvey(
          kind: BackupFolderSurveyKind.folderUnavailable,
        );
      }

      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!name.toLowerCase().endsWith('.zip')) continue;
        total++;
        final matchesBase = isBackupArtifactFileName(name, dbBaseName);
        if (matchesBase) matching++;
        try {
          final modified = await entity.lastModified();
          if (newestAny == null || modified.isAfter(newestAny)) {
            newestAny = modified;
            latestAny = entity;
          }
          if (matchesBase &&
              (newestMine == null || modified.isAfter(newestMine))) {
            newestMine = modified;
            latestMine = entity;
          }
        } catch (_) {}
      }
    } on FileSystemException {
      return const BackupFolderSurvey(
        kind: BackupFolderSurveyKind.folderUnavailable,
      );
    }

    if (total == 0) {
      return const BackupFolderSurvey(kind: BackupFolderSurveyKind.noZipFiles);
    }
    return BackupFolderSurvey(
      kind: BackupFolderSurveyKind.ok,
      totalZipCount: total,
      matchingZipCount: matching,
      latestZip: latestMine ?? latestAny,
      latestModified: newestMine ?? newestAny,
      latestMatchesCurrentBase: latestMine != null,
    );
  }

  /// Ταιριάζει με τα πρότυπα ονομασίας [DatabaseBackupService].
  static bool isBackupArtifactFileName(String fileName, String dbBaseName) {
    final base = dbBaseName.trim();
    if (base.isEmpty) return false;
    final escapedBase = RegExp.escape(base);
    final dateFirst = RegExp(
      r'^(\d{4}-\d{2}-\d{2}_\d{2}-\d{2})_' + escapedBase + r'\.(db|zip)$',
    );
    final baseFirst = RegExp(
      r'^' + escapedBase + r'_(\d{4}-\d{2}-\d{2}_\d{2}-\d{2})\.(db|zip)$',
    );
    return dateFirst.hasMatch(fileName) || baseFirst.hasMatch(fileName);
  }

  static bool _probeWriteAccess(Directory dir) {
    final name =
        '.call_logger_write_probe_${DateTime.now().microsecondsSinceEpoch}.tmp';
    final file = File(p.join(dir.path, name));
    try {
      file.writeAsStringSync('1', flush: true);
      return true;
    } on FileSystemException {
      return false;
    } catch (_) {
      return false;
    } finally {
      try {
        if (file.existsSync()) {
          file.deleteSync();
        }
      } catch (_) {}
    }
  }
}
