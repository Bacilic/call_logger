import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/widgets/modal_route_tracker.dart';
import '../../../core/widgets/compact_tooltip.dart';
import '../../../core/widgets/dialog_snackbar_scope.dart';
import '../../../core/widgets/app_asset_image.dart';
import '../../../core/widgets/draggable_dialog_shell.dart';
import '../../../core/utils/run_after_next_frame.dart';
import '../../../core/utils/user_facing_error_messages.dart';
import '../../../core/services/ai_prompt_template_controller.dart';
import '../../../core/services/lansweeper_department_accounts.dart';
import '../../../core/services/lansweeper_identity_diagnosis.dart';
import '../../../core/services/lansweeper_requester_directory_search.dart';
import '../services/lansweeper_ticket_form_prefs.dart';
import '../../../core/services/lookup_service.dart';
import '../../../core/widgets/quick_call_fab.dart';
import '../../../core/widgets/spell_check_controller.dart';
import '../models/lansweeper_connection_status.dart';
import '../models/lansweeper_report_grouping.dart';
import '../models/lansweeper_report_scope.dart';
import '../models/lansweeper_sync_state.dart';
import '../providers/dashboard_provider.dart';
import '../providers/gemini_settings_provider.dart';
import '../providers/lansweeper_connection_probe_provider.dart';
import '../../../core/models/owner_filter.dart';
import '../../../core/widgets/owner_filter_chip.dart';
import '../providers/call_owner_filter_providers.dart';
import '../providers/lansweeper_report_grouping_provider.dart';
import '../providers/lansweeper_report_scope_provider.dart';
import '../providers/lansweeper_settings_provider.dart';
import '../providers/lansweeper_submit_progress_provider.dart';
import '../../calls/models/call_model.dart';
import '../../../core/services/lansweeper_ticket_submit_config.dart';
import '../providers/lansweeper_ticket_submit_config_provider.dart';
import '../providers/lansweeper_sync_provider.dart';
import 'lansweeper/lansweeper_report_call_list.dart';
import 'lansweeper/lansweeper_report_item_mapper.dart';
import 'lansweeper/lansweeper_report_range_bar.dart';
import 'lansweeper/lansweeper_url_rules.dart';
import 'lansweeper/lansweeper_submit_block_reason.dart';
import 'lansweeper/lansweeper_submit_status.dart';
import 'lansweeper/lansweeper_sync_form.dart';
import 'lansweeper/sync_history_list.dart';
import 'lansweeper_report_ai.dart';
import 'lansweeper_report_browser.dart';
import 'lansweeper_report_items.dart';
import 'lansweeper_report_call_save.dart';
import 'lansweeper_report_knowledge.dart';
import 'lansweeper_report_registration.dart';
import 'lansweeper_report_settings.dart';
import '../models/dashboard_summary_model.dart' show formatKpiCallCountLabel;
import '../../../core/utils/background_task.dart';

/// Τι δείχνει αυτή τη στιγμή η αναφορά, σε μία γραμμή.
///
/// Ξεχωρίζει το άδειο διάστημα («δεν υπάρχουν κλήσεις») από την τελειωμένη
/// δουλειά («υπάρχουν, αλλά καμία δεν εκκρεμεί») — δύο καταστάσεις που θα
/// έδειχναν και οι δύο μια άδεια λίστα.
String lansweeperQueueSummary({
  required int? queued,
  required int? inRange,
  required String rangeTitle,
}) {
  if (queued == null || inRange == null) return 'Φόρτωση κλήσεων…';
  if (inRange == 0) return 'Καμία κλήση στο διάστημα «$rangeTitle»';
  if (queued == 0) {
    return inRange == 1
        ? 'Καμία εκκρεμότητα — η μοναδική κλήση έχει τακτοποιηθεί'
        : 'Καμία εκκρεμότητα — και οι $inRange κλήσεις έχουν τακτοποιηθεί';
  }
  return queued == 1
      ? 'Εκκρεμεί 1 καταχώρηση από ${formatKpiCallCountLabel(inRange)}'
      : 'Εκκρεμούν $queued καταχωρήσεις από $inRange κλήσεις';
}

class LansweeperReportDialog extends ConsumerStatefulWidget {
  const LansweeperReportDialog({super.key});

  @override
  ConsumerState<LansweeperReportDialog> createState() =>
      LansweeperReportDialogState();
}

/// Δημόσιο State: τα κοινά πεδία της αναφοράς είναι ορατά στους συνεργάτες
/// (ρυθμίσεις, επιλογή, περιηγητής, AI, καταχώρηση) — Σύνθεση.
class LansweeperReportDialogState extends ConsumerState<LansweeperReportDialog>
    with DialogSnackbarHost {
  /// Ρυθμίσεις σύνδεσης Lansweeper/Gemini (διάλογοι, αποθήκευση).
  late final LansweeperReportSettings settingsFlow = LansweeperReportSettings(
    this,
  );

  /// Επιλογή/φιλτράρισμα στοιχείων αναφοράς.
  late final LansweeperReportSelection selectionFlow =
      LansweeperReportSelection(this);

  /// Άνοιγμα σελίδων Lansweeper στον περιηγητή.
  late final LansweeperReportBrowser browserFlow = LansweeperReportBrowser(
    this,
  );

  /// Προσυμπλήρωση φόρμας και προτάσεις AI.
  late final LansweeperReportAi aiFlow = LansweeperReportAi(this);

  /// Καταχώρηση κλήσεων (API, χειροκίνητη, μαζική).
  late final LansweeperReportRegistration registrationFlow =
      LansweeperReportRegistration(this);

  /// «Αποθήκευση ως γνώση» — η λύση γίνεται άρθρο Βάσης Γνώσης.
  late final LansweeperReportKnowledge knowledgeFlow =
      LansweeperReportKnowledge(this);

  /// «Αποθήκευση στην κλήση» — το κείμενο μένει στην εφαρμογή, χωρίς αίτημα.
  late final LansweeperReportCallSave callSaveFlow = LansweeperReportCallSave(
    this,
  );

  final Set<String> selectedKeys = <String>{};
  final SpellCheckController titleController = SpellCheckController();
  final SpellCheckController notesController = SpellCheckController();
  final SpellCheckController solutionController = SpellCheckController();
  final TextEditingController lansweeperAgentUsernameController =
      TextEditingController();
  final TextEditingController lansweeperApiUrlController =
      TextEditingController();
  final TextEditingController lansweeperTicketFormUrlController =
      TextEditingController();
  final TextEditingController lansweeperTicketViewUrlController =
      TextEditingController();
  final TextEditingController lansweeperApiKeyController =
      TextEditingController();
  final TextEditingController geminiApiKeyController = TextEditingController();
  final AiPromptTemplateTextEditingController aiPromptTemplateController =
      AiPromptTemplateTextEditingController();
  final TextEditingController geminiEndpointController =
      TextEditingController();
  final TextEditingController geminiPrimaryModelController =
      TextEditingController();
  final TextEditingController geminiFallbackModelController =
      TextEditingController();
  final Map<String, String> customFieldValues = <String, String>{};

  /// Το κείμενο ακριβώς όπως το γύρισε η τελευταία «Πρόταση ΤΝ», για να ξέρει η
  /// κλήση αν στάλθηκε η πρόταση ως έχει ή η διορθωμένη εκδοχή της. `null` όσο
  /// δεν έχει τρέξει πρόταση — τότε ό,τι σταλεί είναι χειρόγραφο.
  String? aiSuggestedNotes;
  String? aiSuggestedSolution;

  String? selectedTicketState;

  /// Ο αιτών που διάλεξε ο χρήστης στη φόρμα· κενό = «χωρίς αιτούντα».
  /// `null` = δεν άγγιξε τον επιλογέα, οπότε ισχύει η αυτόματη ιεραρχία.
  String? selectedRequesterUsername;
  ProviderSubscription<String>? _lansweeperApiUrlSub;
  ProviderSubscription<String>? _lansweeperTicketFormUrlSub;
  ProviderSubscription<String>? _lansweeperTicketViewUrlSub;
  ProviderSubscription<String>? _lansweeperApiKeySub;
  ProviderSubscription<String>? _lansweeperAgentUsernameSub;
  ProviderSubscription<String>? _geminiApiKeySub;
  ProviderSubscription<String>? _geminiPromptTemplateSub;
  ProviderSubscription<String>? _geminiEndpointSub;
  ProviderSubscription<String>? _geminiPrimaryModelSub;
  ProviderSubscription<String>? _geminiFallbackModelSub;
  Timer? lansweeperSettingsDebounceTimer;
  String? lastPrefilledKey;
  bool aiSuggestRunning = false;
  Timer? aiSuggestTicker;
  final Stopwatch aiSuggestStopwatch = Stopwatch();
  double aiSuggestElapsedSeconds = 0;
  http.Client? aiSuggestClient;
  String? aiCurrentModel;
  DateTime? aiCooldownUntil;
  String? aiCooldownModel;
  Timer? aiCooldownTicker;
  bool aiAutoResubmitArmed = false;
  List<ReportCallItem>? aiLastSuggestSelection;

  /// Αλλαγή χρονικού πλαισίου από τα chips της κεφαλίδας.
  ///
  /// Το διάστημα είναι η μοναδική ρύθμιση της αναφοράς — η κατάσταση δεν
  /// επιλέγεται εδώ, η αναφορά δείχνει πάντα ό,τι μένει να καταχωρηθεί.
  void _selectRange(LansweeperReportRange range) {
    ref
        .read(lansweeperReportScopeProvider.notifier)
        .set(LansweeperReportScope.range(range));
  }

  /// Σηματοδοτεί ανανέωση της αναφοράς (rebuild) — χρήση και από συνεργάτες.
  ///
  /// Το `setState` περνά από [runNowOrAfterFrame] ως **φράχτης**: οι συνεργάτες
  /// του διαλόγου καλούνται και μέσα από το build (π.χ. η προσυμπλήρωση), και
  /// ένα `setState` εκεί ρίχνει την εφαρμογή. Η ρίζα διορθώνεται στον εκάστοτε
  /// καλούντα· εδώ μπαίνει η εγγύηση ότι κανένας μελλοντικός δεν θα την ξανανοίξει.
  void notifyReportChanged() {
    runNowOrAfterFrame(() {
      if (mounted) setState(() {});
    });
  }

  /// Είχαν και τα δύο κείμενα περιεχόμενο στο τελευταίο χτίσιμο;
  bool _formTextsWereFilled = false;

  /// Ξαναχτίζει **μόνο** στη μετάβαση κενό↔γεμάτο, όχι σε κάθε χαρακτήρα.
  ///
  /// Το «Αποθήκευση ως γνώση» κρίνεται από τα κείμενα της φόρμας, αλλά κανείς
  /// δεν παρακολουθούσε την πληκτρολόγηση: χειρόγραφη λύση άφηνε το κουμπί
  /// κολλημένο σε «Συμπληρώστε τη Λύση», ενώ η πρόταση ΤΝ το ξεκλείδωνε επειδή
  /// καλεί ρητά ανανέωση. Ο διάλογος κουβαλά ολόκληρη τη λίστα κλήσεων, οπότε
  /// δεν ξαναχτίζεται ανά χαρακτήρα — μόνο όταν αλλάζει η απάντηση.
  void _onFormTextChanged() {
    final filled =
        notesController.text.trim().isNotEmpty &&
        solutionController.text.trim().isNotEmpty;
    if (filled == _formTextsWereFilled) return;
    _formTextsWereFilled = filled;
    notifyReportChanged();
  }

  /// Η συνθήκη ανοχής που ίσχυε πριν ανοίξει αυτός ο διάλογος.
  bool Function()? _previousRefreshTolerance;

  @override
  void initState() {
    super.initState();
    // Η ουρά αντέχει ανανέωση όσο δεν έχει τσεκαριστεί καμία κλήση: δύο
    // άνθρωποι δουλεύουν το ίδιο σύνολο κάθε μεσημέρι, και μια λίστα που δεν
    // ξαναδιαβάζεται ποτέ όσο ο διάλογος είναι ανοιχτός είναι ακριβώς το
    // πρόβλημα. Μόλις ο χρήστης επιλέξει κάτι, παγώνει.
    _previousRefreshTolerance = appModalRouteTracker.refreshTolerantWhile;
    appModalRouteTracker.refreshTolerantWhile = () => selectedKeys.isEmpty;
    notesController.addListener(_onFormTextChanged);
    solutionController.addListener(_onFormTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Η ζώνη κατάστασης ξεκινά καθαρή: το αποτέλεσμα της προηγούμενης
      // αποστολής αφορούσε άλλη κλήση, άλλης ημέρας. Αποστολή που τρέχει αυτή
      // τη στιγμή δεν αγγίζεται.
      //
      // ΜΕΤΑ το πρώτο καρέ, ποτέ μέσα στο `initState`: η αλλαγή κατάστασης
      // provider ενόσω χτίζεται το δέντρο ρίχνει ολόκληρη την οθόνη.
      ref.read(lansweeperSubmitProgressProvider.notifier).reset();
      lansweeperApiUrlController.text = ref.read(lansweeperApiUrlProvider);
      lansweeperTicketFormUrlController.text = ref.read(
        lansweeperTicketFormUrlProvider,
      );
      lansweeperTicketViewUrlController.text = ref.read(
        lansweeperTicketViewUrlProvider,
      );
      lansweeperApiKeyController.text = ref.read(lansweeperApiKeyProvider);
      lansweeperAgentUsernameController.text = ref.read(
        lansweeperAgentUsernameProvider,
      );
      geminiApiKeyController.text = ref.read(geminiApiKeyProvider);
      aiPromptTemplateController.text = ref.read(geminiPromptTemplateProvider);
      geminiEndpointController.text = ref.read(geminiEndpointProvider);
      geminiPrimaryModelController.text = ref.read(geminiPrimaryModelProvider);
      geminiFallbackModelController.text = ref.read(
        geminiFallbackModelProvider,
      );
      if (!mounted) return;
      // Ο έλεγχος σύνδεσης **δεν** ξεκινά από εδώ.
      //
      // Στο πρώτο καρέ οι κλήσεις φορτώνουν ακόμη, άρα κανένα widget δεν
      // παρακολουθεί τον φρουρό: γεννιόταν χωρίς ακροατή, πέθαινε μέσα στην
      // αναμονή του δικτύου, και η απάντηση πεταγόταν σιωπηλά. Όταν αργότερα
      // χτίζονταν τα κουμπιά, γεννιόταν νέος φρουρός στο «ελέγχω» που δεν τον
      // ξυπνούσε πια κανείς — και η Άμεση Καταχώρηση έμενε κλειδωμένη.
      //
      // Πλέον ξεκινά μόνος του μόλις τον ζητήσει οθόνη που τον κρατά ζωντανή.
      unawaited(hydrateTicketSubmitFormPrefs());
    });
    _lansweeperApiUrlSub = ref.listenManual<String>(lansweeperApiUrlProvider, (
      _,
      next,
    ) {
      if (lansweeperApiUrlController.text == next) return;
      lansweeperApiUrlController.text = next;
    });
    _lansweeperTicketFormUrlSub = ref.listenManual<String>(
      lansweeperTicketFormUrlProvider,
      (_, next) {
        if (lansweeperTicketFormUrlController.text == next) return;
        lansweeperTicketFormUrlController.text = next;
      },
    );
    _lansweeperTicketViewUrlSub = ref.listenManual<String>(
      lansweeperTicketViewUrlProvider,
      (_, next) {
        if (lansweeperTicketViewUrlController.text == next) return;
        lansweeperTicketViewUrlController.text = next;
      },
    );
    _lansweeperApiKeySub = ref.listenManual<String>(lansweeperApiKeyProvider, (
      _,
      next,
    ) {
      if (lansweeperApiKeyController.text == next) return;
      lansweeperApiKeyController.text = next;
    });
    _lansweeperAgentUsernameSub = ref.listenManual<String>(
      lansweeperAgentUsernameProvider,
      (_, next) {
        if (lansweeperAgentUsernameController.text == next) return;
        lansweeperAgentUsernameController.text = next;
      },
    );
    _geminiApiKeySub = ref.listenManual<String>(geminiApiKeyProvider, (
      _,
      next,
    ) {
      if (geminiApiKeyController.text == next) return;
      geminiApiKeyController.text = next;
    });
    _geminiPromptTemplateSub = ref.listenManual<String>(
      geminiPromptTemplateProvider,
      (_, next) {
        if (aiPromptTemplateController.text == next) return;
        aiPromptTemplateController.text = next;
      },
    );
    _geminiEndpointSub = ref.listenManual<String>(geminiEndpointProvider, (
      _,
      next,
    ) {
      if (geminiEndpointController.text == next) return;
      geminiEndpointController.text = next;
    });
    _geminiPrimaryModelSub = ref.listenManual<String>(
      geminiPrimaryModelProvider,
      (_, next) {
        if (geminiPrimaryModelController.text == next) return;
        geminiPrimaryModelController.text = next;
      },
    );
    _geminiFallbackModelSub = ref.listenManual<String>(
      geminiFallbackModelProvider,
      (_, next) {
        if (geminiFallbackModelController.text == next) return;
        geminiFallbackModelController.text = next;
      },
    );
  }

  bool _connectionReady(LansweeperConnectionStatus status) {
    return status is LansweeperConnectionAvailable;
  }

  Widget _wrapLansweeperConnectionTooltip({
    required LansweeperConnectionStatus status,
    required Widget child,
  }) {
    return _wrapOptionalTooltip(
      message: lansweeperConnectionBlockReason(status),
      child: child,
    );
  }

  Widget _connectionAwareIcon({
    required LansweeperConnectionStatus status,
    required IconData icon,
  }) {
    if (status is LansweeperConnectionChecking) {
      return const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    return Icon(icon);
  }

  Future<void> hydrateTicketSubmitFormPrefs() async {
    try {
      await ref
          .read(lansweeperTicketSubmitConfigProvider.notifier)
          .hydrationFuture;
    } catch (_) {}
    if (!mounted) return;
    if (!ref
        .read(lansweeperTicketSubmitConfigProvider)
        .rememberFormSelections) {
      return;
    }

    final prefs = await LansweeperTicketFormPrefs.load();
    if (!mounted || prefs == null) return;
    setState(() {
      customFieldValues
        ..clear()
        ..addAll(prefs.customFieldValues);
      final state = prefs.ticketState;
      if (state != null) selectedTicketState = state;
    });
  }

  Future<void> persistTicketSubmitFormPrefs() async {
    final config = ref.read(lansweeperTicketSubmitConfigProvider);
    if (!config.rememberFormSelections) return;
    await LansweeperTicketFormPrefs(
      customFieldValues: Map<String, String>.from(customFieldValues),
      ticketState: selectedTicketState ?? config.defaultTicketState,
    ).save();
  }

  @override
  void dispose() {
    // Επαναφορά και όχι μηδενισμός: η θέση είναι ΜΙΑ και καθολική, οπότε ένας
    // δεύτερος ανεκτικός διάλογος (χάρτης κτιρίου) δεν πρέπει να χάσει τη δική
    // του συνθήκη επειδή έκλεισε αυτός εδώ.
    appModalRouteTracker.refreshTolerantWhile = _previousRefreshTolerance;
    aiSuggestTicker?.cancel();
    aiCooldownTicker?.cancel();
    aiSuggestStopwatch.stop();
    aiSuggestClient?.close();
    lansweeperSettingsDebounceTimer?.cancel();
    _lansweeperApiUrlSub?.close();
    _lansweeperTicketFormUrlSub?.close();
    _lansweeperTicketViewUrlSub?.close();
    _lansweeperApiKeySub?.close();
    _lansweeperAgentUsernameSub?.close();
    _geminiApiKeySub?.close();
    _geminiPromptTemplateSub?.close();
    _geminiEndpointSub?.close();
    _geminiPrimaryModelSub?.close();
    _geminiFallbackModelSub?.close();
    lansweeperApiUrlController.dispose();
    lansweeperTicketFormUrlController.dispose();
    lansweeperTicketViewUrlController.dispose();
    lansweeperApiKeyController.dispose();
    lansweeperAgentUsernameController.dispose();
    geminiApiKeyController.dispose();
    aiPromptTemplateController.dispose();
    geminiEndpointController.dispose();
    geminiPrimaryModelController.dispose();
    geminiFallbackModelController.dispose();
    titleController.dispose();
    notesController.removeListener(_onFormTextChanged);
    notesController.dispose();
    solutionController.removeListener(_onFormTextChanged);
    solutionController.dispose();
    super.dispose();
  }

  Widget _wrapOptionalTooltip({required Widget child, String? message}) {
    if (message == null || message.isEmpty) return child;
    return Tooltip(message: message, child: child);
  }

  bool _canSetSelectedToState(
    List<ReportCallItem> selected,
    String targetState,
  ) {
    if (selected.isEmpty) return false;
    final states = selected
        .map(LansweeperReportItemMapper.normalizedLansweeperState)
        .toSet();
    if (states.length > 1) return true;
    return states.single != targetState;
  }

  String? _disabledStateButtonTooltip(
    List<ReportCallItem> selected,
    String targetState, {
    required bool isLoading,
  }) {
    if (isLoading) return 'Αναμονή λειτουργίας Lansweeper…';
    if (selected.isEmpty) {
      return 'Επιλέξτε μία ή περισσότερες κλήσεις';
    }
    final states = selected
        .map(LansweeperReportItemMapper.normalizedLansweeperState)
        .toSet();
    if (states.length > 1) return null;
    if (states.single != targetState) return null;
    return switch (targetState) {
      LansweeperSyncState.excluded =>
        'Όλες οι επιλεγμένες είναι ήδη εξαιρεσμένες',
      LansweeperSyncState.unsent =>
        'Όλες οι επιλεγμένες είναι ήδη ακαταχώρητες',
      LansweeperSyncState.sent => 'Όλες οι επιλεγμένες είναι ήδη καταχωρημένες',
      _ => null,
    };
  }

  Widget _buildLansweeperStateButton({
    required List<ReportCallItem> selected,
    required bool isLoading,
    required String targetState,
    required String label,
    required Future<void> Function() onPressed,
    bool allowWhen = true,
    String? blockedTooltip,
  }) {
    final baseEnabled =
        !isLoading && _canSetSelectedToState(selected, targetState);
    final enabled = baseEnabled && allowWhen;
    final tooltip = !allowWhen && blockedTooltip != null
        ? blockedTooltip
        : _disabledStateButtonTooltip(
            selected,
            targetState,
            isLoading: isLoading,
          );
    final button = OutlinedButton(
      onPressed: enabled ? () => unawaited(onPressed()) : null,
      child: Text(label),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip, child: button);
  }

  /// Η κάρτα των ενεργειών: τι κάνει η αποστολή τώρα, και τα κουμπιά της.
  ///
  /// Όλα τα κουμπιά σε **μία** γραμμή, με ό,τι χρησιμοποιείται σπάνια στο
  /// μενού «⋮»: η «Αντιγραφή & Άνοιγμα Lansweeper» κρατούσε την πιο εμφανή
  /// θέση της οθόνης — κάτω δεξιά, δίπλα στο «Κλείσιμο» — για μια ενέργεια που
  /// γίνεται ελάχιστες φορές.
  Widget _buildActionsCard({
    required List<ReportCallItem> selected,
    required ReportCallItem? primarySelected,
    required AsyncValue<void> syncState,
    required LansweeperConnectionStatus connectionStatus,
    required bool connectionReady,
    required bool canImmediateApiSubmit,
    required String? immediateSubmitBlockReason,
    required bool canResubmitApi,
    required bool isPrimaryRegistered,
    required bool isPrimaryFailed,
    required bool canOpenTicketForm,
    required String ticketFormUrl,
    required bool promptPreviewEnabled,
    required String? promptPreviewTooltip,
    required VoidCallback onPreviewPrompt,
  }) {
    final submitting = ref.watch(
      lansweeperSubmitProgressProvider.select((p) => p.isRunning),
    );
    final selectedCallId = primarySelected?.call.id;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LansweeperSubmitStatusBar(
              connection: connectionStatus,
              selectedCallId: selectedCallId,
            ),
            const SizedBox(height: 10),
            // Μία γραμμή, σμικρυμένη αν δεν χωράει, αντί για αναδίπλωση: τα
            // κουμπιά δεν επιτρέπεται να αλλάζουν γραμμή ανάλογα με το αν
            // φαίνεται η «Επαναϋποβολή» — η μνήμη του χεριού είναι μισή
            // ταχύτητα στη δουλειά.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _wrapOptionalTooltip(
                    // Η ίδια απόφαση κρίνει και το κλείδωμα και την εξήγηση:
                    // κανένα πάτημα δεν μένει αναπάντητο.
                    message: immediateSubmitBlockReason,
                    child: FilledButton.icon(
                      onPressed:
                          canImmediateApiSubmit && primarySelected != null
                          ? () => unawaited(
                              registrationFlow.submitSelected(
                                primarySelected,
                                selected,
                                resubmit: false,
                              ),
                            )
                          : null,
                      icon: submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : _connectionAwareIcon(
                              status: connectionStatus,
                              icon: Icons.cloud_upload_rounded,
                            ),
                      label: submitting
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('Αποστολή…'),
                                const SizedBox(width: 6),
                                LansweeperSubmitElapsed(
                                  builder: (context, elapsed) =>
                                      LansweeperElapsedText(
                                        milliseconds: elapsed,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium,
                                      ),
                                ),
                              ],
                            )
                          : const Text('Άμεση Καταχώρηση'),
                    ),
                  ),
                  if (isPrimaryFailed) ...[
                    const SizedBox(width: 8),
                    _wrapLansweeperConnectionTooltip(
                      status: connectionStatus,
                      child: OutlinedButton.icon(
                        onPressed: canResubmitApi && primarySelected != null
                            ? () => unawaited(
                                registrationFlow.submitSelected(
                                  primarySelected,
                                  selected,
                                  resubmit: true,
                                ),
                              )
                            : null,
                        icon: _connectionAwareIcon(
                          status: connectionStatus,
                          icon: Icons.refresh_rounded,
                        ),
                        label: const Text('Επαναϋποβολή'),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: (primarySelected != null && !syncState.isLoading)
                        ? () => registrationFlow.manualMark(primarySelected)
                        : null,
                    icon: const Icon(Icons.edit_note_rounded),
                    label: const Text('Χειροκίνητη'),
                  ),
                  const SizedBox(width: 8),
                  _buildLansweeperStateButton(
                    selected: selected,
                    isLoading: syncState.isLoading,
                    targetState: LansweeperSyncState.excluded,
                    label: 'Εξαίρεση',
                    allowWhen: !isPrimaryRegistered,
                    blockedTooltip: 'Η κλήση είναι ήδη καταχωρημένη',
                    onPressed: () => registrationFlow.setStateForAllSelected(
                      selected,
                      LansweeperSyncState.excluded,
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Το «Ακαταχώρητη» έφυγε από εδώ: η αναφορά δείχνει πλέον
                  // μόνο την ουρά, οπότε το κουμπί θα ήταν μονίμως ανενεργό.
                  // Η επαναφορά σε ακαταχώρητη γίνεται από το Ιστορικό.
                  _buildLansweeperStateButton(
                    selected: selected,
                    isLoading: syncState.isLoading,
                    targetState: LansweeperSyncState.sent,
                    label: 'Καταχωρημένη',
                    onPressed: () => registrationFlow.setStateForAllSelected(
                      selected,
                      LansweeperSyncState.sent,
                    ),
                  ),
                  const SizedBox(width: 4),
                  _buildOverflowMenu(
                    selected: selected,
                    connectionReady: connectionReady,
                    canOpenTicketForm: canOpenTicketForm,
                    ticketFormUrl: ticketFormUrl,
                    promptPreviewEnabled: promptPreviewEnabled,
                    promptPreviewTooltip: promptPreviewTooltip,
                    onPreviewPrompt: onPreviewPrompt,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Οι σπάνιες ενέργειες, μαζεμένες πίσω από ένα «⋮».
  Widget _buildOverflowMenu({
    required List<ReportCallItem> selected,
    required bool connectionReady,
    required bool canOpenTicketForm,
    required String ticketFormUrl,
    required bool promptPreviewEnabled,
    required String? promptPreviewTooltip,
    required VoidCallback onPreviewPrompt,
  }) {
    final hasSelection = selected.isNotEmpty;
    final hasFormText =
        titleController.text.trim().isNotEmpty ||
        notesController.text.trim().isNotEmpty ||
        solutionController.text.trim().isNotEmpty;
    final canCopyAndOpen =
        (hasSelection || hasFormText) && canOpenTicketForm && connectionReady;
    final totalSelectedSeconds = selected.fold<int>(
      0,
      (sum, item) => sum + item.durationSeconds,
    );

    return PopupMenuButton<String>(
      tooltip: 'Περισσότερες ενέργειες',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (value) {
        switch (value) {
          case 'copy_open':
            browserFlow.copyAndOpen(
              ticketFormUrl: ticketFormUrl,
              selected: selected,
              durationSeconds: hasSelection ? totalSelectedSeconds : null,
            );
          case 'preview_prompt':
            onPreviewPrompt();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          value: 'copy_open',
          enabled: canCopyAndOpen,
          child: const ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.open_in_new_rounded),
            title: Text('Αντιγραφή & Άνοιγμα Lansweeper'),
          ),
        ),
        PopupMenuItem<String>(
          value: 'preview_prompt',
          enabled: promptPreviewEnabled,
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.article_outlined),
            title: const Text('Προεπισκόπηση προτροπής'),
            subtitle: promptPreviewEnabled || promptPreviewTooltip == null
                ? null
                : Text(promptPreviewTooltip),
          ),
        ),
      ],
    );
  }

  /// Υπάρχουν κλήσεις στο διάστημα, αλλά το φίλτρο κατάστασης τις έκοψε όλες.
  ///
  /// Ξεχωριστό μήνυμα από το «καμία κλήση στο διάστημα»: εκεί φταίει το
  /// διάστημα, εδώ το φίλτρο — και η διέξοδος είναι άλλη.
  /// Ο τίτλος του διαλόγου: η λαβή συρσίματος και το κουμπί ρυθμίσεων.
  ///
  /// Λαβή είναι **μόνο** ο τίτλος — το κουμπί μένει έξω της, ώστε το πάτημά του
  /// να μη διαβάζεται ως σύρσιμο.
  Widget _buildDialogTitle(Widget titleHandle) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: titleHandle),
        CompactTooltip(
          message: 'Ρυθμίσεις Lansweeper (API, φόρμα, πράκτορας, αυτόματη σύνδεση Help Desk)',
          child: IconButton(
            padding: const EdgeInsets.all(4),
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            onPressed: () {
              unawaited(settingsFlow.openConnectionSettingsDialog());
            },
            icon: AppAssetImage(
              assetPath: 'assets/lansweeper_settings.png',
              height: 28,
              width: 28,
              filterQuality: FilterQuality.medium,
              fallbackIcon: Icons.settings,
            ),
          ),
        ),
      ],
    );
  }

  /// Η αριστερή στήλη: οι κλήσεις του διαστήματος, ανά καλούντα ή ανά ημέρα.
  ///
  /// Ό,τι χρειάζεται το ξαναρωτά με `ref.watch` — καλείται μέσα στην ίδια
  /// ζωγραφική με το `build`, οπότε η παρακολούθηση είναι η ίδια.
  Widget _buildCallsColumn(BuildContext context, _ReportViewData data) {
    return Expanded(
      flex: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Η αλλαγή προβολής αλλάζει μόνο τη σειρά της λίστας: οι επιλεγμένες
          // κλήσεις και ό,τι γράφτηκε στη φόρμα μένουν όπως ήταν.
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<LansweeperReportGrouping>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(
                  value: LansweeperReportGrouping.byCaller,
                  icon: Icon(Icons.people_outline),
                  label: Text('Ανά υπάλληλο'),
                ),
                ButtonSegment(
                  value: LansweeperReportGrouping.byDay,
                  icon: Icon(Icons.calendar_today_outlined),
                  label: Text('Ανά ημέρα'),
                ),
              ],
              selected: {data.grouping},
              onSelectionChanged: (selection) => runBackgroundTask(
                ref
                    .read(lansweeperReportGroupingProvider.notifier)
                    .select(selection.single),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Επιλεγμένες: ${data.selected.length} | '
            'Σύνολο διάρκειας: '
            '${LansweeperReportItemMapper.totalDurationLabel(data.totalSelectedSeconds)}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Expanded(
            child: LansweeperReportCallList(
              grouped: data.groupedRows,
              grouping: data.grouping,
              selectedKeys: selectedKeys,
              totalDurationLabel: LansweeperReportItemMapper.totalDurationLabel,
              ticketViewUrlTemplate: data.ticketViewUrl,
              isSyncLoading: data.syncState.isLoading,
              ticketLinkEnabled: data.connectionReady,
              onToggleGroup: (groupItems, checked) {
                selectionFlow.toggleGroup(
                  groupItems.map((row) => data.itemByKey[row.key]!).toList(),
                  checked,
                );
              },
              onToggleItem: (row, checked) {
                selectionFlow.toggleItem(data.itemByKey[row.key]!, checked);
              },
              onBadgePressed: (row) {
                unawaited(
                  registrationFlow.toggleRegistrationFromBadge(
                    data.itemByKey[row.key]!,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Η δεξιά στήλη: η φόρμα του ticket, οι ενέργειες και οι σύνδεσμοι.
  Widget _buildFormColumn(BuildContext context, _ReportViewData data) {
    return Expanded(
      flex: 3,
      child: SingleChildScrollView(
        // Κενό δεξιά ώστε η μπάρα κύλησης να μην
        // πέφτει πάνω στα πεδία και στη λαβή τους.
        padding: const EdgeInsetsDirectional.only(end: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LansweeperSyncForm(
              titleController: titleController,
              notesController: notesController,
              solutionController: solutionController,
              autoParties: data.autoParties,
              requesterCandidates:
                  data.ticketParties?.requester.isChoosable ?? false
                  ? data.ticketParties!.requester.candidates
                  : const [],
              selectedRequesterUsername: data.effectiveRequester,
              referenceDomain: data.requesterReferenceDomain,
              onRequesterChanged: (value) =>
                  setState(() => selectedRequesterUsername = value),
              requesterSearch: searchLansweeperRequesterInCatalog,
              config: data.ticketConfig,
              customFieldValues: customFieldValues,
              onCustomFieldChanged: (id, value) =>
                  setState(() => customFieldValues[id] = value),
              ticketState:
                  selectedTicketState ?? data.ticketConfig.defaultTicketState,
              onTicketStateChanged: (value) =>
                  setState(() => selectedTicketState = value),
              isSuggesting: aiSuggestRunning,
              suggestModelLabel: aiSuggestRunning ? aiCurrentModel : null,
              suggestElapsedSeconds: aiSuggestRunning
                  ? aiSuggestElapsedSeconds
                  : null,
              cooldownRemainingSeconds: data.aiCooldownActive
                  ? data.aiCooldownSeconds
                  : null,
              cooldownModelLabel: data.aiCooldownActive
                  ? aiCooldownModel
                  : null,
              onCancelAutoResubmit: data.aiCooldownActive && aiAutoResubmitArmed
                  ? aiFlow.cancelAiAutoResubmit
                  : null,
              suggestDisabledTooltip: data.aiSuggestTooltip,
              onSuggest: data.aiSuggestEnabled
                  ? () => unawaited(aiFlow.suggestWithAi(data.selected))
                  : null,
              onEditPromptTemplate: () =>
                  unawaited(settingsFlow.openAiPromptTemplateEditorDialog()),
              saveAsKnowledgeDisabledTooltip: knowledgeFlow.saveDisabledReason(
                data.selected,
              ),
              onSaveAsKnowledge:
                  knowledgeFlow.saveDisabledReason(data.selected) == null
                  ? () =>
                        unawaited(knowledgeFlow.saveAsKnowledge(data.selected))
                  : null,
              textSaveTargets: [
                LansweeperTextSaveTarget(
                  label: 'Αποθήκευση στην κλήση',
                  message:
                      'Γράφει το κείμενο πάνω στην κλήση, χωρίς να '
                      'δημιουργήσει αίτημα — η κλήση μένει ακαταχώρητη',
                  // Ερώτημα, όχι στιγμιότυπο: το κουμπί
                  // ξαναρωτά σε κάθε πληκτρολόγηση.
                  disabledReason: () =>
                      callSaveFlow.saveDisabledReason(data.selected),
                  onSave: () =>
                      runBackgroundTask(callSaveFlow.saveToCall(data.selected)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _buildActionsCard(
              selected: data.selected,
              primarySelected: data.primarySelected,
              syncState: data.syncState,
              connectionStatus: data.connectionStatus,
              connectionReady: data.connectionReady,
              canImmediateApiSubmit: data.canImmediateApiSubmit,
              immediateSubmitBlockReason: data.immediateSubmitBlockReason,
              canResubmitApi: data.canResubmitApi,
              isPrimaryRegistered: data.isPrimaryRegistered,
              isPrimaryFailed: data.isPrimaryFailed,
              canOpenTicketForm: data.canOpenTicketForm,
              ticketFormUrl: data.ticketFormUrl,
              promptPreviewEnabled: data.promptPreviewEnabled,
              promptPreviewTooltip: data.promptPreviewTooltip,
              onPreviewPrompt: () =>
                  unawaited(aiFlow.showAiPromptPreview(data.selected)),
            ),
            const SizedBox(height: 10),
            LansweeperSubmitStepsPanel(selectedCallId: data.selectedCallId),
            const SizedBox(height: 10),
            data.linksAsync.when(
              loading: () => const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
              error: (e, _) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'Σφάλμα ιστορικού: ${humanizeUserFacingError(e)}',
                  ),
                ),
              ),
              data: (links) => SyncHistoryList(links: links),
            ),
          ],
        ),
      ),
    );
  }

  /// Το σώμα της αναφοράς όταν οι κλήσεις έχουν φορτώσει.
  ///
  /// Ζούσε ως κλειστούρα μέσα στο δέντρο, σε εσοχή 28 επιπέδων: στο βάθος της
  /// μια γραμμή χωρούσε τρεις λέξεις, και για να βρεθεί το σημείο μιας αλλαγής
  /// έπρεπε να διαβαστούν εκατό γραμμές. Ό,τι χρειάζεται από τις ρυθμίσεις το
  /// **ξαναρωτά** με `ref.watch` αντί να το κουβαλά ως παράμετρο — η κλήση
  /// γίνεται μέσα στην ίδια ζωγραφική, οπότε η παρακολούθηση είναι η ίδια.
  Widget _buildLoadedReport(
    BuildContext context,
    List<CallModel> calls,
    String reportRangeTitle,
  ) {
    final syncState = ref.watch(lansweeperSyncProvider);
    final connectionStatus = ref.watch(lansweeperConnectionProbeProvider);
    final geminiApiKey = ref.watch(geminiApiKeyProvider);
    final ticketConfig = ref.watch(lansweeperTicketSubmitConfigProvider);
    final lansweeperApiUrl = ref.watch(lansweeperApiUrlProvider);
    final lansweeperTicketFormUrl = ref.watch(lansweeperTicketFormUrlProvider);
    final lansweeperTicketViewUrl = ref.watch(lansweeperTicketViewUrlProvider);
    final connectionReady = _connectionReady(connectionStatus);
    final canSubmitToApi = LansweeperUrlRules.isApiEndpointUrl(
      lansweeperApiUrl,
    );
    final canOpenTicketForm = LansweeperUrlRules.isBrowserLaunchableUrl(
      lansweeperTicketFormUrl,
    );

    final allItems = LansweeperReportItemMapper.toItems(calls);
    final items = selectionFlow.filterReportItems(allItems);
    final grouping =
        ref.watch(lansweeperReportGroupingProvider).value ??
        LansweeperReportGrouping.byCaller;
    final grouped = grouping == LansweeperReportGrouping.byDay
        ? LansweeperReportItemMapper.groupByDay(items, now: DateTime.now())
        : LansweeperReportItemMapper.groupByCaller(items);
    final groupedRows = LansweeperReportItemMapper.groupedRowData(
      grouped,
      grouping: grouping,
    );
    final itemByKey = {for (final item in items) item.key: item};
    final selected = items.where((e) => selectedKeys.contains(e.key)).toList();
    final primarySelected = selectionFlow.primarySelectedItem(items);
    final isPrimaryRegistered =
        primarySelected != null &&
        LansweeperReportItemMapper.isRegisteredCall(primarySelected);
    final isPrimaryFailed =
        primarySelected != null &&
        LansweeperReportItemMapper.isFailedCall(primarySelected);
    // ΜΙΑ απόφαση για το κλείδωμα και την εξήγησή του: ό,τι εμποδίζει το κουμπί
    // το λέει και η υπόδειξη πάνω του.
    final immediateSubmitBlockReason = lansweeperImmediateSubmitBlockReason(
      hasSelection: primarySelected != null,
      isRegistered: isPrimaryRegistered,
      apiUrlValid: canSubmitToApi,
      connection: connectionStatus,
      busy: syncState.isLoading,
    );
    final canImmediateApiSubmit = immediateSubmitBlockReason == null;
    final canResubmitApi = canImmediateApiSubmit && isPrimaryFailed;
    if (primarySelected != null && selected.isNotEmpty) {
      aiFlow.prefillForm(primarySelected, selected);
    }
    final totalSelectedSeconds = selected.fold<int>(
      0,
      (sum, item) => sum + item.durationSeconds,
    );
    final selectedCallId = primarySelected?.call.id;
    final geminiKeyReady = geminiApiKey.trim().isNotEmpty;
    final aiCooldownActive = aiFlow.isAiCooldownActive;
    final aiCooldownSeconds = aiFlow.aiCooldownRemainingSeconds;
    final aiSuggestEnabled =
        selected.isNotEmpty &&
        geminiKeyReady &&
        !aiSuggestRunning &&
        !aiCooldownActive;
    final aiSuggestTooltip = selected.isEmpty
        ? 'Επιλέξτε κλήση'
        : !geminiKeyReady
        ? 'Ορίστε Gemini API key στις ρυθμίσεις'
        : aiCooldownActive
        ? 'Αναμένεται διαθεσιμότητα ποσόστωσης'
        : null;
    final promptPreviewEnabled =
        selected.isNotEmpty && !aiSuggestRunning && !aiCooldownActive;
    final promptPreviewTooltip = selected.isEmpty
        ? 'Επιλέξτε κλήση'
        : aiSuggestRunning
        ? 'Περιμένετε την ολοκλήρωση της πρότασης'
        : null;
    final linksAsync = selectedCallId != null
        ? ref.watch(callExternalLinksProvider(selectedCallId))
        : const AsyncData<List<Map<String, dynamic>>>(<Map<String, dynamic>>[]);
    // Τι θα μπει αυτόματα στο ticket (αιτών,
    // εξοπλισμός) — null όσο φορτώνει ή χωρίς επιλογή,
    // οπότε η γραμμή απλώς δεν εμφανίζεται. Το κλειδί
    // κρατά ΟΛΕΣ τις επιλεγμένες κλήσεις: ο αιτών
    // μπορεί να προκύψει από τμήμα οποιασδήποτε.
    final selectedCallIdsKey = selected
        .map((entry) => entry.call.id)
        .whereType<int>()
        .join(',');
    final ticketParties = selectedCallIdsKey.isEmpty
        ? null
        : ref.watch(lansweeperTicketPartiesProvider(selectedCallIdsKey)).value;
    final effectiveRequester =
        (selectedRequesterUsername ??
                ticketParties?.requester.selectedUsername ??
                '')
            .trim();
    final autoParties = ticketParties == null
        ? null
        : (
            requester: effectiveRequester.isEmpty ? null : effectiveRequester,
            asset: ticketParties.asset,
          );

    // Μέτρο σύγκρισης για τις πορτοκαλί υποψίες
    // τομέα: πράκτορας (αν είναι τομέας\όνομα),
    // αλλιώς ο πλειοψηφικός τομέας του καταλόγου.
    final requesterReferenceDomain = lansweeperReferenceDomain(
      agent: LansweeperAgentIdentity.read(
        ref.read(lansweeperAgentUsernameProvider),
      ),
      knownIdentities: [
        for (final user in LookupService.instance.users)
          user.lansweeperUsername ?? '',
        for (final department in LookupService.instance.departments)
          ...decodeLansweeperAccounts(department.lansweeperUsernames)
              .map((account) => account.username),
      ],
    );

    if (allItems.isEmpty) {
      return _buildNoCallsInRangeEmptyState(context, reportRangeTitle);
    }
    if (items.isEmpty) {
      return _buildNoCallsInFilterEmptyState(context);
    }

    final data = _ReportViewData(
      groupedRows: groupedRows,
      grouping: grouping,
      itemByKey: itemByKey,
      selected: selected,
      primarySelected: primarySelected,
      totalSelectedSeconds: totalSelectedSeconds,
      selectedCallId: selectedCallId,
      isPrimaryRegistered: isPrimaryRegistered,
      isPrimaryFailed: isPrimaryFailed,
      canImmediateApiSubmit: canImmediateApiSubmit,
      immediateSubmitBlockReason: immediateSubmitBlockReason,
      canResubmitApi: canResubmitApi,
      syncState: syncState,
      connectionStatus: connectionStatus,
      connectionReady: connectionReady,
      canOpenTicketForm: canOpenTicketForm,
      ticketFormUrl: lansweeperTicketFormUrl,
      ticketViewUrl: lansweeperTicketViewUrl,
      ticketConfig: ticketConfig,
      aiCooldownActive: aiCooldownActive,
      aiCooldownSeconds: aiCooldownSeconds,
      aiSuggestEnabled: aiSuggestEnabled,
      aiSuggestTooltip: aiSuggestTooltip,
      promptPreviewEnabled: promptPreviewEnabled,
      promptPreviewTooltip: promptPreviewTooltip,
      linksAsync: linksAsync,
      ticketParties: ticketParties,
      effectiveRequester: effectiveRequester,
      autoParties: autoParties,
      requesterReferenceDomain: requesterReferenceDomain,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildCallsColumn(context, data),
        const SizedBox(width: 10),
        _buildFormColumn(context, data),
      ],
    );
  }

  OwnerFilter get _ownerFilter =>
      ref.watch(lansweeperReportOwnerFilterProvider).value ??
      OwnerFilter.everyone;

  /// Η συμβουλή της άδειας λίστας για τα φίλτρα που ισχύουν τώρα· `null`
  /// όσο δεν έχει απαντήσει ακόμη αν άλλοι χρήστες έχουν εκκρεμότητες —
  /// καλύτερα καμία πρόταση παρά μια λάθος που αλλάζει μετά από λίγο.
  LansweeperEmptyListAdvice? _emptyListAdvice() {
    final owner = _ownerFilter;
    final othersHaveQueued = owner.isEveryone
        ? false
        : ref.watch(lansweeperReportOthersQueuedProvider).value;
    if (othersHaveQueued == null) return null;
    return lansweeperEmptyListAdvice(
      range: ref.watch(lansweeperReportScopeProvider).range,
      everyone: owner.isEveryone,
      othersHaveQueued: othersHaveQueued,
    );
  }

  static const _tryAllTime =
      'Δοκιμάστε το διάστημα «Όλο το ιστορικό» παραπάνω.';

  /// «Φαίνεται πως ο χρήστης 👤 Όνομα δεν έχει ακαταχώρητες κλήσεις…» — με
  /// το εικονίδιο και το όνομα όπως στο φίλτρο χρήστη.
  Widget _ownerHasNoneText(TextStyle? style) {
    final name = OwnerFilterOption.labelFor(
      ref.watch(callOwnerOptionsProvider).value ?? const [],
      _ownerFilter,
    );
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          const TextSpan(text: 'Φαίνεται πως ο χρήστης '),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(Icons.person_outline, size: 18, color: style?.color),
          ),
          TextSpan(
            text: ' $name',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const TextSpan(
            text:
                ' δεν έχει ακαταχώρητες κλήσεις σε αυτό το διάστημα.\n'
                'Δοκιμάστε κάποιον άλλο χρήστη ή το «Όλοι».',
          ),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }

  Widget _buildNoCallsInFilterEmptyState(BuildContext context) {
    final advice = _emptyListAdvice();
    final style = Theme.of(context).textTheme.bodyLarge
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: advice == LansweeperEmptyListAdvice.otherUsers
            ? _ownerHasNoneText(style)
            : Text(
                'Όλες οι κλήσεις αυτού του διαστήματος είναι ήδη '
                'καταχωρημένες ή εξαιρεσμένες.'
                '${advice == LansweeperEmptyListAdvice.allTime ? '\n$_tryAllTime' : ''}',
                style: style,
                textAlign: TextAlign.center,
              ),
      ),
    );
  }

  Widget _buildNoCallsInRangeEmptyState(
    BuildContext context,
    String reportRangeTitle,
  ) {
    final theme = Theme.of(context);
    final advice = _emptyListAdvice();
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.event_busy_outlined,
              size: 48,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text(
              'Δεν βρέθηκαν κλήσεις',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            if (advice == LansweeperEmptyListAdvice.otherUsers) ...[
              _ownerHasNoneText(style),
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: () => ref
                    .read(lansweeperReportOwnerFilterProvider.notifier)
                    .select(OwnerFilter.everyone),
                icon: const Icon(Icons.groups_outlined),
                label: const Text('Δείξε όλων των χρηστών'),
              ),
            ] else
              Text(
                'Στο εύρος «$reportRangeTitle» δεν υπάρχουν κλήσεις.'
                '${advice == LansweeperEmptyListAdvice.allTime ? '\n\n$_tryAllTime' : ''}',
                style: style,
                textAlign: TextAlign.center,
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final callsAsync = ref.watch(lansweeperReportCallsProvider);
    final scope = ref.watch(lansweeperReportScopeProvider);
    final dashboardFilter = ref.watch(dashboardFilterProvider);
    final statsAsync = ref.watch(dashboardStatsProvider);
    final String reportRangeTitle =
        scope.label ??
        statsAsync.when(
          loading: () =>
              dashboardFilter.dateFrom == null && dashboardFilter.dateTo == null
              ? 'Όλες: …'
              : dashboardFilter.kpiTotalCallsRangeTitle(),
          error: (_, _) => dashboardFilter.lansweeperReportRangeTitle(),
          data: (stats) => dashboardFilter.lansweeperReportRangeTitle(
            historyDateFrom: stats.historyDateFrom,
            historyDateTo: stats.historyDateTo,
          ),
        );
    // Το πλήθος της ουράς λέει τη μισή ιστορία μόνο του: «0 από 0» σημαίνει
    // άδειο διάστημα, «0 από 12» σημαίνει τελειωμένη δουλειά.
    final queuedCount = callsAsync.maybeWhen(
      data: (calls) => calls
          .where((call) => LansweeperSyncState.isQueued(call.lansweeperState))
          .length,
      orElse: () => null,
    );
    final callsInRange = callsAsync.maybeWhen(
      data: (calls) => calls.length,
      orElse: () => null,
    );

    return DialogSnackbarScope(
      messengerKey: dialogMessengerKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            // Λαβή συρσίματος είναι μόνο ο τίτλος· το κουμπί ρυθμίσεων μένει
            // έξω από αυτήν ώστε το πάτημά του να μη διαβάζεται ως σύρσιμο.
            child: DraggableDialogShell(
              title: Text(
                'Αναφορά Lansweeper · $reportRangeTitle',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              builder: (titleHandle) => AlertDialog(
                title: _buildDialogTitle(titleHandle),
                content: SizedBox(
                  width: 900,
                  height: 560,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LansweeperReportRangeBar(
                        scope: scope,
                        onSelect: _selectRange,
                        trailing: OwnerFilterChip(
                          tooltip: 'Ποιος κατέγραψε την κλήση',
                          options:
                              ref.watch(callOwnerOptionsProvider).value ??
                              const [],
                          current:
                              ref
                                  .watch(lansweeperReportOwnerFilterProvider)
                                  .value ??
                              OwnerFilter.everyone,
                          onSelected: (value) => ref
                              .read(
                                lansweeperReportOwnerFilterProvider.notifier,
                              )
                              .select(value),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          lansweeperQueueSummary(
                            queued: queuedCount,
                            inRange: callsInRange,
                            rangeTitle: reportRangeTitle,
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Expanded(
                        child: callsAsync.when(
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (e, _) => Center(
                            child: Text(
                              'Σφάλμα φόρτωσης κλήσεων: ${humanizeUserFacingError(e)}',
                            ),
                          ),
                          data: (calls) => _buildLoadedReport(
                            context,
                            calls,
                            reportRangeTitle,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Κλείσιμο'),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 20,
            bottom: 20,
            child: SafeArea(
              child: QuickCallFloatingButton(
                place: QuickCallFabPlace.lansweeperReport,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ό,τι υπολογίζεται **μία** φορά ανά ζωγραφική και χρειάζονται οι στήλες.
///
/// Υπήρχε ως εικοσιοκτώ τοπικές μεταβλητές μέσα σε μια κλειστούρα 374 γραμμών.
/// Όσο ζούσαν εκεί, καμία ενότητα του δέντρου δεν μπορούσε να βγει χωρίς να
/// κουβαλήσει εικοσιοκτώ παραμέτρους μαζί της — γι' αυτό δεν είχε βγει καμία.
class _ReportViewData {
  const _ReportViewData({
    required this.groupedRows,
    required this.grouping,
    required this.itemByKey,
    required this.selected,
    required this.primarySelected,
    required this.totalSelectedSeconds,
    required this.selectedCallId,
    required this.isPrimaryRegistered,
    required this.isPrimaryFailed,
    required this.canImmediateApiSubmit,
    required this.immediateSubmitBlockReason,
    required this.canResubmitApi,
    required this.syncState,
    required this.connectionStatus,
    required this.connectionReady,
    required this.canOpenTicketForm,
    required this.ticketFormUrl,
    required this.ticketViewUrl,
    required this.ticketConfig,
    required this.aiCooldownActive,
    required this.aiCooldownSeconds,
    required this.aiSuggestEnabled,
    required this.aiSuggestTooltip,
    required this.promptPreviewEnabled,
    required this.promptPreviewTooltip,
    required this.linksAsync,
    required this.ticketParties,
    required this.effectiveRequester,
    required this.autoParties,
    required this.requesterReferenceDomain,
  });

  // ── Οι κλήσεις και η επιλογή ───────────────────────────────────────────────
  final Map<String, List<LansweeperReportCallRowData>> groupedRows;
  final LansweeperReportGrouping grouping;
  final Map<String, ReportCallItem> itemByKey;
  final List<ReportCallItem> selected;
  final ReportCallItem? primarySelected;
  final int totalSelectedSeconds;
  final int? selectedCallId;

  // ── Τι επιτρέπει η κατάσταση της κύριας επιλογής ───────────────────────────
  final bool isPrimaryRegistered;
  final bool isPrimaryFailed;
  final bool canImmediateApiSubmit;

  /// Γιατί δεν επιτρέπεται· `null` όταν επιτρέπεται. Ίδια πηγή με το παραπάνω.
  final String? immediateSubmitBlockReason;
  final bool canResubmitApi;

  // ── Η σύνδεση με το Lansweeper ─────────────────────────────────────────────
  final AsyncValue<void> syncState;
  final LansweeperConnectionStatus connectionStatus;
  final bool connectionReady;
  final bool canOpenTicketForm;
  final String ticketFormUrl;
  final String ticketViewUrl;
  final LansweeperTicketSubmitConfig ticketConfig;

  // ── Η τεχνητή νοημοσύνη και η αναμονή ποσόστωσης ───────────────────────────
  final bool aiCooldownActive;

  /// `null` όταν δεν τρέχει αναμονή ποσόστωσης.
  final int? aiCooldownSeconds;
  final bool aiSuggestEnabled;
  final String? aiSuggestTooltip;
  final bool promptPreviewEnabled;
  final String? promptPreviewTooltip;

  // ── Τα «πρόσωπα» του ticket και οι σύνδεσμοι ───────────────────────────────
  final AsyncValue<List<Map<String, dynamic>>> linksAsync;
  final LansweeperTicketParties? ticketParties;
  final String effectiveRequester;
  final ({String? requester, String? asset})? autoParties;
  final String? requesterReferenceDomain;
}
