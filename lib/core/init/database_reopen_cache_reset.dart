import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/calls/layout/call_form_clear.dart';
import '../../features/calls/layout/calls_field_groups_provider.dart';
import '../../features/calls/provider/call_entry_provider.dart';
import '../../features/calls/provider/lookup_provider.dart';
import '../../features/calls/provider/smart_entity_selector_provider.dart';
import '../../features/database/debug/integrity_debug_provider_refresh.dart';
import '../../features/database/providers/database_browser_stats_provider.dart';
import '../../features/directory/providers/building_catalog_provider.dart';
import '../../features/directory/providers/catalog_validation_provider.dart';
import '../../features/directory/providers/category_directory_provider.dart';
import '../../features/directory/providers/department_directory_provider.dart';
import '../../features/directory/providers/directory_provider.dart';
import '../../features/directory/providers/equipment_directory_provider.dart';
import '../../features/tasks/providers/task_service_provider.dart';
import '../../features/tasks/providers/tasks_provider.dart';
import '../database/active_database_generation.dart';
import '../database/shared_database_refresh.dart';

/// Εκκαθάριση Riverpod caches που κρατούν δεδομένα της προηγούμενης βάσης.
///
/// ΚΑΘΕ νέα ροή που ξανανοίγει βάση (αλλαγή διαδρομής, δημιουργία νέας βάσης,
/// επαναδοκιμή αρχικοποίησης κ.λπ.) οφείλει να καλεί αυτή τη συνάρτηση, ώστε
/// providers χωρίς autoDispose (π.χ. [tasksProvider]) να μην εμφανίζουν /
/// μεταλλάσσουν εγγραφές της παλιάς βάσης πάνω στη νέα.
///
/// Καθαρίζει επίσης την κατάσταση των φορμών εισαγωγής ([callSmartEntityProvider],
/// [taskSmartEntityProvider], [historyEditSmartEntityProvider], [callEntryProvider])
/// — καλούντα/εξοπλισμό/τμήμα και [CallEntryState.categoryId] — ώστε η αποθήκευση
/// να μη γράφει ταυτότητες της προηγούμενης βάσης στη νέα.
///
/// Η ακύρωση αναβάλλεται στο ΕΠΟΜΕΝΟ frame (όπως το [deferTasksProviderInvalidate])
/// ώστε το flush των providers να μη συμπέσει ποτέ με build που τρέχει την ίδια
/// στιγμή (π.χ. το rebuild του δέντρου από `ref.invalidate(appInitProvider)`).
/// Επιπλέον, το [lookupServiceProvider] ξαναδιαβάζεται ρητά αμέσως μετά την
/// ακύρωση: βρίσκεται στην αλυσίδα εξαρτήσεων του πρώτου `ref.watch` της οθόνης
/// κλήσεων (`callsScreenIsExpandedProvider` → `callsFieldGroupsProvider` →
/// `lookupServiceProvider`), οπότε αν έμενε «dirty» θα ξεπλενόταν σύγχρονα μέσα
/// στο επόμενο build της οθόνης κλήσεων και θα προκαλούσε «setState during build».
void invalidateDatabaseScopedCaches(WidgetRef ref) {
  if (!ref.context.mounted) return;
  invalidateDatabaseScopedCachesOn(
    ProviderScope.containerOf(ref.context, listen: false),
  );
}

/// Το ίδιο, μέσω του κατόχου των providers.
///
/// Η αλλαγή βάσης κρατά δευτερόλεπτα και την ξεκινά συχνά ένα παράθυρο που
/// μπορεί να κλείσει στο μεταξύ. Ο καθαρισμός δεν εξαρτάται από εκείνο το
/// παράθυρο: αλλιώς παραλειπόταν σιωπηλά και οι οθόνες κρατούσαν δεδομένα της
/// παλιάς βάσης (`FlowAnchor`).
void invalidateDatabaseScopedCachesOn(ProviderContainer container) {
  void run() {
    // Ο ρυθμός των στατιστικών αφορούσε την ΠΡΟΗΓΟΥΜΕΝΗ βάση: χωρίς μηδενισμό,
    // η νέα θα περίμενε ως ένα λεπτό δείχνοντας τα νούμερα της παλιάς.
    resetSharedDatabaseStatsThrottle();
    container.invalidate(databaseBrowserStatsProvider);
    // Η υπογραφή του σπορέα ζει ΜΕΣΑ στη βάση: μετά την αλλαγή, η οθόνη
    // σεναρίων πρέπει να ξαναρωτήσει τη νέα και όχι να θυμάται την παλιά.
    container.invalidate(activeDatabaseHasDebugScenariosProvider);
    container.invalidate(lookupServiceProvider);
    container.invalidate(tasksProvider);
    container.invalidate(totalTasksCountProvider);
    container.invalidate(orphanCallsProvider);
    container.invalidate(callSmartEntityProvider);
    container.invalidate(taskSmartEntityProvider);
    container.invalidate(historyEditSmartEntityProvider);
    container.invalidate(callEntryProvider);
    // Οι επιβεβαιώσεις πεδίων και το μάνταλο μεγάλης προβολής ανήκουν στην ίδια
    // αδιαίρετη εκκαθάριση φόρμας — αλλιώς μένουν «κολλημένα» από την παλιά βάση.
    container.invalidate(callsFieldConfirmationsProvider);
    container.invalidate(callsScreenExpandedLatchProvider);
    // Καρτέλες Καταλόγου: κρατούν φορτωμένες γραμμές ΚΑΙ τη λίστα `lastDeleted`
    // για την αναίρεση — και τα δύο με ids της προηγούμενης βάσης. Το `build()`
    // τους είναι σύγχρονο (κενή κατάσταση), οπότε το invalidate είναι ασφαλές:
    // η κάθε καρτέλα ξαναφορτώνει όταν ανοίξει.
    container.invalidate(directoryProvider);
    container.invalidate(departmentDirectoryProvider);
    container.invalidate(equipmentDirectoryProvider);
    container.invalidate(categoryDirectoryProvider);
    // Οι κοινοί κατάλογοι (τύποι εξοπλισμού, κτίρια) ζουν στο app_settings
    // της βάσης — η νέα βάση έχει τους δικούς της.
    container.invalidate(buildingCatalogProvider);
    container.invalidate(departmentGroupCatalogProvider);
    container.invalidate(departmentGroupUsageProvider);
    container.invalidate(buildingUsageProvider);
    // Οι κανόνες επικύρωσης ζουν στο app_settings της βάσης — η νέα βάση
    // έχει τους δικούς της. Ο [catalogValidationServiceProvider] τους
    // παρακολουθεί με watch, οπότε η ακύρωση συνοδεύεται ΑΜΕΣΑ από ξέπλυμα
    // της αλυσίδας — αλλιώς μένει «dirty» και ξεπλένεται σύγχρονα μέσα στο
    // build της επόμενης οθόνης που τη διαβάζει (initState των Κανόνων
    // Επικύρωσης ή φόρμα καταλόγου) → «setState() called during build».
    container.invalidate(catalogValidationRulesProvider);
    flushCatalogValidationProviderChainOn(container);
    container.read(taskServiceProvider).resetSnoozeHistoryColumnCache();
    // Άμεσο flush του lookup ΕΚΤΟΣ φάσης build: το single-flight lock της
    // αρχικοποίησης ([runDatabaseInitChecks]) σειριοποιεί τυχόν παράλληλο άνοιγμα.
    container.read(lookupServiceProvider);
    // Ξέπλυμα ΟΛΗΣ της αλυσίδας της οθόνης κλήσεων, όχι μόνο του lookup: το
    // [callsFieldGroupsProvider] εξαρτάται και από το [callSmartEntityProvider]
    // που μόλις ακυρώθηκε παραπάνω.
    flushCallsScreenProviderChainOn(container);
    // ΤΕΛΕΥΤΑΙΟ, αφού όλα τα caches είναι πια φρέσκα: οι οθόνες που ακούν το
    // σήμα ξαναφορτώνουν αμέσως, και δεν επιτρέπεται να προλάβουν να διαβάσουν
    // provider που δεν έχει ξεπλυθεί ακόμα.
    container.read(activeDatabaseGenerationProvider.notifier).bump();
  }

  final phase = SchedulerBinding.instance.schedulerPhase;
  final safeToRunNow =
      phase == SchedulerPhase.idle ||
      phase == SchedulerPhase.postFrameCallbacks;
  if (safeToRunNow) {
    run();
  } else {
    SchedulerBinding.instance.addPostFrameCallback((_) => run());
  }
}
