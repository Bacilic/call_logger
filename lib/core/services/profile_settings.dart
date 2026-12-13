import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../config/app_config.dart';
import '../database/operator_settings_repository.dart';
import '../database/settings_repository.dart';
import '../models/operator.dart';
import 'current_operator.dart';
import 'settings_service.dart';

/// Από πού κληρονομεί ένα προσωπικό κλειδί την πρώτη του τιμή — η μετάβαση
/// από τον παλιό κόσμο (κοινά ή ανά μηχάνημα) στον νέο (ανά χρήστη).
enum ProfileSettingLegacySource {
  /// Χωρίς κληρονομιά: ξεκινά από τις προεπιλογές του καλούντα.
  none,

  /// **Γεννήθηκε προσωπικό.** Το κλειδί δεν υπήρχε πριν από τους χρήστες, άρα
  /// δεν έχει παλιά τιμή να κληρονομήσει — κανείς δεν χάνει τίποτα.
  ///
  /// Ξεχωριστό από το [none], που σημαίνει «δεν το σκέφτηκε κανείς»: ο έλεγχος
  /// του καταλόγου απαιτεί κάθε κλειδί να δηλώνει ρητά πού πατά, ώστε μια
  /// ξεχασμένη πηγή να μη γίνει σιωπηλά χαμένη ρύθμιση.
  bornPersonal,

  /// Η παλιά τιμή ζούσε στα ΚΟΙΝΑ (`app_settings`). Την κληρονομεί **μόνο ο
  /// διαχειριστής** — αυτός την όρισε· οι υπόλοιποι ξεκινούν καθαροί.
  sharedForAdmin,

  /// Η παλιά τιμή ζούσε στον ΥΠΟΛΟΓΙΣΤΗ. Την κληρονομεί όποιος καθίσει εκεί
  /// πρώτη φορά χωρίς δική του τιμή — κανείς δεν χάνει τη σημερινή του
  /// εμπειρία, και από εκεί και πέρα η ρύθμιση τον ακολουθεί.
  machine,
}

/// Δήλωση προσωπικού κλειδιού: το όνομά του και η πηγή κληρονομιάς του.
class ProfileSettingKey {
  const ProfileSettingKey(
    this.key, {
    this.legacySource = ProfileSettingLegacySource.none,
  });

  final String key;
  final ProfileSettingLegacySource legacySource;
}

/// **Η μία θέση** όπου δηλώνεται ποια κλειδιά είναι προσωπικά (εμβέλεια
/// ΠΡΟΦΙΛ). Δύο σημεία που απαντούν στο ίδιο ερώτημα κάποια μέρα θα
/// διαφωνήσουν σιωπηλά — γι' αυτό ο κατάλογος ζει μόνο εδώ.
///
/// Η μετακόμιση της Φάσης 2 γίνεται τμηματικά: κάθε κλειδί που γίνεται
/// προσωπικό προστίθεται εδώ και οι αναγνώστες/εγγραφείς του περνούν από το
/// [ProfileSettings]. Ό,τι δεν είναι εδώ, ζει ακόμη στην παλιά του θέση.
///
/// Κλειδί μπορεί και να **φύγει** από εδώ: το δέμα των αντιγράφων ασφαλείας
/// (`database_backup_settings_v1`) υπήρξε προσωπικό και επέστρεψε στα κοινά
/// στη Φάση 2 του μηχανισμού αντιγράφων — μία ρύθμιση της βάσης, κοινή για
/// όλους, ώστε ο εφεδρικός να εκτελεί ό,τι όρισε ο διαχειριστής. Τη μετάπτωση
/// της επιστροφής την κάνει η πύλη `ActiveBackupSettings`.
///
/// Έτσι έφυγαν και οι **ρυθμίσεις εκκρεμοτήτων** (`task_settings_config`, 17/09/2026):
/// ορίζουν πότε λήγει μια αναβολή, και η ημερομηνία γράφεται στην **κοινή**
/// εκκρεμότητα. Αν ο καθένας είχε δικό του ωράριο, το ίδιο κουμπί «Αναβολή» θα
/// έδινε άλλη ημερομηνία ανάλογα με το ποιος το πάτησε. Η ατομική δέσμευση της
/// `updateTaskSettingsConfig` υπάρχει ακριβώς γιατί η ρύθμιση είναι κοινή.
abstract final class ProfileSettingKeys {
  // ── Προτιμήσεις εμφάνισης ────────────────────────────────────────────────
  // Σήμερα ζουν στον υπολογιστή: όποιος πρωτοκαθίσει κληρονομεί ό,τι ίσχυε
  // εκεί, και από εκεί και πέρα οι προτιμήσεις τον ακολουθούν.
  // ΔΕΝ περιλαμβάνονται το μέγεθος και η θέση του παραθύρου: εξαρτώνται από
  // την οθόνη του συγκεκριμένου μηχανήματος.

  static const ProfileSettingKey showActiveTimer = ProfileSettingKey(
    'show_active_timer',
    legacySource: ProfileSettingLegacySource.machine,
  );

  /// Ποιανού εκκρεμότητες δείχνει η λίστα.
  ///
  /// **Χωρίς κληρονομιά από την παλιά θέση** — το φίλτρο γεννιέται μαζί με την
  /// έννοια του χρήστη, οπότε δεν υπάρχει προηγούμενη τιμή να κληρονομήσει.
  /// Ο καθένας ξεκινά βλέποντας τις δικές του και αλλάζει αν θέλει· η επιλογή
  /// τον ακολουθεί σε όποιον υπολογιστή καθίσει.
  static const ProfileSettingKey tasksOwnerFilter = ProfileSettingKey(
    'tasks_owner_filter_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Το φίλτρο «χρήστης» του Ιστορικού Κλήσεων — δικό του κλειδί: το «ψάχνω
  /// στο αρχείο» και το «τι έχω να κάνω» είναι διαφορετικές δουλειές.
  static const ProfileSettingKey historyOwnerFilter = ProfileSettingKey(
    'history_owner_filter_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Το φίλτρο «χρήστης» της αναφοράς Lansweeper — ανεξάρτητο από του
  /// Ιστορικού, όπως και τα κουμπιά διαστήματος της αναφοράς.
  static const ProfileSettingKey lansweeperReportOwnerFilter =
      ProfileSettingKey(
        'lansweeper_report_owner_filter_v1',
        legacySource: ProfileSettingLegacySource.bornPersonal,
      );

  static const ProfileSettingKey showTasksBadge = ProfileSettingKey(
    'show_tasks_badge',
    legacySource: ProfileSettingLegacySource.machine,
  );

  /// Προεπισκόπηση πριν σταλεί η εκκρεμότητα στον εκτυπωτή.
  ///
  /// Γεννιέται προσωπική: είναι συνήθεια του ανθρώπου, όχι πολιτική του
  /// τμήματος — άλλος θέλει να δει πρώτα, άλλος ξέρει τι τυπώνει.
  static const ProfileSettingKey taskPrintPreview = ProfileSettingKey(
    'task_print_preview',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Χρωματική παλέτα των εκκρεμοτήτων.
  ///
  /// Γεννιέται προσωπική: η αντίληψη των χρωμάτων είναι του ανθρώπου — και η
  /// δυσκολία κόκκινου-πράσινου τον ακολουθεί σε όποιον υπολογιστή καθίσει.
  static const ProfileSettingKey taskColorPalette = ProfileSettingKey(
    'task_color_palette_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Πότε μια εκκρεμότητα φαίνεται «κοντά στη λήξη» σε αυτόν τον χρήστη.
  ///
  /// Δεν αγγίζει την κοινή προθεσμία — μόνο το πότε αλλάζει χρώμα η κάρτα.
  static const ProfileSettingKey taskDueSoonThreshold = ProfileSettingKey(
    'task_due_soon_threshold_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Ερώτηση πριν ανοίξει σύνδεσμος ή διαδρομή από σημείωση.
  ///
  /// Γεννιέται προσωπική: όποιος ανοίγει συνεχώς τις ίδιες γνωστές διαδρομές
  /// την κλείνει μία φορά, χωρίς να την κλείσει και για τον συνάδελφο.
  static const ProfileSettingKey confirmLinkOpen = ProfileSettingKey(
    'confirm_link_open_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );
  static const ProfileSettingKey navRailShowLabels = ProfileSettingKey(
    'nav_rail_show_labels',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey showGlobalCallsDashboard = ProfileSettingKey(
    'show_global_calls_dashboard',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey showDatabaseNav = ProfileSettingKey(
    'show_database_nav',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey showLampNav = ProfileSettingKey(
    'show_lamp_nav',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey showDictionaryNav = ProfileSettingKey(
    'show_dictionary_nav',
    legacySource: ProfileSettingLegacySource.machine,
  );

  /// Απόκρυψη του προορισμού «Βάση Γνώσης» από την πλευρική μπάρα.
  ///
  /// **Γεννήθηκε προσωπικό**, σε αντίθεση με τα τρία αδέλφια του: ο διακόπτης
  /// φτιάχνεται τώρα, οπότε δεν υπάρχει παλιά τιμή μηχανήματος να κληρονομήσει.
  static const ProfileSettingKey showKnowledgeNav = ProfileSettingKey(
    'show_knowledge_nav',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );
  static const ProfileSettingKey showQuickCallFab = ProfileSettingKey(
    'show_quick_call_fab',
    legacySource: ProfileSettingLegacySource.machine,
  );

  /// Σε ποιες οθόνες φαίνεται το κουμπί γρήγορης κλήσης. Χωρίς δική του
  /// τιμή κληρονομεί το [showQuickCallFab] του ίδιου προφίλ.
  static const ProfileSettingKey quickCallFabPlaces = ProfileSettingKey(
    'quick_call_fab_places_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );
  static const ProfileSettingKey callsScreenCardsVisibility = ProfileSettingKey(
    'calls_screen_cards_visibility_v1',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey databaseBrowserStatsCardExpanded =
      ProfileSettingKey(
        'database_browser_stats_card_expanded',
        legacySource: ProfileSettingLegacySource.machine,
      );
  static const ProfileSettingKey equipmentLocationShowBuilding =
      ProfileSettingKey(
        'equipment_location_show_building',
        legacySource: ProfileSettingLegacySource.machine,
      );
  static const ProfileSettingKey enableSpellCheck = ProfileSettingKey(
    'enable_spell_check',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey showUpdateOnStartup = ProfileSettingKey(
    'show_update_on_startup',
    legacySource: ProfileSettingLegacySource.machine,
  );

  /// Υπόδειξη στον διάλογο εκτυπωτών για το πού ενεργοποιείται η πλήρης
  /// προβολή, όταν η λίστα ήρθε περιορισμένη.
  ///
  /// **Γεννήθηκε προσωπική:** η υπόδειξη δεν υπήρχε πριν, και το αν είναι
  /// χρήσιμη ή θόρυβος εξαρτάται από το ποιος κοιτάζει — άλλος διορθώνει τον
  /// υπολογιστή του, άλλος θέλει απλώς να δει ποιοι εκτυπωτές υπάρχουν.
  static const ProfileSettingKey printersLimitedViewHint = ProfileSettingKey(
    'printers_limited_view_hint_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  // ── Φίλτρα στατιστικών ───────────────────────────────────────────────────

  static const ProfileSettingKey dashboardDatePreset = ProfileSettingKey(
    'dashboard_date_preset',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey dashboardDateFrom = ProfileSettingKey(
    'dashboard_date_from',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey dashboardDateTo = ProfileSettingKey(
    'dashboard_date_to',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey dashboardExcludeCallsWithoutCategory =
      ProfileSettingKey(
        'dashboard_exclude_calls_without_category',
        legacySource: ProfileSettingLegacySource.machine,
      );
  static const ProfileSettingKey dashboardHideUnknownCaller = ProfileSettingKey(
    'dashboard_hide_unknown_caller',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey dashboardHideUnknownTopCaller =
      ProfileSettingKey(
        'dashboard_hide_unknown_top_caller',
        legacySource: ProfileSettingLegacySource.machine,
      );
  static const ProfileSettingKey taskAnalyticsDatePreset = ProfileSettingKey(
    'task_analytics_date_preset_v1',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey taskAnalyticsDateFrom = ProfileSettingKey(
    'task_analytics_date_from_v1',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey taskAnalyticsDateTo = ProfileSettingKey(
    'task_analytics_date_to_v1',
    legacySource: ProfileSettingLegacySource.machine,
  );

  // ── Εργαλεία απομακρυσμένης στις Κλήσεις ─────────────────────────────────
  // Σήμερα κοινά: τα κληρονομεί ο διαχειριστής (αυτός τα όρισε).

  static const ProfileSettingKey callsPrimaryToolId = ProfileSettingKey(
    'calls_primary_tool_id',
    legacySource: ProfileSettingLegacySource.sharedForAdmin,
  );
  static const ProfileSettingKey callsShowSecondaryRemoteActions =
      ProfileSettingKey(
        'calls_show_secondary_remote_actions',
        legacySource: ProfileSettingLegacySource.sharedForAdmin,
      );
  static const ProfileSettingKey callsShowEmptyRemoteLaunchers =
      ProfileSettingKey(
        'calls_show_empty_remote_launchers',
        legacySource: ProfileSettingLegacySource.sharedForAdmin,
      );
  static const ProfileSettingKey remoteToolPrioritySwapMode = ProfileSettingKey(
    'remote_tool_priority_swap_mode',
    legacySource: ProfileSettingLegacySource.machine,
  );

  // ── Lansweeper: προσωπική ταυτότητα και προτιμήσεις ──────────────────────

  /// **Καθορίζει σε ποιον χρεώνεται το αίτημα** — κοινό σημαίνει λάθος χρέωση.
  static const ProfileSettingKey lansweeperAgentUsername = ProfileSettingKey(
    'lansweeper_agent_username',
    legacySource: ProfileSettingLegacySource.sharedForAdmin,
  );
  static const ProfileSettingKey lansweeperReportRange = ProfileSettingKey(
    'lansweeper_report_range',
    legacySource: ProfileSettingLegacySource.sharedForAdmin,
  );
  static const ProfileSettingKey lansweeperTicketSubmitFormPrefs =
      ProfileSettingKey(
        'lansweeper_ticket_submit_form_prefs',
        legacySource: ProfileSettingLegacySource.sharedForAdmin,
      );

  // ── Τεχνητή νοημοσύνη: το πρότυπο προτροπής είναι προσωπικό ──────────────

  static const ProfileSettingKey geminiPromptTemplate = ProfileSettingKey(
    'gemini_prompt_template',
    legacySource: ProfileSettingLegacySource.sharedForAdmin,
  );
  static const ProfileSettingKey geminiPromptTemplateUserDefault =
      ProfileSettingKey(
        'gemini_prompt_template_user_default',
        legacySource: ProfileSettingLegacySource.sharedForAdmin,
      );

  /// Οι προτροπές της Βάσης Γνώσης — προσωπικές, όπως της Αναφοράς
  /// Lansweeper: ο καθένας προσαρμόζεται στη δική του ΤΝ.
  static const ProfileSettingKey knowledgeImprovePrompt = ProfileSettingKey(
    'knowledge_improve_prompt',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );
  static const ProfileSettingKey knowledgeExportPrompt = ProfileSettingKey(
    'knowledge_export_prompt',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Οι προτροπές της ΤΝ στο Λεξικό: η «Ερώτηση ΤΝ» μίας λέξης και ο μαζικός
  /// έλεγχος λέξεων — προσωπικές, όπως όλες οι προτροπές.
  static const ProfileSettingKey lexiconWordPrompt = ProfileSettingKey(
    'lexicon_word_prompt',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );
  static const ProfileSettingKey lexiconReviewPrompt = ProfileSettingKey(
    'lexicon_review_prompt',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );
  static const ProfileSettingKey geminiAutoResubmit = ProfileSettingKey(
    'gemini_auto_resubmit',
    legacySource: ProfileSettingLegacySource.sharedForAdmin,
  );

  // ── Κατάλογοι: στήλες, διατάξεις, κύλιση ─────────────────────────────────

  static const ProfileSettingKey catalogUsersVisibleColumns = ProfileSettingKey(
    'catalog_users_visible_columns',
    legacySource: ProfileSettingLegacySource.sharedForAdmin,
  );
  static const ProfileSettingKey catalogDepartmentsVisibleColumns =
      ProfileSettingKey(
        'catalog_departments_visible_columns',
        legacySource: ProfileSettingLegacySource.sharedForAdmin,
      );
  static const ProfileSettingKey catalogEquipmentColumns = ProfileSettingKey(
    'catalog_equipment_columns',
    legacySource: ProfileSettingLegacySource.sharedForAdmin,
  );
  static const ProfileSettingKey catalogCategoriesVisibleColumns =
      ProfileSettingKey(
        'catalog_categories_visible_columns',
        legacySource: ProfileSettingLegacySource.sharedForAdmin,
      );
  static const ProfileSettingKey catalogContinuousScroll = ProfileSettingKey(
    'catalog_continuous_scroll',
    legacySource: ProfileSettingLegacySource.sharedForAdmin,
  );
  static const ProfileSettingKey catalogContinuousScrollUsers =
      ProfileSettingKey(
        'catalog_continuous_scroll_users',
        legacySource: ProfileSettingLegacySource.sharedForAdmin,
      );
  static const ProfileSettingKey catalogContinuousScrollDepartments =
      ProfileSettingKey(
        'catalog_continuous_scroll_departments',
        legacySource: ProfileSettingLegacySource.sharedForAdmin,
      );
  static const ProfileSettingKey catalogContinuousScrollEquipment =
      ProfileSettingKey(
        'catalog_continuous_scroll_equipment',
        legacySource: ProfileSettingLegacySource.sharedForAdmin,
      );
  static const ProfileSettingKey lexiconContinuousScroll = ProfileSettingKey(
    'lexicon_continuous_scroll',
    legacySource: ProfileSettingLegacySource.sharedForAdmin,
  );
  static const ProfileSettingKey lexiconPageSize = ProfileSettingKey(
    'lexicon_page_size',
    legacySource: ProfileSettingLegacySource.sharedForAdmin,
  );
  static const ProfileSettingKey lexiconListFilters = ProfileSettingKey(
    'lexicon_list_filters',
    legacySource: ProfileSettingLegacySource.sharedForAdmin,
  );
  static const ProfileSettingKey databaseBrowserPreviewZoomByTable =
      ProfileSettingKey(
        'database_browser_preview_zoom_by_table',
        legacySource: ProfileSettingLegacySource.sharedForAdmin,
      );

  // ── Λάμπα ────────────────────────────────────────────────────────────────

  static const ProfileSettingKey lampTablesLeftPaneWidth = ProfileSettingKey(
    'lamp_tables_left_pane_width_px',
    legacySource: ProfileSettingLegacySource.machine,
  );
  static const ProfileSettingKey lampMaxSearchResults = ProfileSettingKey(
    'lamp_max_search_results',
    legacySource: ProfileSettingLegacySource.machine,
  );

  /// Η παλέτα χρωμάτων των Στατιστικών Κλήσεων.
  ///
  /// **Γεννήθηκε προσωπική.** Ως τώρα η επιλογή ζούσε μόνο στη μνήμη της
  /// οθόνης και χανόταν με το κλείσιμό της, οπότε δεν υπάρχει παλιά τιμή να
  /// κληρονομήσει κανείς. Είναι αισθητική προτίμηση του ανθρώπου, όχι ρύθμιση
  /// της βάσης — ακολουθεί τον χρήστη σε όποιον υπολογιστή καθίσει.
  static const ProfileSettingKey dashboardPalette = ProfileSettingKey(
    'dashboard_palette_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Θέλω να μαθαίνω όταν κάποιος αγγίζει εκκρεμότητα που κατέχω.
  ///
  /// **Προσωπική εξαρχής** — δεν έχει προηγούμενη θέση να κληρονομήσει, και
  /// το «ενοχλείστε ή όχι» είναι απόφαση του ανθρώπου, όχι του υπολογιστή:
  /// τον ακολουθεί σε όποια θέση καθίσει.
  static const ProfileSettingKey notifyTaskHandovers = ProfileSettingKey(
    'notify_task_handovers_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Πώς ομαδοποιεί τις κλήσεις η Αναφορά Lansweeper: ανά υπάλληλο ή ανά
  /// ημέρα.
  ///
  /// **Προσωπική εξαρχής**: τρόπος δουλειάς του ανθρώπου, δεν υπήρχε πριν ως
  /// ρύθμιση, οπότε δεν έχει τι να κληρονομήσει.
  static const ProfileSettingKey lansweeperReportGrouping = ProfileSettingKey(
    'lansweeper_report_grouping_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Οι στρώσεις του νέου χάρτη που ο χρήστης έχει **κρύψει** (υπάλληλοι,
  /// τηλέφωνα, εξοπλισμός, κάθε είδος αντικειμένου). Κρατιούνται οι κρυμμένες
  /// και όχι οι ορατές, ώστε ένα νέο είδος να φαίνεται από την αρχή.
  ///
  /// **Προσωπική εξαρχής**: ο καθένας βλέπει στον χάρτη ό,τι χρειάζεται η
  /// δική του δουλειά, και η επιλογή τον ακολουθεί σε όποιον υπολογιστή.
  static const ProfileSettingKey floorPlanHiddenLayers = ProfileSettingKey(
    'floor_plan_hidden_layers_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Οι βοήθειες της σχεδίασης χάρτη που ο χρήστης έχει **κλείσει** από το
  /// γρανάζι (γραμμές-οδηγοί, μοίρες τομής). Κρατιούνται οι κλειστές, ώστε
  /// μια βοήθεια που θα προστεθεί αργότερα να ξεκινά ανοιχτή.
  ///
  /// **Προσωπική εξαρχής**: ο καθένας σχεδιάζει με τις βοήθειες που τον
  /// εξυπηρετούν.
  static const ProfileSettingKey floorPlanDrawingAidsOff = ProfileSettingKey(
    'floor_plan_drawing_aids_off_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Οι κρυμμένες στρώσεις χωριστά σε κάθε όροφο («1»), αντί για μία επιλογή
  /// για όλους (απόφαση Διευθυντή 04/11/2026· προεπιλογή: όλοι μαζί).
  ///
  /// **Προσωπική εξαρχής**, όπως οι υπόλοιπες «Ρυθμίσεις χάρτη».
  static const ProfileSettingKey floorPlanLayersPerFloor = ProfileSettingKey(
    'floor_plan_layers_per_floor_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Οι κρυμμένες στρώσεις κάθε ορόφου, όταν το [floorPlanLayersPerFloor]
  /// είναι ανοιχτό· όροφος χωρίς δική του επιλογή ξεκινά από το
  /// [floorPlanHiddenLayers].
  static const ProfileSettingKey floorPlanHiddenLayersByFloor =
      ProfileSettingKey(
        'floor_plan_hidden_layers_by_floor_v1',
        legacySource: ProfileSettingLegacySource.bornPersonal,
      );

  /// Το ανώτατο μήκος τοίχου/επίπλου του χάρτη, σε μέτρα· πάνω από αυτό η
  /// σχεδίαση ζητά επιβεβαίωση (απόφαση Διευθυντή 04/11/2026).
  ///
  /// **Προσωπική εξαρχής**, όπως οι υπόλοιπες «Ρυθμίσεις χάρτη».
  static const ProfileSettingKey floorPlanMaxLengthMeters = ProfileSettingKey(
    'floor_plan_max_length_m_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Το ελάχιστο πλάτος πόρτας του χάρτη, σε εκατοστά (απόφαση Διευθυντή
  /// 12/12/2026). **Προσωπική εξαρχής**, όπως οι υπόλοιπες «Ρυθμίσεις χάρτη».
  static const ProfileSettingKey floorPlanMinDoorWidthCm = ProfileSettingKey(
    'floor_plan_min_door_width_cm_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Το τελευταίο μόνιμο εργαλείο της σχεδίασης χάρτη — ένα για όλους τους
  /// ορόφους. **Προσωπικό εξαρχής**.
  static const ProfileSettingKey floorPlanLastTool = ProfileSettingKey(
    'floor_plan_last_tool_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Ο όροφος που είδε τελευταίο ο χρήστης στον χάρτη κτιρίου — εκεί ανοίγει
  /// ο χάρτης και μετά από επανεκκίνηση (απόφαση 30/10/2026).
  ///
  /// **Προσωπική εξαρχής**: ο καθένας δουλεύει σε άλλο κτίριο ή όροφο.
  static const ProfileSettingKey buildingMapLastFloor = ProfileSettingKey(
    'building_map_last_floor_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  /// Θέση και μέγεθος του πάνελ της καμπίνας στον χάρτη, και πόσο ύψος
  /// παίρνουν οι προσόψεις (απόφαση 30/10/2026: τα θυμάται και μετά το
  /// κλείσιμο).
  static const ProfileSettingKey floorPlanCabinetPanelLayout =
      ProfileSettingKey(
        'floor_plan_cabinet_panel_layout_v1',
        legacySource: ProfileSettingLegacySource.bornPersonal,
      );

  /// Ποιες συσκευές κάθε καμπίνας έχει επιλέξει ο χρήστης για να δει την
  /// πρόσοψή τους. Από προεπιλογή καμία.
  static const ProfileSettingKey floorPlanCabinetSelection = ProfileSettingKey(
    'floor_plan_cabinet_selection_v1',
    legacySource: ProfileSettingLegacySource.bornPersonal,
  );

  static const List<ProfileSettingKey> all = [
    showActiveTimer,
    showTasksBadge,
    notifyTaskHandovers,
    confirmLinkOpen,
    navRailShowLabels,
    showGlobalCallsDashboard,
    showDatabaseNav,
    showLampNav,
    showDictionaryNav,
    showKnowledgeNav,
    showQuickCallFab,
    quickCallFabPlaces,
    callsScreenCardsVisibility,
    databaseBrowserStatsCardExpanded,
    equipmentLocationShowBuilding,
    enableSpellCheck,
    showUpdateOnStartup,
    printersLimitedViewHint,
    taskPrintPreview,
    taskColorPalette,
    taskDueSoonThreshold,
    dashboardDatePreset,
    dashboardDateFrom,
    dashboardDateTo,
    dashboardExcludeCallsWithoutCategory,
    dashboardHideUnknownCaller,
    dashboardHideUnknownTopCaller,
    taskAnalyticsDatePreset,
    taskAnalyticsDateFrom,
    taskAnalyticsDateTo,
    callsPrimaryToolId,
    callsShowSecondaryRemoteActions,
    callsShowEmptyRemoteLaunchers,
    remoteToolPrioritySwapMode,
    lansweeperAgentUsername,
    lansweeperReportRange,
    lansweeperTicketSubmitFormPrefs,
    geminiPromptTemplate,
    geminiPromptTemplateUserDefault,
    knowledgeImprovePrompt,
    knowledgeExportPrompt,
    lexiconWordPrompt,
    lexiconReviewPrompt,
    geminiAutoResubmit,
    catalogUsersVisibleColumns,
    catalogDepartmentsVisibleColumns,
    catalogEquipmentColumns,
    catalogCategoriesVisibleColumns,
    catalogContinuousScroll,
    catalogContinuousScrollUsers,
    catalogContinuousScrollDepartments,
    catalogContinuousScrollEquipment,
    lexiconContinuousScroll,
    lexiconPageSize,
    lexiconListFilters,
    databaseBrowserPreviewZoomByTable,
    lampTablesLeftPaneWidth,
    lampMaxSearchResults,
    tasksOwnerFilter,
    historyOwnerFilter,
    lansweeperReportOwnerFilter,
    lansweeperReportGrouping,
    dashboardPalette,
    floorPlanHiddenLayers,
    floorPlanDrawingAidsOff,
    floorPlanMaxLengthMeters,
    floorPlanMinDoorWidthCm,
    floorPlanLayersPerFloor,
    floorPlanHiddenLayersByFloor,
    floorPlanLastTool,
    buildingMapLastFloor,
    floorPlanCabinetPanelLayout,
    floorPlanCabinetSelection,
  ];
}

/// Η πύλη των προσωπικών ρυθμίσεων — διαβάζει και γράφει **για τον ενεργό
/// χρήστη**.
///
/// Κανόνες, με τη σειρά:
/// 1. **Χωρίς συνδεδεμένο χρήστη, όλα δουλεύουν όπως χθες**: ανάγνωση και
///    εγγραφή πάνε στην παλιά θέση του κλειδιού (κοινά ή τοπικά). Έτσι οι
///    έλεγχοι και κάθε ροή χωρίς προφίλ δεν αλλάζουν συμπεριφορά.
/// 2. Με χρήστη: διαβάζεται η δική του τιμή από τον πίνακα
///    `operator_settings`.
/// 3. Πρώτη ανάγνωση χωρίς δική του τιμή → **κληρονομιά μίας φοράς** από την
///    παλιά θέση, κατά τη δήλωση του κλειδιού ([ProfileSettingLegacySource]).
///    Η παλιά τιμή ΔΕΝ σβήνεται: παλαιότερες εκδόσεις της εφαρμογής τη
///    διαβάζουν ακόμη.
class ProfileSettings {
  ProfileSettings(this.db, {Operator? operator, ProfileSettingKey? setting})
    : operator = operator ?? CurrentOperator.active,
      // Το [setting] δεν χρησιμοποιείται εδώ· υπάρχει ώστε ο καλών να δηλώνει
      // ρητά για ποιο κλειδί φτιάχτηκε η πύλη — βοηθά τη διάγνωση και κρατά
      // την κλήση αυτοτελή.
      declaredSetting = setting;

  final Database db;

  /// Το κλειδί για το οποίο φτιάχτηκε αυτή η πύλη, όταν δηλώθηκε.
  final ProfileSettingKey? declaredSetting;

  /// Ο χρήστης της στιγμής που φτιάχτηκε η πύλη — οι καλούντες δημιουργούν
  /// φρέσκο αντίτυπο ανά λειτουργία, όπως με τα repositories.
  final Operator? operator;

  /// Η τιμή του [setting] για τον ενεργό χρήστη· `null` σημαίνει «καμία τιμή
  /// πουθενά — χρησιμοποίησε τις προεπιλογές σου».
  Future<String?> read(ProfileSettingKey setting) async {
    final op = operator;
    if (op?.id == null) {
      return _readLegacy(setting);
    }

    final own = await OperatorSettingsRepository(db)
        .getValue(op!.id!, setting.key);
    if (own != null) return own;

    return _seedFromLegacy(op, setting);
  }

  /// Γράφει την τιμή του [setting] για τον ενεργό χρήστη — ή, χωρίς χρήστη,
  /// στην παλιά θέση του κλειδιού (κανόνας 1).
  Future<void> write(ProfileSettingKey setting, String value) async {
    final op = operator;
    if (op?.id == null) {
      await _writeLegacy(setting, value);
      return;
    }
    await OperatorSettingsRepository(db).setValue(op!.id!, setting.key, value);
  }

  /// Σβήνει τη δική του τιμή — «δεν έχω δική μου», όχι «έχω κενή».
  Future<void> clear(ProfileSettingKey setting) async {
    final op = operator;
    if (op?.id == null) return;
    await OperatorSettingsRepository(db).deleteValue(op!.id!, setting.key);
  }

  /// Κληρονομιά πρώτης φοράς: αντιγράφει την παλιά τιμή στο προφίλ ώστε από
  /// εδώ και πέρα να ταξιδεύει με τον χρήστη.
  Future<String?> _seedFromLegacy(
    Operator op,
    ProfileSettingKey setting,
  ) async {
    final legacy = switch (setting.legacySource) {
      ProfileSettingLegacySource.none => null,
      ProfileSettingLegacySource.bornPersonal => null,
      ProfileSettingLegacySource.sharedForAdmin =>
        op.isAdmin ? await _readShared(setting.key) : null,
      ProfileSettingLegacySource.machine => await _readMachine(setting.key),
    };
    if (legacy == null) return null;

    await OperatorSettingsRepository(db).setValue(op.id!, setting.key, legacy);
    return legacy;
  }

  Future<String?> _readLegacy(ProfileSettingKey setting) =>
      switch (setting.legacySource) {
        ProfileSettingLegacySource.none => Future<String?>.value(),
        ProfileSettingLegacySource.bornPersonal => Future<String?>.value(),
        ProfileSettingLegacySource.sharedForAdmin => _readShared(setting.key),
        ProfileSettingLegacySource.machine => _readMachine(setting.key),
      };

  Future<void> _writeLegacy(ProfileSettingKey setting, String value) async {
    switch (setting.legacySource) {
      case ProfileSettingLegacySource.none:
      case ProfileSettingLegacySource.bornPersonal:
        return;
      case ProfileSettingLegacySource.sharedForAdmin:
        final writer = SettingsService.appSettingWriter;
        if (writer != null) {
          await writer(setting.key, value);
        } else {
          await SettingsRepository(db).saveSetting(setting.key, value);
        }
      case ProfileSettingLegacySource.machine:
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          AppConfig.prefixedPreferencesKey(setting.key),
          value,
        );
    }
  }

  /// Η κοινή τιμή διαβάζεται από τον **καθιερωμένο πάροχο** όταν υπάρχει —
  /// το ίδιο σημείο που χρησιμοποιούν οι συνεργάτες του [SettingsService] και
  /// το μόνο που αντικαθίσταται σε ελέγχους. Χωρίς πάροχο, απευθείας από τη
  /// βάση που ήδη κρατά αυτή η πύλη.
  Future<String?> _readShared(String key) {
    final reader = SettingsService.appSettingReader;
    if (reader != null) return reader(key);
    return SettingsRepository(db).getSetting(key);
  }

  /// Οι τοπικές τιμές είναι αποθηκευμένες **τυπωμένες** (λογικές, ακέραιες,
  /// δεκαδικές, κείμενο). Η ανάγνωση γίνεται γενικά και μετατρέπεται σε
  /// κείμενο: ένα `getString` πάνω σε αποθηκευμένη λογική τιμή θα έσκαγε.
  Future<String?> _readMachine(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.get(AppConfig.prefixedPreferencesKey(key))?.toString();
  }
}
