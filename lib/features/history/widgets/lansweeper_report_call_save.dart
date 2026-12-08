import 'package:flutter/material.dart';

import '../../../core/database/calls_lansweeper_repository.dart';
import '../../../core/services/crash_log_service.dart';
import '../../../core/services/lansweeper_sync_service.dart';
import '../providers/lansweeper_sync_provider.dart';
import 'lansweeper/lansweeper_ai_presenter.dart';
import 'lansweeper/lansweeper_report_item_mapper.dart';
import 'lansweeper_report_dialog.dart';
import '../../../core/utils/user_facing_error_messages.dart';

/// «Αποθήκευση στην κλήση»: τα κείμενα της φόρμας γράφονται πάνω στην κλήση
/// και **τίποτα άλλο δεν συμβαίνει**.
///
/// Η τέταρτη έξοδος της φόρμας, για τις φορές που ο χειριστής θέλει το
/// δουλεμένο κείμενο αλλά όχι αίτημα στο Lansweeper. Οι άλλες τρεις είτε
/// σημαδεύουν την κλήση ως καταχωρημένη (άμεση καταχώρηση, επαναϋποβολή) είτε
/// φεύγουν στον περιηγητή (αντιγραφή & άνοιγμα)· εδώ η κλήση **μένει στην ουρά
/// ως ακαταχώρητη**.
///
/// Συνεργάτης του [LansweeperReportDialogState] (Σύνθεση).
class LansweeperReportCallSave {
  LansweeperReportCallSave(this.host);

  final LansweeperReportDialogState host;

  /// Γιατί δεν μπορεί να γίνει τώρα· `null` σημαίνει «μπορεί».
  ///
  /// Καθαρή λογική, χωρίς εξάρτηση από τον διάλογο: η ίδια απόφαση κρίνει και
  /// το κουμπί και την ίδια την αποθήκευση, ώστε να μη γίνει ποτέ κάτι που το
  /// κουμπί δηλώνει αδύνατο.
  static String? disabledReasonFor({
    required int selectedCount,
    required String notes,
    required String solution,
    required bool hasChanges,
  }) {
    if (selectedCount == 0) {
      return 'Επιλέξτε πρώτα την κλήση στην οποία θα γραφτεί το κείμενο.';
    }
    if (notes.trim().isEmpty && solution.trim().isEmpty) {
      return 'Συμπληρώστε περιγραφή ή λύση — δεν υπάρχει κείμενο να σωθεί.';
    }
    // Χωρίς αυτόν τον όρο το κουμπί δεχόταν κάθε πάτημα και απαντούσε
    // «αποθηκεύτηκε» ενώ δεν είχε αλλάξει τίποτα — και άφηνε κάθε φορά νέα
    // εγγραφή στο ιστορικό της κλήσης για μηδενική δουλειά.
    if (!hasChanges) {
      return 'Το κείμενο είναι ήδη αποθηκευμένο — δεν υπάρχει καμία αλλαγή.';
    }
    return null;
  }

  /// Ο τίτλος που θα κρατήσει η κλήση· `null` όταν δεν αξίζει να κρατηθεί.
  ///
  /// Ο αυτόματος τίτλος υπολογίζεται από **όλες** τις επιλεγμένες κλήσεις, με
  /// τον κανόνα της προσυμπλήρωσης του πεδίου: είναι το μέτρο σύγκρισης για
  /// το «έγραψε ο χρήστης δικό του τίτλο;».
  String? _titleFor(List<ReportCallItem> selected) {
    if (selected.isEmpty) return null;
    return LansweeperSyncService.callTitleToPersist(
      title: host.titleController.text,
      autoTitle: LansweeperSyncService.combinedTicketTitle(
        LansweeperReportItemMapper.titleEntries(selected),
        useStoredTitles: false,
      ),
    );
  }

  /// Υπάρχει έστω μία επιλεγμένη κλήση που θα άλλαζε πραγματικά;
  ///
  /// Αρκεί μία: όταν το ίδιο κείμενο γράφεται σε πολλές κλήσεις μαζί, η μία που
  /// υπολείπεται είναι λόγος να γίνει η εγγραφή.
  bool _hasChanges(List<ReportCallItem> selected) {
    if (selected.isEmpty) return false;
    final issue = host.notesController.text;
    final solution = host.solutionController.text;
    final title = _titleFor(selected);
    return selected.any(
      (item) => CallsLansweeperRepository.wouldChangeTexts(
        problem: issue,
        solution: solution,
        title: title,
        currentIssue: item.call.issue,
        currentSolution: item.call.solution,
        currentTitle: item.call.title,
      ),
    );
  }

  /// Η ίδια απόφαση για τα **τρέχοντα** πεδία της φόρμας.
  String? saveDisabledReason(List<ReportCallItem> selected) =>
      disabledReasonFor(
        selectedCount: selected.length,
        notes: host.notesController.text,
        solution: host.solutionController.text,
        hasChanges: _hasChanges(selected),
      );

  Future<void> saveToCall(List<ReportCallItem> selected) async {
    if (saveDisabledReason(selected) != null) return;

    final callIds = selected
        .map((item) => item.call.id)
        .whereType<int>()
        .toList();
    if (callIds.isEmpty) return;

    final notes = host.notesController.text;
    final solution = host.solutionController.text;

    try {
      await host.ref
          .read(lansweeperSyncProvider.notifier)
          .persistRefinedTexts(
            callIds: callIds,
            problem: notes,
            solution: solution,
            title: _titleFor(selected),
            // Η προέλευση κρίνεται από τα ίδια κείμενα που κρίνει και η
            // αποστολή προς το Lansweeper — ο τίτλος δεν αλλάζει το αν το
            // κείμενο ήρθε από την ΤΝ ή από τα χέρια του χρήστη.
            source: LansweeperAiPresenter.refinedSource(
              aiProblem: host.aiSuggestedNotes,
              aiSolution: host.aiSuggestedSolution,
              problem: notes,
              solution: solution,
            ),
          );
    } catch (e, st) {
      // Ο χρήστης πάτησε το κουμπί και περιμένει απάντηση: η αποτυχία λέγεται
      // στο παράθυρο, όχι μόνο στο ημερολόγιο.
      CrashLogService.instanceOrNull?.logError(e, st, fatal: false);
      if (!host.mounted) return;
      host.showDialogSnackBar(
        SnackBar(
          content: Text(
            'Η αποθήκευση στην κλήση απέτυχε: ${humanizeUserFacingError(e)}',
          ),
        ),
      );
      return;
    }

    if (!host.mounted) return;
    host.showDialogSnackBar(
      SnackBar(
        content: Text(
          callIds.length == 1
              ? 'Το κείμενο αποθηκεύτηκε στην κλήση. Παραμένει ακαταχώρητη '
                    'στο Lansweeper.'
              : 'Το κείμενο αποθηκεύτηκε σε ${callIds.length} κλήσεις. '
                    'Παραμένουν ακαταχώρητες στο Lansweeper.',
        ),
      ),
    );
  }
}
