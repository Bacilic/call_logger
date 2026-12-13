import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/app_config.dart';
import '../database/backup_destination_hint.dart';
import '../database/database_helper.dart';
import '../database/database_init_result.dart';
import '../database/database_path_pick_flow.dart';
import '../database/database_path_resolution.dart';
import '../database/database_restore_flow.dart';
import '../services/app_restart.dart';
import '../services/crash_log_service.dart';
import '../services/settings_service.dart';
import '../updates/update_manifest.dart';
import '../updates/update_providers.dart';
import '../utils/file_path_identity.dart';
import '../utils/user_facing_error_messages.dart';
import 'compact_tooltip.dart';
import '../../features/database/widgets/database_newer_recovery_dialog.dart';
import '../../features/database/widgets/database_recovery_switch_flows.dart';
import '../../features/database/widgets/schema_upgrade_consent_dialog.dart';
import '../../features/database/widgets/stations_holding_database_panel.dart';
import '../../features/settings/widgets/create_new_database_dialog.dart';
import '../utils/background_task.dart';

/// Οθόνη σφάλματος βάσης / γενικού σφάλματος.
/// Λεπτομερή ελληνικά μηνύματα, επιλέξιμο κείμενο, αντιγραφή πλήρους αναφοράς.
class DatabaseErrorScreen extends ConsumerStatefulWidget {
  const DatabaseErrorScreen({
    super.key,
    required this.result,
    required this.dbPath,
    required this.onRetry,
    @visibleForTesting this.probeAvailableInstallerForTest,
    @visibleForTesting this.startRecoveryForTest,
  });

  final DatabaseInitResult result;
  final String? dbPath;
  final Future<void> Function() onRetry;

  /// Παράκαμψη ελέγχου διαθέσιμου installer (μόνο για τεστ).
  final Future<UpdateManifest?> Function()? probeAvailableInstallerForTest;

  /// Παράκαμψη της αυτόματης διεξόδου (μόνο για τεστ).
  ///
  /// Οι πραγματικές διέξοδοι ανοίγουν διαλόγους και ρωτούν τη βάση· ένα τεστ
  /// που θέλει να δει **ότι ξεκίνησαν** δεν πρέπει να εξαρτάται από αυτά.
  @visibleForTesting
  final void Function(DatabaseInitRecoveryKind kind)? startRecoveryForTest;

  @override
  ConsumerState<DatabaseErrorScreen> createState() =>
      _DatabaseErrorScreenState();
}

class _DatabaseErrorScreenState extends ConsumerState<DatabaseErrorScreen>
    with DatabaseRecoverySwitchFlows<DatabaseErrorScreen> {
  /// Η οθόνη υπάρχει για να ξεμπλοκάρει την εκκίνηση: μόλις η βάση ανοίξει,
  /// το μόνο που χρειάζεται είναι να ξαναδοκιμαστεί η αρχικοποίηση.
  @override
  Future<void> onDatabaseRecovered() => widget.onRetry();

  late final ScrollController _detailsScrollController;
  List<String> _recentExistingPaths = const <String>[];
  UpdateManifest? _availableInstaller;
  LocalDatabaseOffer? _localOffer;

  /// Ποια ενέργεια της οθόνης τρέχει — `null` όσο η οθόνη περιμένει τον χρήστη.
  ///
  /// Το άνοιγμα μιας βάσης κρατά δευτερόλεπτα (μετρημένο 15/10/2026: 3,2 για
  /// την τοπική, με τον διακομιστή σβηστό). Χωρίς ορατή απάντηση στο κλικ ο
  /// χρήστης ξαναπατούσε, και κάθε πάτημα ξεκινούσε από την αρχή το άνοιγμα
  /// ενώ το προηγούμενο ήταν ακόμη στη μέση.
  String? _busyAction;

  bool get _isBusy => _busyAction != null;

  /// Τρέχει μία ενέργεια τη φορά: όσο διαρκεί, το κουμπί της δείχνει πρόοδο
  /// και τα υπόλοιπα κλειδώνουν.
  Future<void> _runExclusive(String id, Future<void> Function() action) async {
    if (_isBusy) return;
    setState(() => _busyAction = id);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  /// Το εικονίδιο ενός κουμπιού: ένδειξη προόδου όσο τρέχει η ενέργειά του.
  Widget _actionIcon(String id, IconData icon) => _busyAction == id
      ? const SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
      : Icon(icon, size: 18);

  /// Εφεδρεία για παλιά αποτελέσματα χωρίς [DatabaseInitResult.recoveryKind].
  bool get _isSchemaMigrationRecoveryMessage {
    if (_shouldOfferRestartFromText) return false;
    if (widget.result.status != DatabaseStatus.applicationError) return false;
    final msg = widget.result.message ?? '';
    if (msg.contains('Προέκυψε πρόβλημα κατά την πρόσβαση ή την ενημέρωση') &&
        msg.contains('SQLite')) {
      return false;
    }
    if (msg.contains('Λείπει ο πίνακας') ||
        msg.contains('Λείπει αναμενόμενος πίνακας') ||
        msg.contains('Λείπει η στήλη') ||
        msg.contains('Λείπει αναμενόμενη στήλη')) {
      return true;
    }
    if (msg.contains('κατεστραμμένη ή βρίσκεται σε παλιά μορφή') ||
        msg.contains('κατεστραμμένη ή σε ασύμβατη μορφή')) {
      return true;
    }
    if (msg.contains('αναβάθμιση της βάσης δεδομένων') ||
        msg.contains('αναβάθμιση του σχήματος της βάσης δεδομένων')) {
      return true;
    }
    // Δεν υπάρχει εφεδρεία που να διαβάζει το ΚΕΙΜΕΝΟ της συμβουλής: κάθε
    // μήνυμα που τη συνοδεύει πιάνεται ήδη παραπάνω, και μια διατύπωση δεν
    // επιτρέπεται να κρατά την ύπαρξη των κουμπιών διεξόδου — αλλάζοντας
    // λέξεις θα τα έσβηνε σιωπηλά.
    return false;
  }

  bool get _shouldOfferRestartFromText {
    final original = widget.result.originalExceptionText?.toLowerCase() ?? '';
    final details = widget.result.details?.toLowerCase() ?? '';
    return original.contains('timed out') ||
        original.contains('timeoutexception') ||
        details.contains('δεν απάντησε έγκαιρα');
  }

  DatabaseInitRecoveryKind get _effectiveRecoveryKind {
    final explicit = widget.result.recoveryKind;
    if (explicit != null) return explicit;

    if (_shouldOfferRestartFromText) {
      return DatabaseInitRecoveryKind.timeout;
    }
    final msg = widget.result.message ?? '';
    if (msg.contains('είναι η βάση δεδομένων της Λάμπας')) {
      return DatabaseInitRecoveryKind.wrongDatabaseLamp;
    }
    if (msg.contains('δεν είναι βάση της Καταγραφής Κλήσεων')) {
      return DatabaseInitRecoveryKind.wrongDatabaseUnknown;
    }
    if (_isSchemaMigrationRecoveryMessage) {
      return DatabaseInitRecoveryKind.corruptedOrMigration;
    }
    if (widget.result.status == DatabaseStatus.accessDenied &&
        (msg.contains('κλειδωμένο') ||
            msg.contains('database is locked') ||
            msg.contains('κοινή χρήση αρχείου'))) {
      return DatabaseInitRecoveryKind.locked;
    }
    if (widget.result.status == DatabaseStatus.corruptedOrInvalid) {
      return DatabaseInitRecoveryKind.corruptedOrMigration;
    }
    return DatabaseInitRecoveryKind.generic;
  }

  /// Λείπει αρχείο της ΕΓΚΑΤΑΣΤΑΣΗΣ (π.χ. `sqlite3.dll`) — όχι της βάσης.
  bool get _isMissingApplicationFile =>
      _effectiveRecoveryKind == DatabaseInitRecoveryKind.missingApplicationFile;

  /// Η κορυφή της οθόνης λέει **τι συνέβη**, και δεν φωνάζει «βλάβη» όταν δεν
  /// υπάρχει βλάβη.
  ///
  /// Το μπλόκο της αναβάθμισης είναι φρουρός που έκανε τη δουλειά του: η βάση
  /// είναι σωστή, τα δεδομένα ακέραια, και η μόνη ενέργεια είναι η αναμονή. Ένα
  /// κόκκινο «Σφάλμα» εκεί στέλνει τον χρήστη να ψάξει βλάβη που δεν υπάρχει —
  /// και, χειρότερα, τον πείθει ότι κάτι χάλασε τη στιγμή που τον προστατεύσαμε.
  /// Η βάση είναι σωστή και τα δεδομένα ακέραια — λείπει μόνο η απόφαση του
  /// χρήστη. Ένα κόκκινο «Σφάλμα» εδώ τον στέλνει να ψάξει βλάβη που δεν
  /// υπάρχει, και τον κάνει να διστάσει μπροστά σε μια απλή συγκατάθεση.
  bool get _isSchemaUpgradeAwaitingConsent =>
      _effectiveRecoveryKind == DatabaseInitRecoveryKind.schemaUpgradeConsent;

  /// Ό,τι αφορά αναβάθμιση σχήματος: φρουρός που έκανε τη δουλειά του, όχι
  /// βλάβη. Κοινή όψη, διαφορετικό κείμενο.
  bool get _isSchemaUpgradeNotice =>
      _isSchemaUpgradeBlocked || _isSchemaUpgradeAwaitingConsent;

  IconData get _headlineIcon {
    if (_isSchemaUpgradeBlocked) return Icons.hourglass_top_rounded;
    if (_isSchemaUpgradeAwaitingConsent) return Icons.upgrade_rounded;
    return Icons.error_outline;
  }

  String get _headlineText {
    if (_isSchemaUpgradeBlocked) return 'Η αναβάθμιση περιμένει';
    if (_isSchemaUpgradeAwaitingConsent) return 'Η βάση θέλει αναβάθμιση';
    return 'Σφάλμα';
  }

  Color _headlineColor(ThemeData theme) => _isSchemaUpgradeNotice
      ? theme.colorScheme.tertiary
      : theme.colorScheme.error;

  /// Η αναβάθμιση σχήματος σταμάτησε επειδή δουλεύουν ακόμη άλλοι σταθμοί.
  bool get _isSchemaUpgradeBlocked =>
      _effectiveRecoveryKind ==
      DatabaseInitRecoveryKind.schemaUpgradeBlockedByOtherStations;

  /// Κάθε σφάλμα προσφέρει ΜΟΝΟ τη δική του διέξοδο: όταν λείπει αρχείο της
  /// εγκατάστασης, η βάση είναι μια χαρά και κάθε ενέργεια πάνω της αποτυγχάνει
  /// — η «Δημιουργία νέας βάσης» θα έσκαγε με το ίδιο ακριβώς σφάλμα.
  ///
  /// Το ίδιο, για αντίστροφο λόγο, όταν η αναβάθμιση μπλοκάρεται από άλλους
  /// σταθμούς: η βάση είναι η σωστή και δεν της λείπει τίποτα. Η μόνη ενέργεια
  /// που βγάζει νόημα είναι η αναμονή, και μια «Δημιουργία νέας βάσης» δίπλα σε
  /// αυτό το μήνυμα είναι πρόσκληση να χαθεί η κοινή βάση για μια άδεια.
  bool get _shouldOfferDatabaseActions =>
      !_isMissingApplicationFile && !_isSchemaUpgradeBlocked;

  /// Η «Επαναδοκιμή» ξαναπροσπαθεί μόνο το άνοιγμα της βάσης· η μηχανή SQLite
  /// φορτώνεται μία φορά στην εκκίνηση, οπότε χωρίς επανεκκίνηση το σφάλμα
  /// επαναλαμβάνεται αυτούσιο.
  bool get _shouldOfferRestart =>
      _effectiveRecoveryKind == DatabaseInitRecoveryKind.timeout ||
      _isMissingApplicationFile;

  /// Η βάση ίσως δεν άνοιξε επειδή την κρατά άλλος σταθμός.
  ///
  /// Τρεις μορφές της ίδιας κατάστασης: η βάση βρέθηκε κλειδωμένη, δεν
  /// απάντησε εγκαίρως, ή ο χρήστης κουράστηκε να περιμένει και πάτησε
  /// ακύρωση — το τελευταίο έζησε ο Διευθυντής επί δύο ώρες στις 26–27/10/2026,
  /// χωρίς η οθόνη να του πει ποιον να αναζητήσει.
  bool get _mayBeHeldByAnotherStation {
    final kind = _effectiveRecoveryKind;
    if (kind == DatabaseInitRecoveryKind.locked ||
        kind == DatabaseInitRecoveryKind.timeout) {
      return true;
    }
    final aborted = const DatabaseOpeningAbortedException().message;
    return (widget.result.message ?? '').contains(aborted) ||
        (widget.result.originalExceptionText ?? '').contains(aborted) ||
        (widget.result.details ?? '').contains(aborted);
  }

  bool get _isFileNotFound =>
      widget.result.status == DatabaseStatus.fileNotFound;

  bool get _isNetworkUnreachable =>
      _effectiveRecoveryKind == DatabaseInitRecoveryKind.networkUnreachable;

  /// Η τοπική βάση προσφέρεται **μόνο αν υπάρχει**.
  ///
  /// Η εφαρμογή δεν δημιουργεί βάση από μόνη της: αν δεν υπάρχει αρχείο εκεί,
  /// το κουμπί θα οδηγούσε κατευθείαν σε δεύτερο σφάλμα.
  bool get _shouldOfferLocalDatabase =>
      _isNetworkUnreachable && (_localOffer?.exists ?? false);

  bool get _shouldOfferLocateDatabase {
    final kind = _effectiveRecoveryKind;
    return kind == DatabaseInitRecoveryKind.wrongDatabaseLamp ||
        kind == DatabaseInitRecoveryKind.wrongDatabaseUnknown ||
        kind == DatabaseInitRecoveryKind.corruptedOrMigration ||
        kind == DatabaseInitRecoveryKind.databaseNewerThanApp;
  }

  bool get _shouldOfferRestoreFromBackup {
    if (_shouldOfferRestart) return false;
    final kind = _effectiveRecoveryKind;
    if (kind == DatabaseInitRecoveryKind.locked ||
        kind == DatabaseInitRecoveryKind.timeout) {
      return false;
    }
    if (_isFileNotFound) return true;
    return kind == DatabaseInitRecoveryKind.wrongDatabaseLamp ||
        kind == DatabaseInitRecoveryKind.wrongDatabaseUnknown ||
        kind == DatabaseInitRecoveryKind.corruptedOrMigration ||
        kind == DatabaseInitRecoveryKind.databaseNewerThanApp;
  }

  String? get _databaseFilePath =>
      (widget.result.path ?? widget.dbPath)?.trim();

  static const Color _solutionPhraseBlue = Color(0xFF1565C0);

  @override
  void initState() {
    super.initState();
    _detailsScrollController = ScrollController();
    // Από εδώ η εφαρμογή δεν ακούει αιτήματα κλεισίματος ως την έξοδο από
    // την οθόνη: ο συνάδελφος πρέπει να το διαβάσει έτσι, όχι «ξεκινά ακόμη».
    CrashLogService.instanceOrNull?.markStoppedAtStartupError(true);
    _loadRecentExistingPaths();
    _startRecoveryForCurrentResult();
  }

  /// Η οθόνη επιβιώνει της αποτυχίας που τη γέννησε.
  ///
  /// Μια επαναδοκιμή μπορεί να φέρει **άλλο** σφάλμα χωρίς η οθόνη να
  /// ξαναχτιστεί: κλειστό δίκτυο → επιλογή τοπικής βάσης → «η βάση θέλει
  /// αναβάθμιση». Όσο οι διέξοδοι ξεκινούσαν μόνο στη γέννηση, το κείμενο
  /// άλλαζε και ο χρήστης έμενε με κόκκινο «Σφάλμα» και κανένα κουμπί.
  @override
  void didUpdateWidget(covariant DatabaseErrorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_recoveryFingerprint(oldWidget.result) ==
        _recoveryFingerprint(widget.result)) {
      return;
    }
    // Ό,τι είχε βρεθεί για το προηγούμενο σφάλμα δεν αφορά το καινούριο.
    _availableInstaller = null;
    _localOffer = null;
    _busyAction = null;
    _loadRecentExistingPaths();
    _startRecoveryForCurrentResult();
  }

  /// Ταυτότητα του σφάλματος — αλλάζει μόνο όταν αλλάζει πραγματικά η αιτία,
  /// ώστε μια ανανέωση του γονέα να μην ξαναπροσφέρει τον ίδιο διάλογο.
  static String _recoveryFingerprint(DatabaseInitResult result) =>
      '${result.recoveryKind}|${result.status}|${result.path}'
      '|${result.technicalCode}|${result.message}';

  void _startRecoveryForCurrentResult() {
    if (_isNetworkUnreachable) {
      runBackgroundTask(_loadLocalDatabaseOffer());
    }
    if (_isMissingApplicationFile) {
      runBackgroundTask(_probeAvailableInstaller());
    }
    final kind = _effectiveRecoveryKind;
    if (kind != DatabaseInitRecoveryKind.schemaUpgradeConsent &&
        kind != DatabaseInitRecoveryKind.databaseNewerThanApp) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final forTest = widget.startRecoveryForTest;
      if (forTest != null) {
        forTest(kind);
        return;
      }
      unawaited(
        kind == DatabaseInitRecoveryKind.schemaUpgradeConsent
            ? _offerSchemaUpgradeConsent()
            : _offerNewerDatabaseRecovery(),
      );
    });
  }

  Future<void> _loadLocalDatabaseOffer() async {
    final offer = await localDatabaseOffer();
    if (!mounted) return;
    setState(() => _localOffer = offer);
  }

  /// Δέχεται την τοπική βάση **μόνο για αυτή τη φορά**.
  ///
  /// Η ρυθμισμένη διαδρομή δεν αλλάζει: στο επόμενο άνοιγμα η εφαρμογή
  /// ξαναδοκιμάζει το δίκτυο και, αν απαντήσει, μπαίνει κανονικά — χωρίς ο
  /// χρήστης να χρειάζεται να θυμηθεί να το γυρίσει πίσω.
  Future<void> _useLocalDatabaseForThisSession() async {
    final unreachable = widget.result.path?.trim();
    final offer = _localOffer;
    if (unreachable == null || unreachable.isEmpty || offer == null) return;
    LocalDatabaseSessionFallback.accept(unreachable, offer.path);
    // Το ημερολόγιο σφαλμάτων ζει δίπλα στη βάση: χωρίς μετακόμιση θα έμενε
    // σιωπηλό για όλη τη συνεδρία, δείχνοντας στον φάκελο που δεν απάντησε.
    await CrashLogService.instanceOrNull?.retargetTo(
      databasePath: offer.path,
      retentionCount: await SettingsService().catalogs
          .getCrashLogRetentionCount(),
    );
    await widget.onRetry();
  }

  static String _formatOfferDate(DateTime moment) {
    final d = moment.day.toString().padLeft(2, '0');
    final m = moment.month.toString().padLeft(2, '0');
    return '$d/$m/${moment.year}';
  }

  Future<void> _probeAvailableInstaller() async {
    final probe =
        widget.probeAvailableInstallerForTest ??
        () => ref.read(updateServiceProvider).probeAvailableInstaller();
    final manifest = await probe();
    if (!mounted) return;
    setState(() => _availableInstaller = manifest);
  }

  Future<void> _offerSchemaUpgradeConsent() async {
    await runSchemaUpgradeConsentRecovery(
      context: context,
      result: widget.result,
      onSuccess: widget.onRetry,
    );
  }

  /// «Επαναδοκιμή»: ξαναρωτά ό,τι μπορεί να έχει αλλάξει από την προηγούμενη
  /// φορά.
  ///
  /// Όταν η βάση είναι από νεότερη έκδοση, το άνοιγμα δίνει **το ίδιο**
  /// σφάλμα — αλλά ο φάκελος ενημερώσεων μπορεί να έχει πια το πακέτο που
  /// τη διαβάζει. Ο διάλογος ανοίγει μόνος του μόνο όταν αλλάζει το σφάλμα,
  /// οπότε εδώ ξανανοίγει ρητά, με νέο έλεγχο του φακέλου. Πεδίο 17/10/2026:
  /// δημοσίευση της 0.63.0 ενώ το POPINIO περίμενε — χωρίς αυτό, η
  /// αναβάθμιση φαινόταν μόνο με επανεκκίνηση της εφαρμογής.
  Future<void> _retry() async {
    final before = _recoveryFingerprint(widget.result);
    await widget.onRetry();
    if (!mounted) return;
    // Διαφορετικό σφάλμα: τη διέξοδό του την ξεκίνησε ήδη η αλλαγή της οθόνης.
    if (_recoveryFingerprint(widget.result) != before) return;
    if (_effectiveRecoveryKind !=
        DatabaseInitRecoveryKind.databaseNewerThanApp) {
      return;
    }
    _startRecoveryForCurrentResult();
  }

  Future<void> _offerNewerDatabaseRecovery() async {
    await runDatabaseNewerRecovery(
      context: context,
      result: widget.result,
      onSuccess: widget.onRetry,
      closeAfterLaunchingNewer: true,
    );
  }

  @override
  void dispose() {
    CrashLogService.instanceOrNull?.markStoppedAtStartupError(false);
    _detailsScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadRecentExistingPaths() async {
    final recent = await SettingsService().getRecentDatabasePaths();
    final current = _databaseFilePath;
    final existing = <String>[];
    for (final raw in recent) {
      final path = raw.trim();
      if (path.isEmpty) continue;
      if (current != null &&
          current.isNotEmpty &&
          pathsReferToSameFile(path, current)) {
        continue;
      }
      // Δικτυακή διαδρομή: μπαίνει ΧΩΡΙΣ έλεγχο, επίτηδες.
      //
      // Ο έλεγχος είναι σύγχρονος (αποφεύγει εκκρεμή timers στα widget tests)
      // και σε νεκρό κοινόχρηστο φάκελο θα πάγωνε την ίδια την οθόνη που
      // υπάρχει για να δώσει διέξοδο. Το να προσφερθεί μια διαδρομή που τελικά
      // δεν απαντά κοστίζει ένα μήνυμα· το πάγωμα κοστίζει την εφαρμογή.
      if (AppConfig.isUncDatabasePath(path)) {
        existing.add(path);
        continue;
      }
      try {
        if (File(path).existsSync()) {
          existing.add(path);
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _recentExistingPaths = existing);
  }

  Future<void> _openSettingsForCreateDatabase() async {
    // Από την οθόνη σφάλματος δεν ανοίγουμε ολόκληρες Ρυθμίσεις.
    // Δείχνουμε μόνο τον διάλογο δημιουργίας νέου αρχείου βάσης και,
    // αν ολοκληρωθεί, δημιουργούμε το αρχείο, ορίζουμε τη διαδρομή
    // και επαναδοκιμάζουμε την αρχικοποίηση.
    final picked = await pickNewDatabaseSavePath(
      initialPathHint: _databaseFilePath,
    );
    if (!mounted) return;
    if (picked == null) {
      return;
    }

    final validationError = validateNewDatabaseSavePath(picked);
    if (validationError != null) {
      await showNewDatabasePathValidationDialog(context, validationError);
      return;
    }

    final norm = picked;

    // Αν υπάρχει ήδη αρχείο στον στόχο, ζητάμε χειροκίνητη παρέμβαση.
    if (await File(norm).exists()) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Υπάρχον αρχείο στον στόχο'),
          content: Text(
            'Στη διαδρομή:\n\n$norm\n\nυπάρχει ήδη αρχείο. '
            'Δεν διαγράφουμε υπάρχοντα αρχεία· μετακινήστε ή μετονομάστε το χειροκίνητα.',
            style: Theme.of(ctx).textTheme.bodyMedium,
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Εντάξει'),
            ),
          ],
        ),
      );
      return;
    }

    // Δημιουργία νέου κενού αρχείου με πλήρες schema.
    try {
      await DatabaseHelper.instance.createNewDatabaseFile(norm);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Αποτυχία δημιουργίας νέας βάσης: ${humanizeUserFacingError(e)}',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }

    // Έλεγχος / αποθήκευση διαδρομής και επανασύνδεση.
    if (!await switchDatabasePath(norm) || !mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Η νέα βάση δημιουργήθηκε και η εφαρμογή επανασυνδέθηκε.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
    await widget.onRetry();
  }

  /// Άμεσο άνοιγμα διαλόγου αρχείου/φακέλου· αποθήκευση διαδρομής μέσω [SettingsService] και επανασύνδεση.
  Future<void> _findDatabaseViaPicker() async {
    final picked = await pickDatabasePathWithSystemPicker();
    if (!mounted) return;
    // Ακύρωση επιλογέα = έγκυρη πράξη· κανένα μήνυμα.
    if (picked == null || picked.path.isEmpty) return;
    if (picked.isBackupArchive) {
      await _restoreFromBackup(preselectedZipPath: picked.path);
      return;
    }
    await _verifyPathAndRetry(picked.path);
  }

  Future<void> _applyRecentDatabasePath(String path) async {
    await _verifyPathAndRetry(path);
  }

  Future<void> _verifyPathAndRetry(String path) async {
    if (!await switchDatabasePath(path) || !mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Η διαδρομή αποθηκεύτηκε. Γίνεται επανασύνδεση…'),
        behavior: SnackBarBehavior.floating,
      ),
    );
    await widget.onRetry();
  }

  Future<void> _restoreFromBackup({String? preselectedZipPath}) async {
    final target = _databaseFilePath;
    final backupFolder = await resolveValidBackupDestinationHint(
      container: ProviderScope.containerOf(context),
      candidateDatabasePaths: <String>[
        ..._recentExistingPaths,
        if (target != null && target.isNotEmpty) target,
      ],
    );
    if (!mounted) return;
    final result = await runRestoreFromBackupZipFlow(
      context: context,
      backupFolderHint: backupFolder,
      currentDatabasePath: (target != null && target.isNotEmpty)
          ? target
          : AppConfig.defaultDbPath,
      preselectedZipPath: preselectedZipPath,
      // Εδώ βρισκόμαστε επειδή η βάση λείπει ή δεν ανοίγει: μια επαναφορά που
      // αφήνει τη βάση απ' έξω δεν θα έλυνε τίποτα.
      allowSkippingDatabase: false,
    );
    if (!mounted || result.cancelled) return;
    if (result.failed) return;
    if (!result.isSuccess) return;

    final toOpen = result.pathToOpen?.trim();
    if (toOpen != null && toOpen.isNotEmpty) {
      await _verifyPathAndRetry(toOpen);
    }
  }

  Widget _buildMissingDatabaseGuidance(ThemeData theme) {
    final baseStyle = theme.textTheme.bodyLarge?.copyWith(
      height: 1.45,
      color: theme.colorScheme.onSurface,
    );
    final boldLabel = baseStyle?.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurface,
    );
    final bluePhrase = baseStyle?.copyWith(
      color: _solutionPhraseBlue,
      fontWeight: FontWeight.w600,
    );

    return SelectableText.rich(
      TextSpan(
        style: baseStyle,
        children: [
          const TextSpan(text: 'Η βάση έχει αλλάξει τοποθεσία. Μπορείτε να '),
          TextSpan(text: 'αναζητήσετε τη βάση', style: bluePhrase),
          const TextSpan(text: ' σας με το κουμπί '),
          TextSpan(text: 'Επιλογή αρχείου βάσης', style: boldLabel),
          const TextSpan(text: ' ή να '),
          TextSpan(text: 'δημιουργήσετε μία νέα βάση', style: bluePhrase),
          const TextSpan(text: ', ΧΩΡΙΣ δεδομένα με το κουμπί '),
          TextSpan(text: 'Δημιουργία νέας βάσης', style: boldLabel),
          const TextSpan(text: '.'),
        ],
      ),
    );
  }

  /// Καθησυχασμός όταν έσπασε η εγκατάσταση, όχι η βάση.
  Widget _buildMissingApplicationFileReassurance(ThemeData theme) {
    final baseStyle = theme.textTheme.bodyLarge?.copyWith(
      height: 1.45,
      color: theme.colorScheme.onSurface,
    );
    final bluePhrase = baseStyle?.copyWith(
      color: _solutionPhraseBlue,
      fontWeight: FontWeight.w600,
    );

    return SelectableText.rich(
      TextSpan(
        style: baseStyle,
        children: [
          TextSpan(text: 'Τα δεδομένα σας είναι ασφαλή', style: bluePhrase),
          const TextSpan(
            text:
                ': η βάση αποθηκεύεται έξω από τον φάκελο της εφαρμογής. '
                'Έσπασε η εγκατάσταση, όχι η βάση — η επανεγκατάσταση '
                'ξαναγράφει μόνο τα αρχεία της εφαρμογής και δεν προκαλεί '
                'καμία απώλεια δεδομένων.',
          ),
        ],
      ),
    );
  }

  Future<void> _repairInstallation() async {
    final manifest = _availableInstaller;
    if (manifest == null) return;
    try {
      final result = await repairInstallationFromPackage(
        ref.read(updateInstallerServiceProvider),
        manifest: manifest,
      );
      if (result.success || !mounted) return;
      final detail = result.failedStep == null
          ? (result.message ?? 'Άγνωστο σφάλμα')
          : 'Στο βήμα «${result.failedStep}»: ${result.message ?? ''}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Η επιδιόρθωση εγκατάστασης απέτυχε. $detail'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Η επιδιόρθωση εγκατάστασης απέτυχε. '
            '${humanizeUserFacingError(e)}',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String get _fallbackShortTitle {
    switch (widget.result.status) {
      case DatabaseStatus.fileNotFound:
        return 'Δεν βρέθηκε βάση δεδομένων.';
      case DatabaseStatus.accessDenied:
        return 'Πρόβλημα πρόσβασης στο αρχείο βάσης.';
      case DatabaseStatus.corruptedOrInvalid:
        return 'Μη έγκυρο ή κατεστραμμένο αρχείο βάσης.';
      case DatabaseStatus.applicationError:
        return 'Σφάλμα εφαρμογής ή υποσυστήματος.';
      case DatabaseStatus.success:
        return widget.result.message ?? 'Η σύνδεση πέτυχε.';
    }
  }

  String get _primaryMessage {
    final m = widget.result.message?.trim();
    if (m != null && m.isNotEmpty) return m;
    return _fallbackShortTitle;
  }

  Future<void> _copyFullReport(BuildContext context) async {
    final text = widget.result.buildClipboardReport(
      dbPathFallback: widget.dbPath,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Αντιγράφηκε πλήρης αναφορά σφάλματος στο πρόχειρο.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Άνοιγμα του Windows Explorer στο προβληματικό αρχείο .db (`/select,`).
  Future<void> _openFolderContainingDatabaseFile() async {
    final full = _databaseFilePath;
    if (full == null || full.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Δεν υπάρχει γνωστή διαδρομή αρχείου βάσης για εμφάνιση φακέλου.',
          ),
        ),
      );
      return;
    }
    if (!Platform.isWindows) {
      try {
        final dir = Directory(full).parent.path;
        await Process.run('explorer', [dir]);
      } catch (_) {}
      return;
    }
    try {
      final normalized = full.replaceAll('/', r'\');
      await Process.run('explorer.exe', ['/select,', normalized]);
    } catch (_) {
      try {
        await Process.run('explorer.exe', [Directory(full).parent.path]);
      } catch (_) {}
    }
  }

  Future<void> _restartApplication(BuildContext context) async {
    try {
      await restartApplication();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Η αυτόματη επανεκκίνηση δεν ήταν δυνατή. Κλείστε και ανοίξτε ξανά την εφαρμογή.',
          ),
        ),
      );
    }
  }

  /// Οι πρόσφατες βάσεις, **χωρίς** εκείνη που ήδη προσφέρει το κουμπί.
  ///
  /// Το ίδιο αρχείο δύο φορές — μια με ημερομηνία και μια με σκέτο όνομα —
  /// μοιάζει με δύο διαφορετικές επιλογές.
  List<String> get _recentPathsToShow {
    final offered = _shouldOfferLocalDatabase ? _localOffer?.path : null;
    if (offered == null) return _recentExistingPaths;
    return _recentExistingPaths
        .where((path) => !pathsReferToSameFile(path, offered))
        .toList();
  }

  Widget _buildRecentDatabasesSection(ThemeData theme) {
    if (!_shouldOfferDatabaseActions) return const SizedBox.shrink();
    final recentPaths = _recentPathsToShow;
    if (recentPaths.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Πρόσφατες έγκυρες βάσεις',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < recentPaths.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: CompactTooltip(
                  message:
                      'Γρήγορη επιστροφή σε προηγούμενη έγκυρη βάση.\n\n'
                      'Πατήστε για να συνδέσετε ξανά αυτό το αρχείο '
                      '(χωρίς να ανοίξετε τον επιλογέα αρχείων).\n\n'
                      'Πλήρης διαδρομή:\n${recentPaths[i]}',
                  waitDuration: const Duration(milliseconds: 350),
                  child: OutlinedButton.icon(
                    onPressed: _isBusy
                        ? null
                        : () => _runExclusive(
                            'recent:${recentPaths[i]}',
                            () => _applyRecentDatabasePath(recentPaths[i]),
                          ),
                    icon: _actionIcon(
                      'recent:${recentPaths[i]}',
                      Icons.history,
                    ),
                    label: Text(
                      p.basename(recentPaths[i]),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _tooltipActionButton({
    required String id,
    required String label,
    required String message,
    required IconData icon,
    required Future<void> Function() onPressed,
    String? busyLabel,
  }) {
    final busy = _busyAction == id;
    return Expanded(
      child: CompactTooltip(
        message: message,
        waitDuration: const Duration(milliseconds: 350),
        child: OutlinedButton.icon(
          onPressed: _isBusy ? null : () => _runExclusive(id, onPressed),
          icon: _actionIcon(id, icon),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          ),
          label: Text(
            busy && busyLabel != null ? busyLabel : label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  Widget _buildPrimaryActionsRow() {
    // Κάθε κουμπί μπαίνει μόνο αν η διέξοδός του έχει νόημα για ΑΥΤΟ το σφάλμα·
    // τα κενά ανάμεσά τους παρεμβάλλονται στο τέλος, ώστε ένα κρυμμένο κουμπί
    // να μην αφήνει πίσω του αδέσποτο διάστημα.
    final repairInstaller = _availableInstaller;
    final localOffer = _localOffer;
    final buttons = <Widget>[
      if (_shouldOfferLocalDatabase && localOffer != null)
        _tooltipActionButton(
          id: 'local',
          busyLabel: 'Άνοιγμα τοπικής βάσης…',
          label:
              'Χρήση τοπικής βάσης '
              '(τελευταία αλλαγή ${_formatOfferDate(localOffer.lastModified!)})',
          message:
              'Ανοίγει την τοπική βάση που βρίσκεται στον φάκελο του '
              'προγράμματος, αντί για τη δικτυακή που δεν απαντά.\n\n'
              'ΠΡΟΣΟΧΗ: δεν είναι κενή βάση — είναι ένα παλιό αρχείο με δικά '
              'του δεδομένα. Ό,τι καταγράψετε εκεί ΔΕΝ θα εμφανιστεί στη '
              'δικτυακή βάση όταν επανέλθει το δίκτυο.\n\n'
              'Διαδρομή: ${localOffer.path}\n'
              'Τελευταία αλλαγή: '
              '${_formatOfferDate(localOffer.lastModified!)}\n\n'
              'Ισχύει μόνο για αυτή τη φορά: η ρύθμιση της βάσης δεν αλλάζει '
              'και το επόμενο άνοιγμα ξαναδοκιμάζει το δίκτυο.',
          icon: Icons.dns_outlined,
          onPressed: _useLocalDatabaseForThisSession,
        ),
      if (_isMissingApplicationFile && repairInstaller != null)
        _tooltipActionButton(
          id: 'repair',
          label: repairInstaller.version.isNotEmpty
              ? 'Επιδιόρθωση εγκατάστασης (${repairInstaller.version})'
              : 'Επιδιόρθωση εγκατάστασης',
          message:
              'Ξαναγράφει τα αρχεία της εφαρμογής από το διαθέσιμο πακέτο '
              'ενημερώσεων'
              '${repairInstaller.version.isNotEmpty ? ' — θα εγκατασταθεί η έκδοση ${repairInstaller.version}' : ''}.\n\n'
              'Δεν αγγίζει τη βάση δεδομένων ούτε τα δεδομένα σας.\n\n'
              'Χρησιμοποιήστε το όταν λείπει αρχείο της εγκατάστασης '
              '(π.χ. sqlite3.dll) και υπάρχει έτοιμος installer στον φάκελο '
              'ενημερώσεων.',
          icon: Icons.system_update_alt,
          onPressed: _repairInstallation,
        ),
      if (_shouldOfferDatabaseActions)
        _tooltipActionButton(
          id: 'pick',
          label: 'Επιλογή αρχείου βάσης',
          message:
              'Ανοίγει το παράθυρο των Windows για να διαλέξετε ένα υπάρχον '
              'αρχείο βάσης (.db).\n\n'
              'Χρησιμοποιήστε το όταν ξέρετε πού βρίσκεται η σωστή βάση '
              '(π.χ. call_logger.db) και θέλετε να τη συνδέσετε στην εφαρμογή.',
          icon: Icons.folder_open_outlined,
          onPressed: _findDatabaseViaPicker,
        ),
      if (_shouldOfferRestoreFromBackup)
        _tooltipActionButton(
          id: 'restore',
          label: 'Επαναφορά από αντίγραφο ασφαλείας',
          message:
              'Ανοίγει επιλογέα για αρχείο .zip αντιγράφου ασφαλείας και '
              'επαναφέρει τη βάση (και σχετικά αρχεία) από αυτό.\n\n'
              'Αν έχετε ορίσει φάκελο αντιγράφων στις ρυθμίσεις και ο '
              'φάκελος υπάρχει, ο επιλογέας ανοίγει εκεί.\n\n'
              'Χρησιμοποιήστε το όταν το τρέχον αρχείο είναι λάθος ή '
              'κατεστραμμένο και έχετε πρόσφατο αντίγραφο ασφαλείας.',
          icon: Icons.settings_backup_restore,
          onPressed: () => _restoreFromBackup(),
        ),
      if (_shouldOfferDatabaseActions)
        _tooltipActionButton(
          id: 'create',
          label: 'Δημιουργία νέας βάσης',
          message:
              'Δημιουργεί ένα ολοκαίνουργιο, κενό αρχείο βάσης (χωρίς παλιά '
              'δεδομένα) και το ορίζει ως ενεργό.\n\n'
              'Χρησιμοποιήστε το μόνο αν θέλετε να ξεκινήσετε από την αρχή. '
              'Τα παλιά δεδομένα δεν μεταφέρονται αυτόματα.',
          icon: Icons.add_circle_outline,
          onPressed: _openSettingsForCreateDatabase,
        ),
      if (_shouldOfferLocateDatabase)
        _tooltipActionButton(
          id: 'locate',
          label: 'Εμφάνιση φακέλου βάσης',
          message:
              'Ανοίγει τον Εξερευνητή αρχείων των Windows στον φάκελο του '
              'τρέχοντος (προβληματικού) αρχείου .db.\n\n'
              'Δεν αλλάζει τη ρύθμιση της εφαρμογής· χρησιμεύει για να '
              'δείτε, μετονομάσετε ή μετακινήσετε χειροκίνητα το αρχείο.',
          icon: Icons.folder_outlined,
          onPressed: _openFolderContainingDatabaseFile,
        ),
    ];

    if (buttons.isEmpty) return const SizedBox.shrink();

    final children = <Widget>[];
    for (var i = 0; i < buttons.length; i++) {
      if (i > 0) children.add(const SizedBox(width: 8));
      children.add(buttons[i]);
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final path = widget.result.path ?? widget.dbPath;
    // Η συμβουλή προς τον χειριστή και τα διαγνωστικά ζουν στο ίδιο πεδίο.
    // Ως τις 14/09/2026 τυπώνονταν μαζί, οπότε μέσα στη συμβουλή φαίνονταν
    // αυτούσιοι οι δείκτες («--- Diagnostics ---») και η ωμή εντολή SQL.
    final split = splitDatabaseDetails(widget.result.details);
    final details = split.advice;
    final diagnostics = split.diagnostics;
    final original = widget.result.originalExceptionText?.trim();
    final stack = widget.result.stackTraceText?.trim();

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(_headlineIcon, size: 56, color: _headlineColor(theme)),
              const SizedBox(height: 16),
              Text(
                _headlineText,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: _headlineColor(theme),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Scrollbar(
                  controller: _detailsScrollController,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _detailsScrollController,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SelectableText(
                          _primaryMessage,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                        if (_isMissingApplicationFile) ...[
                          const SizedBox(height: 18),
                          _buildMissingApplicationFileReassurance(theme),
                        ],
                        if (_isFileNotFound && !_shouldOfferRestart) ...[
                          const SizedBox(height: 18),
                          _buildMissingDatabaseGuidance(theme),
                        ],
                        // Στο μπλόκο της αναβάθμισης η λίστα είναι η απάντηση
                        // στο μόνο ερώτημα του χρήστη — ποιον να κλείσει — και
                        // ζει σε δικό της ζωντανό πλαίσιο: ξαναρωτά τον φάκελο
                        // μόνη της και φέρνει τα κουμπιά του αιτήματος, ώστε να
                        // φαίνεται το πεδίο να αδειάζει χωρίς «Επαναδοκιμή».
                        if (_isSchemaUpgradeBlocked) ...[
                          const SizedBox(height: 16),
                          StationsHoldingDatabasePanel(
                            fileSchemaVersion: parseSchemaMismatchVersions(
                              widget.result,
                            ).fileVersion,
                          ),
                        ] else ...[
                          // Η βάση μπορεί να την κρατά άλλος σταθμός: το
                          // ερώτημα του χρήστη είναι «ποιος», και η απάντηση
                          // μπαίνει πάνω από τις τεχνικές λεπτομέρειες.
                          if (_mayBeHeldByAnotherStation) ...[
                            const SizedBox(height: 16),
                            const StationsHoldingDatabasePanel(
                              lockedDatabase: true,
                            ),
                          ],
                          if (details.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            SelectableText(
                              details,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ],
                        if (diagnostics.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            'Διαγνωστικά',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            diagnostics,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: 'monospace',
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                        if (path != null && path.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            'Διαδρομή',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            path,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: 'monospace',
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                        // Ο «κωδικός» του μπλόκου είναι το «65→66», που το
                        // μήνυμα λέει ήδη με λόγια. Τυπωμένος εδώ διαβάζεται ως
                        // κωδικός βλάβης προς αναφορά — ακριβώς το αντίθετο από
                        // το μήνυμα που θέλουμε να περάσει.
                        if (!_isSchemaUpgradeBlocked &&
                            widget.result.technicalCode != null &&
                            widget.result.technicalCode!.trim().isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            'Κωδικός / αναγνωριστικό',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            widget.result.technicalCode!.trim(),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                        if (original != null && original.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            'Αρχικό μήνυμα σφάλματος (runtime)',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            original,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: 'monospace',
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                        if (stack != null && stack.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            'Stack trace',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            stack,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: 'monospace',
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.25,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              CompactTooltip(
                message: _isSchemaUpgradeBlocked
                    ? 'Αντιγράφει στο πρόχειρο ολόκληρη την τεχνική αναφορά '
                          '(μήνυμα, διαδρομή, εκδόσεις, ανοιχτές '
                          'εφαρμογές).\n\n'
                          'Χρήσιμο αν θέλετε να στείλετε σε συνάδελφο τι '
                          'ακριβώς περιμένει η εφαρμογή.'
                    : 'Αντιγράφει στο πρόχειρο ολόκληρη την τεχνική αναφορά '
                          '(μήνυμα, διαδρομή, runtime σφάλμα, stack '
                          'trace).\n\n'
                          'Χρήσιμο όταν χρειάζεται να στείλετε το πρόβλημα '
                          'για διάγνωση ή υποστήριξη.',
                waitDuration: const Duration(milliseconds: 350),
                child: FilledButton.tonalIcon(
                  onPressed: () => _copyFullReport(context),
                  icon: const Icon(Icons.copy),
                  label: Text(
                    _isSchemaUpgradeBlocked
                        ? 'Αντιγραφή πλήρων στοιχείων'
                        : 'Αντιγραφή πλήρους σφάλματος',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _buildRecentDatabasesSection(theme),
              _buildPrimaryActionsRow(),
              const SizedBox(height: 12),
              CompactTooltip(
                message: _isMissingApplicationFile
                    ? 'Κλείνει την εφαρμογή και την ανοίγει ξανά από την αρχή.\n\n'
                          'Λείπει αρχείο της εγκατάστασης. Η επαναδοκιμή δεν '
                          'βοηθά εδώ: το αρχείο φορτώνεται μία φορά στο ξεκίνημα '
                          'της εφαρμογής.\n\n'
                          'Αν έχετε ήδη επαναφέρει το αρχείο (π.χ. από την '
                          'καραντίνα του antivirus), η επανεκκίνηση θα το βρει.'
                    : _shouldOfferRestart
                    ? 'Κλείνει την εφαρμογή και την ανοίγει ξανά από την αρχή.\n\n'
                          'Χρησιμοποιήστε το όταν η βάση δεν απάντησε εγκαίρως '
                          '(timeout) και μια απλή επαναδοκιμή δεν αρκεί.'
                    : _isSchemaUpgradeBlocked
                    ? 'Ξαναρωτά ποιοι υπολογιστές έχουν τη βάση ανοιχτή.\n\n'
                          'Πατήστε το αφού κλείσουν οι εφαρμογές που '
                          'αναφέρονται πιο πάνω. Η ένδειξη μπορεί να δείχνει '
                          'κάποιον ως ανοιχτό για δύο-τρία λεπτά μετά από '
                          'απότομο κλείσιμο ή πτώση δικτύου — τότε αρκεί να '
                          'ξαναπατήσετε σε λίγο.'
                    : _isNetworkUnreachable
                    ? 'Ξαναδοκιμάζει τη σύνδεση με τη δικτυακή διαδρομή.\n\n'
                          'Χρησιμοποιήστε το αφού αποκατασταθεί το δίκτυο ή '
                          'αφού δώσετε τα διαπιστευτήρια που ζητούν τα Windows '
                          'για τον κοινόχρηστο φάκελο.'
                    : 'Ξαναδοκιμάζει το άνοιγμα της τρέχουσας βάσης χωρίς '
                          'να αλλάξει διαδρομή.\n\n'
                          'Χρήσιμο αν το πρόβλημα ήταν προσωρινό (δίκτυο, '
                          'κλείδωμα που λύθηκε). Αν το αρχείο είναι λάθος, '
                          'επιλέξτε άλλο αρχείο ή πρόσφατη βάση.',
                waitDuration: const Duration(milliseconds: 350),
                child: OutlinedButton.icon(
                  onPressed: _isBusy
                      ? null
                      : () => _runExclusive('retry', () async {
                          if (_shouldOfferRestart) {
                            await _restartApplication(context);
                            return;
                          }
                          await _retry();
                        }),
                  icon: _busyAction == 'retry'
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          _shouldOfferRestart
                              ? Icons.restart_alt
                              : Icons.refresh,
                        ),
                  label: Text(
                    _shouldOfferRestart
                        ? 'Επανεκκίνηση εφαρμογής'
                        : 'Επαναδοκιμή',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
