import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/flow_anchor.dart';
import '../../../core/utils/file_picker_initial_directory.dart';
import '../../../core/utils/file_picker_session.dart';
import '../models/database_backup_settings.dart';
import '../providers/database_backup_settings_provider.dart';
import '../services/database_backup_audit.dart';
import '../services/database_backup_service.dart';
import 'broken_backup_dialog.dart';

/// Η κοινή ροή «άλλαξε φάκελο προορισμού και πάρε αντίγραφο τώρα».
///
/// Ζει σε ένα σημείο επειδή τη χρειάζονται **δύο** διάλογοι — η αποτυχία
/// αντιγράφου και ο φάκελος που λείπει — και δύο αντίγραφα της ίδιας ροής θα
/// απέκλιναν με την πρώτη διόρθωση: ο ένας διάλογος θα σημάδευε την κατάσταση
/// σωστά και ο άλλος όχι, ή ο ένας θα έλεγε το σφάλμα και ο άλλος θα σιωπούσε.

/// Επιλογή νέας διαδρομής και **άμεση** εκτέλεση του αντιγράφου.
///
/// Η αποθήκευση χωρίς εκτέλεση θα άφηνε τον χρήστη να αναρωτιέται αν έπιασε·
/// εδώ η απάντηση έρχεται αμέσως, με το αποτέλεσμα στο μήνυμα.
///
/// Το [pick] υπάρχει για τα τεστ — αλλιώς χρησιμοποιείται ο πραγματικός
/// επιλογέας φακέλου των Windows.
Future<void> changeBackupFolderAndRun({
  required BuildContext context,
  required WidgetRef ref,
  Future<String?> Function()? pick,
}) async {
  final picked = (await (pick ?? pickBackupDestinationFolder(ref))())?.trim();
  if (picked == null || picked.isEmpty || !context.mounted) return;

  await ref
      .read(databaseBackupSettingsProvider.notifier)
      .setDestinationDirectory(picked);
  if (!context.mounted) return;
  await runBackupAndReport(context: context, ref: ref, createFolder: true);
}

/// Ο πραγματικός επιλογέας φακέλου, με το ίδιο μοτίβο που χρησιμοποιεί η
/// καρτέλα ρυθμίσεων — ώστε ο επιλογέας να μην ανοίγει δεύτερη φορά όταν ένας
/// είναι ήδη ανοιχτός.
Future<String?> Function() pickBackupDestinationFolder(WidgetRef ref) {
  return () async {
    final current = ref
        .read(databaseBackupSettingsProvider)
        .destinationDirectory;
    final session = await FilePickerSession.run(
      () => FilePicker.getDirectoryPath(
        dialogTitle: 'Φάκελος προορισμού αντιγράφων ασφαλείας',
        initialDirectory: initialDirectoryForFilePicker(current),
      ),
    );
    return session.refocusedExisting ? null : session.value;
  };
}

/// Τρέχει το αντίγραφο, ενημερώνει την κατάσταση και **λέει τι έγινε**.
///
/// Το αντίγραφο κρατά δευτερόλεπτα και ο χρήστης μπορεί να φύγει στο μεταξύ:
/// η καταγραφή του αποτελέσματος και το μήνυμα δεν εξαρτώνται από την οθόνη
/// που το ξεκίνησε ([FlowAnchor]).
Future<void> runBackupAndReport({
  required BuildContext context,
  required WidgetRef ref,
  required bool createFolder,
  BackupAuditTrigger auditTrigger = BackupAuditTrigger.scheduledRetry,
  @visibleForTesting
  Future<DatabaseBackupResult> Function(DatabaseBackupSettings settings)?
  runBackup,
}) async {
  final anchor = FlowAnchor.of(context);
  final settings = anchor.container.read(databaseBackupSettingsProvider);
  final result = runBackup != null
      ? await runBackup(settings)
      : createFolder
      ? await DatabaseBackupFileOperation.runCreatingFolderIfNeeded(
          settings,
          auditTrigger: auditTrigger,
        )
      : await DatabaseBackupFileOperation.run(
          settings,
          auditTrigger: auditTrigger,
        );

  // Τρέχει άλλο αντίγραφο: τίποτα δεν απέτυχε, οπότε ούτε η κατάσταση αλλάζει
  // ούτε το μήνυμα εμφανίζεται ως σφάλμα.
  if (result.wasAlreadyRunning) {
    anchor.showSnackBar(SnackBar(content: Text(result.message!)));
    return;
  }

  await anchor.container
      .read(databaseBackupSettingsProvider.notifier)
      .recordBackupResult(result);

  // Το αρχείο υπάρχει στον δίσκο, απλώς δεν άνοιξε: εδώ υπάρχει χρήστης να
  // αποφασίσει τι θα το κάνει, οπότε παίρνει διάλογο και όχι ένα μήνυμα που
  // φεύγει σε οκτώ δευτερόλεπτα. Αν έφυγε από την οθόνη, ο διάλογος δεν έχει
  // πού να ανοίξει· η αιτία και η θέση του αρχείου φτάνουν ως μήνυμα.
  if (result.isVerifiedBroken) {
    final reason = result.message ?? 'Το αντίγραφο δεν άνοιξε για έλεγχο.';
    if (context.mounted) {
      await showBrokenBackupDialog(
        context: context,
        brokenFilePath: result.brokenArtifactPath!,
        reason: reason,
      );
      return;
    }
    anchor.showSnackBar(
      SnackBar(
        content: Text('$reason\n${result.brokenArtifactPath}'),
        duration: const Duration(seconds: 8),
        backgroundColor: anchor.colorScheme.error,
      ),
    );
    return;
  }

  anchor.showSnackBar(
    SnackBar(
      content: Text(
        result.success
            ? (result.outputPath != null
                  ? 'Το αντίγραφο ολοκληρώθηκε: ${result.outputPath}'
                  : 'Το αντίγραφο ολοκληρώθηκε.')
            // Η αιτία που κατέγραψε η ίδια η αποτυχία — όχι γενικόλογο «απέτυχε».
            : (result.message ?? 'Το αντίγραφο απέτυχε ξανά.'),
      ),
      duration: Duration(seconds: result.success ? 4 : 8),
      backgroundColor: result.success ? null : anchor.colorScheme.error,
    ),
  );
}
