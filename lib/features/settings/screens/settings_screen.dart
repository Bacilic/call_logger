import 'dart:async';
import 'dart:io' show Directory, Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/app_permission.dart';
import '../../../core/models/calls_screen_cards_visibility.dart';
import '../../../core/models/quick_call_fab_places.dart';
import '../../../core/models/window_placement_mode.dart';
import '../../../core/config/app_config.dart';
import '../../../core/database/database_busy_timeout.dart';
import '../../../core/providers/flow_anchor.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/providers/settings_route_intent_provider.dart';
import '../../../core/services/crash_log_service.dart';
import '../../../core/services/permission_service.dart';
import '../../../core/services/shutdown_trace_incident.dart';
import '../../../core/services/station_name.dart';
import '../../../core/widgets/info_hint_icon.dart';
import '../../../core/widgets/quick_call_fab.dart';
import '../../../core/providers/core_lexicon_provider.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/widgets/save_on_focus_loss.dart';
import '../../../core/services/spell_check_activation.dart';
import '../../database/services/database_maintenance_service.dart';
import '../../diagnostics/diagnostics_export_flow.dart';
import '../../calls/provider/remote_paths_provider.dart';
import '../widgets/create_new_database_dialog.dart';
import '../widgets/quick_call_fab_places_dialog.dart';
import '../widgets/shutdown_incident_dialog.dart';
import '../widgets/shutdown_incident_notice.dart';
import '../widgets/start_from_beginning_flow.dart';
import '../widgets/update_folder_setting_field.dart';

/// Η επεξήγηση (i) της ενότητας «Αναμονή βάσης δεδομένων».
const String _databaseWaitExplanation =
    'Όταν η εφαρμογή ανοίγει τη βάση δεδομένων και τη βρίσκει πιασμένη '
    '(π.χ. την κρατά συνάδελφος που αποθηκεύει εκείνη τη στιγμή), περιμένει '
    'να ελευθερωθεί αντί να τα παρατήσει.\n'
    'Αναμονή: πόσα δευτερόλεπτα περιμένει σε κάθε προσπάθεια.\n'
    'Προσπάθειες: πόσες φορές ξαναδοκιμάζει πριν δείξει μήνυμα σφάλματος.\n'
    'Μεγαλύτερες τιμές βοηθούν σε αργό δίκτυο ή όταν πολλοί σταθμοί δουλεύουν '
    'μαζί· μικρότερες δείχνουν νωρίτερα το σφάλμα όταν η βάση πραγματικά δεν '
    'απαντά.';

/// Οθόνη ρυθμίσεων: γενικές επιλογές εφαρμογής (η διαδρομή βάσης είναι στον περιηγητή βάσης).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({
    super.key,
    this.openCreateDatabaseOnStart = false,
    this.onAfterDatabaseChanged,
    this.updateFolderSetting,
    this.initialSection,
  });

  /// Μετά το πρώτο frame ανοίγει ο διάλογος δημιουργίας νέου αρχείου βάσης.
  final bool openCreateDatabaseOnStart;

  /// Μετά από νέα βάση / επανασύνδεση (ίδιο hook με `MainShell.onDatabaseReopened`).
  final Future<void> Function()? onAfterDatabaseChanged;

  /// Προαιρετικό πεδίο φακέλου ενημερώσεων (τεστ / έγχυση).
  final Widget? updateFolderSetting;

  /// Ενότητα που φέρνει μπροστά της τον χρήστη μόλις ανοίξει η οθόνη —
  /// όταν έρχεται από αλλού για συγκεκριμένη ρύθμιση.
  final SettingsSection? initialSection;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final SettingsService _settings = SettingsService();
  final TextEditingController _crashLogRetentionController =
      TextEditingController();
  final FocusNode _crashLogRetentionFocus = FocusNode();

  bool _isLoadingSettings = true;
  bool _showActiveTimer = true;
  bool _showEmptyRemoteLaunchers = true;
  bool _confirmLinkOpen = true;
  bool _enableSpellCheck = true;
  bool _showDatabaseNav = true;
  bool _showLampNav = true;
  bool _showDictionaryNav = true;
  bool _showKnowledgeNav = true;
  QuickCallFabPlaces _quickCallFabPlaces = QuickCallFabPlaces.all;
  bool _spellCheckFlashHighlight = false;
  bool _spellCheckFlashPlaying = false;
  int _databaseOpenTimeoutSeconds = AppConfig.databaseOpenTimeoutSeconds;
  int _databaseOpenMaxAttempts = AppConfig.databaseOpenMaxAttempts;
  CallsScreenCardsVisibility _callsCardsVisibility =
      CallsScreenCardsVisibility.defaults;
  WindowPlacementMode _windowPlacementMode = WindowPlacementMode.alwaysCenter;
  int _crashLogRetentionCount = SettingsService.defaultCrashLogRetentionCount;
  String _logsDirectoryPath = '';
  String _databasePath = '';

  /// Η ενότητα «Ενημερώσεις», ώστε να μπορεί να κυλήσει μπροστά.
  final GlobalKey _updatesSectionKey = GlobalKey();

  /// Σύντομος τονισμός της ενότητας στην οποία ήρθε ο χρήστης: χωρίς αυτόν, η
  /// κύλιση σε μακριά σελίδα δεν λέει ποια από τις ρυθμίσεις είναι το θέμα.
  bool _highlightInitialSection = false;
  Timer? _highlightTimer;

  /// Το τελευταίο προβληματικό κλείσιμο, αν υπάρχει· `null` = όλα καθαρά.
  ShutdownTraceIncident? _shutdownIncident;
  bool _showUpdateOnStartup = true;

  @override
  void initState() {
    super.initState();
    _loadGeneralSettings();
    if (widget.initialSection != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _revealInitialSection(),
      );
    }
    if (widget.openCreateDatabaseOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await CreateNewDatabaseFlow.run(
          context,
          ref,
          onDatabaseReopened: widget.onAfterDatabaseChanged,
          onReloadSettingsState: () async {},
        );
      });
    }
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _crashLogRetentionController.dispose();
    _crashLogRetentionFocus.dispose();
    super.dispose();
  }

  /// Κυλά στην ενότητα-στόχο και την τονίζει για λίγο.
  Future<void> _revealInitialSection() async {
    final target = switch (widget.initialSection) {
      SettingsSection.updates => _updatesSectionKey.currentContext,
      null => null,
    };
    if (target == null || !mounted) return;
    await Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      alignment: 0.1,
    );
    if (!mounted) return;
    setState(() => _highlightInitialSection = true);
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _highlightInitialSection = false);
    });
  }

  Future<void> _loadGeneralSettings() async {
    setState(() {
      _isLoadingSettings = true;
    });
    try {
      final showActiveTimer = await _settings.windowUi.getShowActiveTimer();
      final showEmptyRemoteLaunchers = await _settings.remoteLansweeper
          .getCallsShowEmptyRemoteLaunchers();
      final confirmLinkOpen = await _settings.windowUi.getConfirmLinkOpen();
      final enableSpellCheck = await _settings.windowUi.getEnableSpellCheck();
      final showDatabaseNav = await _settings.windowUi.getShowDatabaseNav();
      final showLampNav = await _settings.windowUi.getShowLampNav();
      final showDictionaryNav = await _settings.windowUi.getShowDictionaryNav();
      final showKnowledgeNav = await _settings.windowUi.getShowKnowledgeNav();
      final quickCallFabPlaces = await _settings.windowUi
          .getQuickCallFabPlaces();
      final dbOpenTimeout = await _settings.catalogs
          .getDatabaseOpenTimeoutSeconds();
      final dbOpenMaxAttempts = await _settings.catalogs
          .getDatabaseOpenMaxAttempts();
      final callsCardsVisibility = await _settings.windowUi
          .getCallsScreenCardsVisibility();
      final windowPlacementMode = Platform.isWindows
          ? await _settings.windowUi.getWindowPlacementMode()
          : WindowPlacementMode.alwaysCenter;
      final crashLogRetention = await _settings.catalogs
          .getCrashLogRetentionCount();
      final showUpdateOnStartup = await _settings.catalogs
          .getShowUpdateOnStartup();
      final databasePath = await _settings.getDatabasePath();
      final logsDirectoryPath = databasePath.trim().isEmpty
          ? ''
          : CrashLogService.logsDirectoryForDatabasePath(databasePath);
      // Ο ιχνηλάτης κλεισίματος αφήνει εγγραφή μόνο όταν κάτι πήγε στραβά —
      // αν υπάρχει, το λέμε εδώ αντί να περιμένουμε να το βρει ο χρήστης.
      // Μόνο του δικού μας υπολογιστή: ο φάκελος είναι κοινός με τους
      // συναδέλφους όταν η βάση είναι κοινή.
      final shutdownIncident = logsDirectoryPath.isEmpty
          ? null
          : await ShutdownTraceIncident.findLatest(
              logsDirectoryPath,
              station: StationName.current,
            );
      var dictionaryNavVisible = showDictionaryNav;
      if (!enableSpellCheck && dictionaryNavVisible) {
        await _settings.windowUi.setShowDictionaryNav(false);
        dictionaryNavVisible = false;
      }
      if (mounted) {
        setState(() {
          _showActiveTimer = showActiveTimer;
          _showEmptyRemoteLaunchers = showEmptyRemoteLaunchers;
          _confirmLinkOpen = confirmLinkOpen;
          _enableSpellCheck = enableSpellCheck;
          _showDatabaseNav = showDatabaseNav;
          _showLampNav = showLampNav;
          _showDictionaryNav = dictionaryNavVisible;
          _showKnowledgeNav = showKnowledgeNav;
          _quickCallFabPlaces = quickCallFabPlaces;
          _databaseOpenTimeoutSeconds = dbOpenTimeout;
          _databaseOpenMaxAttempts = dbOpenMaxAttempts;
          _callsCardsVisibility = callsCardsVisibility;
          _windowPlacementMode = windowPlacementMode;
          _crashLogRetentionCount = crashLogRetention;
          _showUpdateOnStartup = showUpdateOnStartup;
          _logsDirectoryPath = logsDirectoryPath;
          _databasePath = databasePath;
          _shutdownIncident = shutdownIncident;
          if (!_crashLogRetentionFocus.hasFocus) {
            _crashLogRetentionController.text = crashLogRetention.toString();
          }
          _isLoadingSettings = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingSettings = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Σφάλμα φόρτωσης ρυθμίσεων: $e')),
        );
      }
    }
  }

  Future<void> _persistCrashLogRetentionCount() async {
    final raw = _crashLogRetentionController.text.trim();
    if (raw.isEmpty) {
      _crashLogRetentionController.text = _crashLogRetentionCount.toString();
      return;
    }
    final n = int.tryParse(raw);
    if (n == null) return;
    await _settings.catalogs.setCrashLogRetentionCount(n);
    final normalized = await _settings.catalogs.getCrashLogRetentionCount();
    if (!mounted) return;
    setState(() => _crashLogRetentionCount = normalized);
    _crashLogRetentionController.text = normalized.toString();
  }

  /// Εξαγωγή διαγνωστικών — όλα, ή μόνο η ημέρα ενός περιστατικού.
  Future<void> _exportDiagnostics() {
    return runDiagnosticsExport(
      context: context,
      logsDirectory: _logsDirectoryPath,
      databasePath: _databasePath,
    );
  }

  Future<void> _openLogsFolderInExplorer() async {
    final path = _logsDirectoryPath.trim();
    if (path.isEmpty) return;
    try {
      await Directory(path).create(recursive: true);
      await DatabaseMaintenanceService.openFolderInExplorer(path);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Αποτυχία ανοίγματος φακέλου logs.')),
      );
    }
  }

  Future<void> _editDatabaseOpenSettings() async {
    final timeoutController = TextEditingController(
      text: _databaseOpenTimeoutSeconds.toString(),
    );
    final attemptsController = TextEditingController(
      text: _databaseOpenMaxAttempts.toString(),
    );

    String? timeoutError;
    String? attemptsError;
    final minTimeout = minimumDatabaseOpenTimeoutSeconds(network: false);
    final minNetworkTimeout = minimumDatabaseOpenTimeoutSeconds(network: true);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocalState) => AlertDialog(
            title: const Text('Αναμονή βάσης δεδομένων'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: timeoutController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Αναμονή σε δευτερόλεπτα',
                    helperText:
                        'Εύρος: $minTimeout-60. Προεπιλογή: ${AppConfig.databaseOpenTimeoutSeconds}. '
                        'Σε βάση δικτύου η αναμονή είναι τουλάχιστον '
                        '$minNetworkTimeout δευτερόλεπτα, ώστε να προλαβαίνει '
                        'όταν τη βάση την κρατά συνάδελφος.',
                    helperMaxLines: 4,
                    errorText: timeoutError,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: attemptsController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Μέγιστες προσπάθειες',
                    helperText:
                        'Εύρος: 1-5. Προεπιλογή: ${AppConfig.databaseOpenMaxAttempts}',
                    errorText: attemptsError,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await _settings.catalogs.setDatabaseOpenTimeoutSeconds(
                    AppConfig.databaseOpenTimeoutSeconds,
                  );
                  await _settings.catalogs.setDatabaseOpenMaxAttempts(
                    AppConfig.databaseOpenMaxAttempts,
                  );
                  if (!mounted) return;
                  setState(() {
                    _databaseOpenTimeoutSeconds =
                        AppConfig.databaseOpenTimeoutSeconds;
                    _databaseOpenMaxAttempts =
                        AppConfig.databaseOpenMaxAttempts;
                  });
                  if (!ctx.mounted) return;
                  Navigator.of(ctx).pop(true);
                },
                child: const Text('Επαναφορά προεπιλογών'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Ακύρωση'),
              ),
              FilledButton(
                onPressed: () async {
                  final timeout = int.tryParse(timeoutController.text.trim());
                  final attempts = int.tryParse(attemptsController.text.trim());
                  String? timeoutValidation;
                  String? attemptsValidation;
                  if (timeout == null || timeout < minTimeout || timeout > 60) {
                    timeoutValidation =
                        'Δώστε έγκυρη τιμή $minTimeout-60 δευτερόλεπτα.';
                  }
                  if (attempts == null || attempts < 1 || attempts > 5) {
                    attemptsValidation = 'Δώστε έγκυρο πλήθος 1-5.';
                  }
                  if (timeoutValidation != null || attemptsValidation != null) {
                    setLocalState(() {
                      timeoutError = timeoutValidation;
                      attemptsError = attemptsValidation;
                    });
                    return;
                  }
                  final timeoutValue = timeout!;
                  final attemptsValue = attempts!;
                  await _settings.catalogs.setDatabaseOpenTimeoutSeconds(
                    timeoutValue,
                  );
                  await _settings.catalogs.setDatabaseOpenMaxAttempts(
                    attemptsValue,
                  );
                  if (!mounted) return;
                  setState(() {
                    _databaseOpenTimeoutSeconds = timeoutValue;
                    _databaseOpenMaxAttempts = attemptsValue;
                  });
                  if (!ctx.mounted) return;
                  Navigator.of(ctx).pop(true);
                },
                child: const Text('Αποθήκευση'),
              ),
            ],
          ),
        );
      },
    );

    timeoutController.dispose();
    attemptsController.dispose();

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Οι ρυθμίσεις ανοίγματος βάσης αποθηκεύτηκαν.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _callsCardsVisibilitySubtitle(CallsScreenCardsVisibility v) {
    final n = v.enabledCount;
    if (n == 5) return 'Όλες οι κάρτες εμφανίζονται';
    return '$n από 5 κάρτες εμφανίζονται';
  }

  Future<void> _setWindowPlacementMode(WindowPlacementMode mode) async {
    await _settings.windowUi.setWindowPlacementMode(mode);
    if (!mounted) return;
    setState(() => _windowPlacementMode = mode);
  }

  void _handleWindowPlacementModeChanged(WindowPlacementMode? value) {
    if (value == null) return;
    unawaited(_setWindowPlacementMode(value));
  }

  Future<void> _openQuickCallFabPlacesEditor() async {
    final result = await showQuickCallFabPlacesDialog(
      context,
      initial: _quickCallFabPlaces,
    );
    if (result == null || !mounted) return;
    // Η οθόνη κλήσεων πρέπει να δει την αλλαγή ακόμη κι αν οι Ρυθμίσεις
    // κλείσουν όσο γράφεται (`FlowAnchor`).
    final container = FlowAnchor.of(context).container;
    await _settings.windowUi.setQuickCallFabPlaces(result);
    container.invalidate(quickCallFabPlacesProvider);
    if (!mounted) return;
    setState(() => _quickCallFabPlaces = result);
  }

  Future<void> _openCallsCardsVisibilityEditor() async {
    final result = await showDialog<CallsScreenCardsVisibility>(
      context: context,
      builder: (ctx) =>
          _CallsScreenCardsEditorDialog(initial: _callsCardsVisibility),
    );
    if (result == null || !mounted) return;
    final container = FlowAnchor.of(context).container;
    await _settings.windowUi.setCallsScreenCardsVisibility(result);
    container.invalidate(callsScreenCardsVisibilityProvider);
    if (!mounted) return;
    setState(() => _callsCardsVisibility = result);
  }

  Future<void> _playSpellCheckHintFlash() async {
    if (_spellCheckFlashPlaying || !mounted) return;
    _spellCheckFlashPlaying = true;
    try {
      for (var i = 0; i < 2; i++) {
        if (!mounted) return;
        setState(() => _spellCheckFlashHighlight = true);
        await Future<void>.delayed(const Duration(milliseconds: 220));
        if (!mounted) return;
        setState(() => _spellCheckFlashHighlight = false);
        await Future<void>.delayed(const Duration(milliseconds: 180));
      }
    } finally {
      _spellCheckFlashPlaying = false;
    }
  }

  Future<void> _onEnableSpellCheckChanged(bool value) async {
    final coreLoaded = ref.read(coreLexiconLoadedProvider);
    if (!value) {
      await SpellCheckActivation.disable(_settings);
      if (!mounted) return;
      setState(() {
        _enableSpellCheck = false;
        _showDictionaryNav = false;
      });
    } else {
      await _settings.windowUi.setEnableSpellCheck(true);
      if (!mounted) return;
      setState(() => _enableSpellCheck = true);
    }
    ref.invalidate(enableSpellCheckProvider);
    ref.invalidate(showDictionaryNavProvider);

    // Προειδοποίηση, ποτέ απαγόρευση: το χτίσιμο προσωπικού λεξικού από το
    // μηδέν είναι νόμιμη χρήση — ο χρήστης χρειάζεται μόνο να ξέρει τι θα δει.
    if (!mounted) return;
    if (shouldWarnEnablingSpellCheck(
      turningOn: value,
      coreLexiconLoaded: coreLoaded,
    )) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text(kSpellCheckWithoutCoreWarning),
            duration: Duration(seconds: 6),
          ),
        );
    }
  }

  Future<void> _onHideDictionaryNavChanged(bool hideDictionary) async {
    if (!_enableSpellCheck) {
      if (!hideDictionary) await _playSpellCheckHintFlash();
      return;
    }
    final show = !hideDictionary;
    await _settings.windowUi.setShowDictionaryNav(show);
    if (!mounted) return;
    setState(() => _showDictionaryNav = show);
    ref.invalidate(showDictionaryNavProvider);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final coreLexiconLoaded = ref.watch(coreLexiconLoadedProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Ρυθμίσεις')),
      floatingActionButton: const QuickCallFloatingButton(
        place: QuickCallFabPlace.settings,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Αναμονή βάσης δεδομένων',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 6),
                const InfoHintIcon(message: _databaseWaitExplanation),
              ],
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.timer_outlined,
                color: theme.colorScheme.primary,
              ),
              title: const Text('Αναμονή και Προσπάθειες'),
              subtitle: Text(
                '${databaseOpenWaitLabel(_databasePath, configuredSeconds: _databaseOpenTimeoutSeconds)} '
                '• Προσπάθειες: $_databaseOpenMaxAttempts',
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: _editDatabaseOpenSettings,
            ),
            const SizedBox(height: 32),
            const Divider(),
            const SizedBox(height: 16),
            _HighlightableSection(
              key: _updatesSectionKey,
              highlighted:
                  _highlightInitialSection &&
                  widget.initialSection == SettingsSection.updates,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Ενημερώσεις',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Κοινή διαδρομή: από εκεί παίρνουν όλοι τις εκδόσεις. Ο
                  // απλός χρήστης βλέπει ότι υπάρχει ενημέρωση και την
                  // εγκαθιστά κανονικά — απλώς δεν μετακινεί τον φάκελο για
                  // λογαριασμό όλων.
                  if (PermissionService.instance.can(
                    AppPermission.manageUpdateFolder,
                  ))
                    widget.updateFolderSetting ??
                        const UpdateFolderSettingField(),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _showUpdateOnStartup,
                    onChanged: _isLoadingSettings
                        ? null
                        : (value) async {
                            await _settings.catalogs.setShowUpdateOnStartup(
                              value,
                            );
                            if (mounted) {
                              setState(() => _showUpdateOnStartup = value);
                            }
                          },
                    title: const Text(
                      'Εμφάνιση μηνύματος ενημέρωσης στην εκκίνηση',
                    ),
                    subtitle: const Text(
                      'Απενεργοποιεί μόνο το αυτόματο μήνυμα· η κόκκινη '
                      'κουκίδα στην έκδοση και ο έλεγχος ενημερώσεων '
                      'παραμένουν ενεργά.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            const Divider(),
            const SizedBox(height: 16),
            Text(
              'Καταγραφή σφαλμάτων',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            IgnorePointer(
              ignoring: _isLoadingSettings,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Ημέρες καταγραφής που διατηρούνται ',
                          style: theme.textTheme.bodyLarge,
                        ),
                        SizedBox(
                          width: 64,
                          child: SaveOnFocusLoss(
                            onLostFocus: _persistCrashLogRetentionCount,
                            child: TextField(
                              focusNode: _crashLogRetentionFocus,
                              controller: _crashLogRetentionController,
                              textAlign: TextAlign.center,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(2),
                              ],
                              decoration: const InputDecoration(
                                isDense: true,
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 8,
                                ),
                              ),
                              onEditingComplete: _persistCrashLogRetentionCount,
                              onSubmitted: (_) =>
                                  _persistCrashLogRetentionCount(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _logsDirectoryPath.trim().isEmpty
                  ? Text(
                      'Ο φάκελος logs δημιουργείται δίπλα στο αρχείο βάσης '
                      'δεδομένων (ένα αρχείο ανά ημέρα).',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Ο φάκελος logs: ',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: _openLogsFolderInExplorer,
                            child: Text(
                              _logsDirectoryPath,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.primary,
                                decoration: TextDecoration.underline,
                                decorationColor: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            if (_logsDirectoryPath.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _exportDiagnostics,
                    icon: const Icon(Icons.file_download_outlined, size: 18),
                    label: const Text('Εξαγωγή διαγνωστικών…'),
                  ),
                ),
              ),
            if (_shutdownIncident != null)
              ShutdownIncidentNotice(
                incident: _shutdownIncident!,
                onShowDetails: () =>
                    showShutdownIncidentDialog(context, _shutdownIncident!),
              ),
            if (Platform.isWindows) ...[
              const SizedBox(height: 32),
              const Divider(),
              const SizedBox(height: 16),
              Text(
                'Παράθυρο εφαρμογής',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Ισχύει στην επόμενη εκκίνηση της εφαρμογής (Windows).',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              IgnorePointer(
                ignoring: _isLoadingSettings,
                child: RadioGroup<WindowPlacementMode?>(
                  groupValue: _windowPlacementMode,
                  onChanged: _handleWindowPlacementModeChanged,
                  child: Column(
                    children: [
                      RadioListTile<WindowPlacementMode?>(
                        value: WindowPlacementMode.lastPosition,
                        title: Text(
                          WindowPlacementMode.lastPosition.settingsLabel,
                        ),
                        subtitle: const Text(
                          'Αποθηκεύεται η θέση και το μέγεθος όταν κλείνετε ή μετακινείτε το παράθυρο.',
                        ),
                        contentPadding: EdgeInsets.zero,
                      ),
                      RadioListTile<WindowPlacementMode?>(
                        value: WindowPlacementMode.alwaysCenter,
                        title: Text(
                          WindowPlacementMode.alwaysCenter.settingsLabel,
                        ),
                        subtitle: const Text(
                          'Το μέγεθος παραμένει αποθηκευμένο· η θέση κεντράρεται σε κάθε εκκίνηση.',
                        ),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 32),
            const Divider(),
            const SizedBox(height: 16),
            Text(
              'Άλλες επιλογές',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              enabled: !_isLoadingSettings,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.dashboard_customize_outlined,
                color: theme.colorScheme.primary,
              ),
              title: const Text('Κάρτες οθόνης κλήσεων'),
              subtitle: Text(
                _callsCardsVisibilitySubtitle(_callsCardsVisibility),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openCallsCardsVisibilityEditor(),
            ),
            ListTile(
              enabled: !_isLoadingSettings,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.add_ic_call_outlined,
                color: theme.colorScheme.primary,
              ),
              title: const Text(
                'Υπτάμενο κουμπί γρήγορης κλήσης (Ctrl+Shift+N)',
              ),
              subtitle: Text(
                quickCallFabPlacesSubtitle(_quickCallFabPlaces),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: _openQuickCallFabPlacesEditor,
            ),
            SwitchListTile(
              value: _showActiveTimer,
              secondary: Icon(
                Icons.timer_outlined,
                color: theme.colorScheme.primary,
              ),
              onChanged: (value) async {
                await _settings.windowUi.setShowActiveTimer(value);
                if (mounted) setState(() => _showActiveTimer = value);
                ref.invalidate(showActiveTimerProvider);
              },
              title: const Text('Εμφάνιση ενεργού χρονομέτρου'),
              subtitle: const Text(
                'Ενεργοποίηση για να εμφανίζεται ο χρόνος (MM:SS) στη φόρμα καταγραφής κλήσεων.',
              ),
            ),
            SwitchListTile(
              value: _showEmptyRemoteLaunchers,
              secondary: Icon(
                Icons.desktop_access_disabled,
                color: theme.colorScheme.primary,
              ),
              onChanged: (value) async {
                await _settings.remoteLansweeper
                    .setCallsShowEmptyRemoteLaunchers(value);
                if (mounted) setState(() => _showEmptyRemoteLaunchers = value);
                ref.invalidate(callsRemoteUiConfigProvider);
              },
              title: const Text(
                'Εμφάνιση απομακρυσμένης σύνδεσης χωρίς παραμέτρους',
              ),
              subtitle: const Text(
                'Μικρά εικονίδια δίπλα στα εργαλεία απομακρυσμένης σύνδεσης για άνοιγμα της εφαρμογής χωρίς στόχο από την κλήση.',
              ),
            ),
            SwitchListTile(
              value: _confirmLinkOpen,
              secondary: Icon(Icons.link, color: theme.colorScheme.primary),
              onChanged: _isLoadingSettings
                  ? null
                  : (value) async {
                      await _settings.windowUi.setConfirmLinkOpen(value);
                      if (mounted) setState(() => _confirmLinkOpen = value);
                    },
              title: const Text('Ερώτηση πριν από το άνοιγμα συνδέσμων'),
              subtitle: const Text(
                'Πριν ανοίξει σύνδεσμος ή διαδρομή από σημείωση, εμφανίζεται ο πλήρης προορισμός για επιβεβαίωση.',
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeInOut,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: _spellCheckFlashHighlight
                    ? Border.all(color: theme.colorScheme.primary, width: 3)
                    : null,
                boxShadow: _spellCheckFlashHighlight
                    ? [
                        BoxShadow(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.35,
                          ),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: SwitchListTile(
                value: _enableSpellCheck,
                secondary: Icon(
                  coreLexiconLoaded
                      ? Icons.spellcheck
                      : Icons.warning_amber_rounded,
                  color: coreLexiconLoaded
                      ? theme.colorScheme.primary
                      : kMissingCoreLexiconColor,
                ),
                onChanged: _isLoadingSettings
                    ? null
                    : (value) => _onEnableSpellCheckChanged(value),
                title: const Text('Ορθογραφικός έλεγχος'),
                subtitle: Text(
                  spellCheckSubtitle(coreLexiconLoaded: coreLexiconLoaded),
                  style: coreLexiconLoaded
                      ? null
                      : const TextStyle(color: kMissingCoreLexiconColor),
                ),
              ),
            ),
            // Χωρίς το δικαίωμα, ο προορισμός είναι ήδη κρυμμένος και ο
            // διακόπτης δεν θα άλλαζε τίποτα σε καμία θέση. Ρύθμιση που δεν
            // κάνει τίποτα είναι χειρότερη από ρύθμιση που λείπει: ο χρήστης
            // την πατά, δεν βλέπει αποτέλεσμα και νομίζει ότι κάτι χάλασε.
            if (PermissionService.instance.can(AppPermission.browseDatabase))
              SwitchListTile(
                value: !_showDatabaseNav,
                secondary: Icon(
                  Icons.storage,
                  color: theme.colorScheme.primary,
                ),
                onChanged: (value) async {
                  final show = !value;
                  await _settings.windowUi.setShowDatabaseNav(show);
                  if (mounted) setState(() => _showDatabaseNav = show);
                  ref.invalidate(showDatabaseNavProvider);
                },
                title: const Text('Απόκρυψη Βάσης Δεδομένων'),
                subtitle: const Text(
                  'Κρύβει το στοιχείο πλοήγησης «Βάση Δεδομένων». Οι ρυθμίσεις λεξικού είναι στην οθόνη Λεξικό.',
                ),
              ),
            SwitchListTile(
              value: !_showLampNav,
              secondary: Icon(
                Icons.lightbulb_outline,
                color: theme.colorScheme.primary,
              ),
              onChanged: (value) async {
                final show = !value;
                await _settings.windowUi.setShowLampNav(show);
                if (mounted) setState(() => _showLampNav = show);
                ref.invalidate(showLampNavProvider);
              },
              title: const Text('Απόκρυψη παλιάς Βάσης Δεδομένων (Λάμπα)'),
              subtitle: const Text(
                'Κρύβει το στοιχείο πλοήγησης «Λάμπα» (μετατροπή Excel, παλιά βάση εξοπλισμού).',
              ),
            ),
            SwitchListTile(
              value: !_showKnowledgeNav,
              secondary: Icon(Icons.healing, color: theme.colorScheme.primary),
              onChanged: (value) async {
                final show = !value;
                await _settings.windowUi.setShowKnowledgeNav(show);
                if (mounted) setState(() => _showKnowledgeNav = show);
                ref.invalidate(showKnowledgeNavProvider);
              },
              title: const Text('Απόκρυψη Βάσης Γνώσης'),
              subtitle: const Text(
                'Κρύβει το στοιχείο πλοήγησης «Βάση Γνώσης» (προβλήματα και λύσεις). Οι λύσεις εξακολουθούν να αποθηκεύονται από τις κλήσεις.',
              ),
            ),
            SwitchListTile(
              value: !_showDictionaryNav,
              secondary: Icon(
                Icons.menu_book,
                color: theme.colorScheme.primary,
              ),
              onChanged: _isLoadingSettings
                  ? null
                  : (value) => _onHideDictionaryNavChanged(value),
              title: const Text('Απόκρυψη Λεξικού'),
              subtitle: Text(
                _enableSpellCheck
                    ? 'Κρύβει το στοιχείο πλοήγησης «Λεξικό»· ο ορθογραφικός έλεγχος παραμένει ενεργός.'
                    : 'Το «Λεξικό» κρύβεται αυτόματα όταν ο ορθογραφικός έλεγχος είναι απενεργοποιημένος. '
                          'Ενεργοποιήστε πρώτα τον ορθογραφικό έλεγχο για να εμφανιστεί.',
              ),
            ),
            ApplicationResetSection(enabled: !_isLoadingSettings),
          ],
        ),
      ),
    );
  }
}

/// Διάλογος συμπαγών διακοπτών για τις κάρτες της οθόνης κλήσεων.
class _CallsScreenCardsEditorDialog extends StatefulWidget {
  const _CallsScreenCardsEditorDialog({required this.initial});

  final CallsScreenCardsVisibility initial;

  @override
  State<_CallsScreenCardsEditorDialog> createState() =>
      _CallsScreenCardsEditorDialogState();
}

class _CallsScreenCardsEditorDialogState
    extends State<_CallsScreenCardsEditorDialog> {
  late CallsScreenCardsVisibility _v;

  @override
  void initState() {
    super.initState();
    _v = widget.initial;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row({
      required String title,
      required bool value,
      required ValueChanged<bool> onChanged,
    }) {
      return InkWell(
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Row(
            children: [
              Expanded(child: Text(title, style: theme.textTheme.bodyMedium)),
              Switch.adaptive(
                value: value,
                onChanged: onChanged,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
        ),
      );
    }

    return AlertDialog(
      title: const Text('Κάρτες οθόνης κλήσεων'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Επιλέξτε ποιες κάρτες εμφανίζονται στην οθόνη καταγραφής κλήσεων.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              row(
                title: 'Κάρτα υπαλλήλου',
                value: _v.showUserCard,
                onChanged: (b) =>
                    setState(() => _v = _v.copyWith(showUserCard: b)),
              ),
              row(
                title: 'Χάρτης',
                value: _v.showMapCard,
                onChanged: (b) =>
                    setState(() => _v = _v.copyWith(showMapCard: b)),
              ),
              row(
                title: 'Πρόσφατο ιστορικό υπαλλήλου',
                value: _v.showEmployeeRecentCard,
                onChanged: (b) =>
                    setState(() => _v = _v.copyWith(showEmployeeRecentCard: b)),
              ),
              row(
                title: 'Ιστορικό εξοπλισμού',
                value: _v.showEquipmentRecentPanel,
                onChanged: (b) => setState(
                  () => _v = _v.copyWith(showEquipmentRecentPanel: b),
                ),
              ),
              row(
                title: 'Τελευταίες 7 κλήσεις',
                value: _v.showGlobalRecentCard,
                onChanged: (b) =>
                    setState(() => _v = _v.copyWith(showGlobalRecentCard: b)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Ακύρωση'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_v),
          child: const Text('Εντάξει'),
        ),
      ],
    );
  }
}

/// Ενότητα ρυθμίσεων που μπορεί να τονιστεί για λίγο όταν ο χρήστης έρχεται
/// σε αυτήν από άλλη οθόνη.
class _HighlightableSection extends StatelessWidget {
  const _HighlightableSection({
    super.key,
    required this.highlighted,
    required this.child,
  });

  final bool highlighted;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: highlighted
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
            : Colors.transparent,
      ),
      child: child,
    );
  }
}
