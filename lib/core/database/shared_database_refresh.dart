import '../utils/background_task.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/calls/provider/call_mutation_refresh.dart';
import '../../features/calls/provider/remote_paths_provider.dart';
import '../../features/knowledge/providers/knowledge_provider.dart';
import '../providers/servers_provider.dart';
import '../../features/directory/providers/building_catalog_provider.dart';
import '../../features/directory/providers/category_directory_provider.dart';
import '../../features/directory/providers/department_directory_provider.dart';
import '../../features/database/providers/active_sessions_provider.dart';
import '../../features/database/providers/database_browser_stats_provider.dart';
import '../../features/directory/providers/directory_cache_refresh.dart';
import '../../features/tasks/providers/task_notifications_provider.dart';
import '../../features/tasks/providers/tasks_provider.dart';
import '../services/operator_profile_refresh.dart';
import '../widgets/modal_route_tracker.dart';
import 'database_helper.dart';
import 'database_reachability.dart';
import 'refresh_throttle.dart';
import 'shared_database_change_watcher.dart';

/// Πόσο συχνά ρωτάμε αν έγραψε άλλο μηχάνημα.
///
/// Το ερώτημα είναι ένα `PRAGMA` που δεν διαβάζει δεδομένα, αλλά ταξιδεύει στο
/// δίκτυο. Τα 12'' είναι ο συμβιβασμός: η εικόνα δεν γερνά αισθητά μέσα σε μια
/// συζήτηση, και ο δικτυακός φάκελος δεν βομβαρδίζεται.
const Duration kSharedDatabaseCheckInterval = Duration(seconds: 12);

/// Ό,τι ξαναδιαβάζεται όταν **άλλο μηχάνημα** γράψει στην κοινόχρηστη βάση.
///
/// Ένα σημείο επίτηδες: η απάντηση στο «τι γερνά όταν γράψει ο συνάδελφος» δεν
/// επιτρέπεται να ζει σκορπισμένη. Κάθε νέα οθόνη που θέλει φρεσκάδα
/// προστίθεται **εδώ**, και τότε ισχύει για όλες τις αφορμές ανανέωσης μαζί.
///
/// Δεν αδειάζει τίποτα: μετρήθηκε (24/08) ότι η ακύρωση σε provider που κρατά
/// ήδη δεδομένα δείχνει την **παλιά** τιμή ώσπου να έρθει η νέα, χωρίς
/// ενδιάμεσο δείκτη φόρτωσης. Η λίστα αντικαθίσταται, δεν αναβοσβήνει.
///
/// Οι οθόνες των κλήσεων είναι `autoDispose`: όποια δεν κοιτάζει κανείς εκείνη
/// τη στιγμή δεν υπάρχει, και η ακύρωσή της δεν κοστίζει ερώτημα.
/// Η σειρά είναι σκόπιμη: **πρώτα όσα φορτώνουν** (περιμένουν τη βάση), μετά
/// όσα απλώς ακυρώνονται. Έτσι η αναμονή του ενός δεν προλαβαίνει να ξεπλύνει
/// τις ακυρώσεις του άλλου πριν προλάβει να τις δει όποιος ακούει.
Future<void> refreshSharedDatabaseViews(Ref ref) async {
  // ΠΡΩΤΑ η ταυτότητα, και για δύο λόγους.
  //
  // Πρώτον, τα δικαιώματα κρίνουν τι επιτρέπεται να δει ο χρήστης: αν πρώτα
  // φορτώσουμε τις λίστες και μετά μάθουμε ότι του αφαιρέθηκε πρόσβαση, η
  // οθόνη θα έχει ήδη δείξει ό,τι δεν δικαιούται.
  //
  // Δεύτερον, είναι το φθηνότερο βήμα του κύκλου — μία γραμμή με πρωτεύον
  // κλειδί — και σταματά αμέσως αν δεν άλλαξε τίποτα. Δεν προστίθεται
  // χρονόμετρο ούτε νέα αφορμή: ο κύκλος τρέχει ήδη, απλώς ρωτά και αυτό.
  await refreshCurrentOperatorProfileSafely();
  if (!ref.mounted) return;
  await ref.read(tasksProvider.notifier).refresh();
  // Η ανάθεση και το κλείσιμο γίνονται στο μηχάνημα του ΑΛΛΟΥ: αυτός εδώ ο
  // κύκλος είναι το μόνο σημείο όπου μπορεί να μαθευτεί ζωντανά. Ακύρωση και
  // όχι φόρτωση — δεν υπάρχει λίστα στην οθόνη να αδειάσει.
  ref.invalidate(taskNotificationsProvider);
  // Τα τμήματα τροφοδοτούν ΚΑΙ τον χάρτη κτιρίου, όπου η μπαγιάτικη εικόνα δεν
  // κρύβει απλώς τη δουλειά του άλλου: η αυτόματη επιλογή χρώματος ρωτά αυτή τη
  // λίστα για να δώσει «διακριτό» χρώμα στον όροφο, οπότε δύο τμήματα
  // κατέληγαν με το ίδιο. Φόρτωση και όχι ακύρωση — ο notifier κρατά δεδομένα,
  // και η ακύρωση θα άδειαζε την οθόνη ώσπου να έρθουν τα νέα.
  await ref.read(departmentDirectoryProvider.notifier).loadDepartments();
  if (!ref.mounted) return;
  // Ο Κατάλογος δεν είναι απλώς μια ακόμη οθόνη που γερνά: οι καρτέλες του
  // γράφονται ΟΛΟΚΛΗΡΕΣ, και η αφετηρία της σύγκρισης είναι η εγγραφή όπως
  // τη φόρτωσε αυτή η λίστα. Όσο έλειπε από εδώ, η αλλαγή του συναδέλφου
  // έμενε αόρατη επ' αόριστον και ο φρουρός μπλόκαρε τη ΔΙΚΗ μου αποθήκευση
  // — ξανά και ξανά, χωρίς τρόπο να ξεμπλοκάρω.
  await refreshDirectoryCaches(ref, users: true, equipment: true);
  if (!ref.mounted) return;
  await ref.read(categoryDirectoryProvider.notifier).loadCategories();
  if (!ref.mounted) return;
  // Οι κατάλογοι κτιρίων και ομάδων: η οθόνη διαχείρισής τους και τα πεδία
  // «Κτίριο»/«Ομάδα» της φόρμας τμήματος έδειχναν τη λίστα όπως ήταν όταν
  // πρωτοδιαβάστηκε, ώσπου να αλλάξει κάτι ο ίδιος ο χρήστης. Ακύρωση — όποια
  // δεν κοιτάζει κανείς ξαναδιαβάζεται μόνο όταν τη ζητήσει. Η χρήση ανά
  // κτίριο/ομάδα πάει μαζί: αλλάζει όποτε ο συνάδελφος αγγίξει ένα τμήμα.
  ref.invalidate(buildingUsageProvider);
  ref.invalidate(buildingCatalogProvider);
  ref.invalidate(departmentGroupUsageProvider);
  ref.invalidate(departmentGroupCatalogProvider);
  // Βάση Γνώσης, διακομιστές και εργαλεία σύνδεσης γράφονται κι αυτά
  // ΟΛΟΚΛΗΡΑ, με αφετηρία την εικόνα της λίστας: μια λίστα που δεν βλέπει
  // την αλλαγή του συναδέλφου βγάζει «Κάποιος πρόλαβε» για κάτι που υπάρχει
  // ήδη στη βάση και απλώς δεν δείχτηκε. Ακύρωση — όποια δεν κοιτάζει κανείς
  // ξαναδιαβάζεται μόνο όταν τη ζητήσει.
  ref.invalidate(knowledgeArticlesProvider);
  ref.invalidate(serversListProvider);
  ref.invalidate(remoteToolsAllCatalogProvider);
  ref.invalidate(remoteToolsCatalogProvider);
  // Ιστορικό, Στατιστικά, ουρά Αναφοράς Lansweeper και πρόσφατες κλήσεις μαζί.
  refreshAfterCallMutation(ref);
  refreshSharedDatabaseIdentityViews(ref);
}

/// Πόσο αραιά επιτρέπεται να ξαναμετρηθεί ολόκληρη η βάση.
///
/// Τα στατιστικά μετρούν τις γραμμές **κάθε** πίνακα με χωριστό ερώτημα και
/// σαρώνουν τον φάκελο των αντιγράφων. Με τον ρυθμό των αλλαγών (12'') η ίδια
/// δουλειά θα έτρεχε εκατοντάδες φορές την ώρα πάνω από το δίκτυο, για νούμερα
/// που δεν κρίνουν καμία απόφαση.
const Duration kDatabaseStatsMinimumGap = Duration(minutes: 1);

final RefreshThrottle _statsThrottle = RefreshThrottle(
  minimumGap: kDatabaseStatsMinimumGap,
);

/// Ξεχνά τον ρυθμό — η επόμενη ανανέωση στατιστικών περνά αμέσως.
///
/// Καλείται όταν αλλάζει η ίδια η βάση: τα νούμερα της προηγούμενης δεν αφορούν
/// το νέο αρχείο, και μια αναμονή γι' αυτά θα κρατούσε ξένη εικόνα στην οθόνη.
void resetSharedDatabaseStatsThrottle() => _statsThrottle.reset();

/// Μόνο για τα τεστ: ο ρυθμιστής που φράζει τα στατιστικά.
@visibleForTesting
RefreshThrottle get databaseStatsThrottleForTest => _statsThrottle;

/// Ό,τι λέει **ποια** βάση κοιτάμε και **ποιος άλλος** είναι μέσα της.
///
/// Χωριστά από τις λίστες παραπάνω, γιατί απαντά σε άλλο ερώτημα και κοστίζει
/// αλλιώς:
///
/// 1. **Οι ανοιχτές συνεδρίες ανανεώνονται πάντα.** Είναι μία ανάγνωση
///    παρουσίας, και είναι η γραμμή που κρίνει αν πρέπει να τρέξεις σε
///    συνάδελφο πριν κλείσει την εφαρμογή του — π.χ. όταν η βάση αναβαθμίστηκε
///    και η έκδοσή του δεν τη διαβάζει πια.
/// 2. **Τα στατιστικά ανανεώνονται αραιά**, γιατί η μέτρηση όλων των πινάκων
///    είναι ακριβή και τα νούμερά της δεν κρίνουν τίποτα.
///
/// **Και τα δύο είναι `autoDispose`**, που είναι ο φυσικός φρουρός του κόστους:
/// όταν η οθόνη της βάσης δεν είναι ανοιχτή, δεν υπάρχει τίποτα να ανανεωθεί
/// και η κλήση δεν πληρώνει απολύτως τίποτα.
void refreshSharedDatabaseIdentityViews(Ref ref) {
  ref.invalidate(activeSessionsProvider);
  if (_statsThrottle.allow()) ref.invalidate(databaseBrowserStatsProvider);
}

/// Ξαναφορτώνει τις κοινές όψεις **χωρίς ποτέ να ρίξει την εφαρμογή**.
///
/// Το ξαναφόρτωμα είναι **νοικοκυριό**: τρέχει μόνο του, χωρίς ο χειριστής να
/// το ζητήσει, και η αποτυχία του δεν είναι δική του υπόθεση. Αν η βάση δεν
/// απαντά, το λέει ήδη η κόκκινη λωρίδα του φύλακα· ένας διάλογος «Άγνωστο
/// σφάλμα εφαρμογής» δεν προσθέτει τίποτα και διακόπτει τη δουλειά.
///
/// **Μία πόρτα, όχι δύο.** Ο φρουρός αλλαγών τύλιγε την κλήση σε `try/catch`,
/// η επαναφόρτωση στην επιστροφή του δικτύου όχι — και η ίδια συνάρτηση ήταν
/// ασφαλής από τη μία μεριά και θανατηφόρα από την άλλη. Την ασφάλεια την
/// κρατά πλέον η ίδια, ώστε κανένας καλών να μην μπορεί να την ξεχάσει.
///
/// Το σφάλμα δεν χάνεται: γράφεται στο ημερολόγιο ως **μη μοιραίο** — εκτός
/// αν την ανανέωση την πρόλαβε κλείσιμο της σύνδεσης (δες
/// [logBackgroundFailure]).
Future<void> refreshSharedDatabaseViewsSafely(Ref ref) async {
  final connection = currentConnectionGeneration();
  try {
    await refreshSharedDatabaseViews(ref);
  } catch (error, stack) {
    logBackgroundFailure(error, stack, startedOnConnection: connection);
  }
}

/// Ο φρουρός της κοινόχρηστης βάσης για αυτή τη συνεδρία.
///
/// Στήνεται από το κέλυφος (`main_shell`) ώστε να ζει όσο και η εφαρμογή: ο
/// μετρητής της πλευρικής μπάρας πρέπει να ενημερώνεται και όταν ο χρήστης
/// βρίσκεται σε άλλη οθόνη.
final sharedDatabaseChangeWatcherProvider =
    Provider<SharedDatabaseChangeWatcher>((ref) {
      // Η επιστροφή της βάσης είναι αλλαγή σαν κάθε άλλη — απλώς έρχεται
      // από το δίκτυο και όχι από συνάδελφο. Ο φύλακας τη διαπιστώνει σε
      // δευτερόλεπτα· χωρίς αυτή τη γραμμή η κόκκινη λωρίδα έσβηνε και οι
      // οθόνες έμεναν με το σφάλμα τους, λέγοντας «όλα καλά» και δείχνοντας
      // αποτυχία.
      //
      // ΜΟΝΟ στη μετάβαση «χαμένη → εντάξει»: το ξαναφόρτωμα κοστίζει
      // ερωτήματα και δεν έχει λόγο να τρέχει σε κάθε επιτυχημένο έλεγχο.
      ref.listen<DatabaseReachability>(databaseReachabilityProvider, (
        previous,
        next,
      ) {
        if (!isDatabaseReturn(previous, next)) return;
        unawaited(refreshSharedDatabaseViewsSafely(ref));
      });

      final tracker = appModalRouteTracker;
      final watcher = SharedDatabaseChangeWatcher(
        interval: kSharedDatabaseCheckInterval,
        readVersion: DatabaseHelper.instance.readDataVersion,
        isBusy: () => tracker.isUserBusy,
        onChanged: () => refreshSharedDatabaseViewsSafely(ref),
      );

      // Στα widget τεστ ο χρόνος είναι πλαστός και τρέχει κατά λεπτά μέσα σε
      // ένα `pump`: ένας παλμός των 12'' θα πυροδοτούσε και θα έμενε εκκρεμής,
      // ρίχνοντας κάθε τεστ που στήνει το κέλυφος. Ο φρουρός αφορά ζωντανή
      // κοινόχρηστη βάση — σε τεστ δεν έχει τι να φυλάξει. Η ίδια η κλάση μένει
      // καθαρή και ελέγχεται χωριστά, με ρητά `checkNow()`.
      if (Platform.environment['FLUTTER_TEST'] != 'true') watcher.start();

      // Μόλις κλείσει ο τελευταίος διάλογος, η κρατημένη ανανέωση εκτελείται
      // αμέσως — ο χρήστης βλέπει την αλήθεια χωρίς να περιμένει τον κύκλο.
      void flushPending() => watcher.flushPending();
      tracker.addAllClosedListener(flushPending);

      ref.onDispose(() {
        tracker.removeAllClosedListener(flushPending);
        watcher.dispose();
      });
      return watcher;
    });
