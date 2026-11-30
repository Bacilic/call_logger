import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../provider/call_entry_provider.dart';
import '../provider/call_header_provider.dart';
import 'calls_field_groups_provider.dart';

/// Ξεπλένει ρητά την αλυσίδα providers της οθόνης κλήσεων ΕΚΤΟΣ φάσης build.
///
/// Το πρώτο `ref.watch` της οθόνης κλήσεων είναι το [callsScreenIsExpandedProvider]
/// (`calls_screen_layout.dart`), το οποίο εξαρτάται από το [callsFieldGroupsProvider]
/// και εκείνο με τη σειρά του από το [callHeaderProvider]. Όταν η φόρμα μεταλλάσσεται
/// ενώ η οθόνη κλήσεων ΔΕΝ είναι προσαρτημένη, η αλυσίδα μένει «dirty» χωρίς listeners
/// και ξεπλένεται σύγχρονα μέσα στο επόμενο build της οθόνης — τότε το Riverpod καλεί
/// `markNeedsBuild` στο `UncontrolledProviderScope` κατά τη φάση build και η εφαρμογή
/// καταρρέει με «setState() or markNeedsBuild() called during build».
///
/// Οι καλούντες βρίσκονται πάντα εκτός build (callback κουμπιού, μετά από `await`
/// διαλόγου, ή post-frame callback), οπότε το ξέπλυμα γίνεται σύγχρονα εδώ.
void flushCallsScreenProviderChain(WidgetRef ref) {
  _readCallsScreenChain(ref.read);
}

/// Το ίδιο, μέσω του κατόχου των providers: για ροές που ίσως έχουν χάσει
/// την οθόνη τους μέσα σε αναμονή (`FlowAnchor`).
void flushCallsScreenProviderChainOn(ProviderContainer container) {
  _readCallsScreenChain(container.read);
}

/// Η αλυσίδα σε ΕΝΑ σημείο: αν προστεθεί κρίκος, ενημερώνεται μόνο εδώ.
///
/// Δέχεται το `read` ως συνάρτηση ώστε να μη διπλογράφεται η αλυσίδα αν κάποτε
/// χρειαστεί δεύτερος τρόπος ανάγνωσης.
void _readCallsScreenChain(T Function<T>(Provider<T>) read) {
  read(callsFieldGroupsProvider);
  read(callsScreenIsExpandedProvider);
}

/// Ξέπλυμα της αλυσίδας των Κλήσεων μετά από **μαζική ενέργεια Καταλόγου**.
///
/// Κάθε μαζική διαγραφή ή επεξεργασία ακυρώνει το `lookupServiceProvider`. Όταν
/// η ενέργεια γίνεται από τον Κατάλογο, η οθόνη κλήσεων ΔΕΝ είναι
/// προσαρτημένη: η αλυσίδα `callsScreenIsExpandedProvider` →
/// `callsFieldGroupsProvider` → `lookupServiceProvider` μένει «dirty χωρίς
/// listeners» και ξεπλένεται αργότερα **σύγχρονα μέσα σε build** — όταν αλλάξει
/// το `TickerMode` επειδή άνοιξε ή έκλεισε διάλογος — ρίχνοντας
/// «setState() called during build».
///
/// Γιατί εδώ και όχι μέσα στο `refreshDirectoryCaches`: εκείνο καλείται και από
/// τον `callSmartEntityProvider`, που ανήκει στην ίδια αλυσίδα — ένα `ref.read`
/// από εκεί δίνει `CircularDependencyError`. Από το widget layer δεν υπάρχει
/// κύκλος.
///
/// Το ξέπλυμα γίνεται **τώρα** όταν είμαστε εκτός build, αλλιώς αναβάλλεται στο
/// επόμενο frame — ίδιος έλεγχος φάσης με το [invalidateDatabaseScopedCaches].
/// Οι καλούντες βρίσκονται συνήθως μετά από `await`, δηλαδή σε idle φάση.
void flushCallsChainAfterDirectoryMutation(WidgetRef ref) {
  _flushAfterDirectoryMutation(() => ref.context.mounted, ref.read);
}

/// Το ίδιο, για ροές που ίσως έχουν χάσει την οθόνη τους μέσα σε αναμονή
/// (`FlowAnchor`): ο κάτοχος των providers ζει όσο η εφαρμογή, οπότε το
/// ξέπλυμα γίνεται πάντα.
void flushCallsChainAfterDirectoryMutationOn(ProviderContainer container) {
  _flushAfterDirectoryMutation(() => true, container.read);
}

void _flushAfterDirectoryMutation(
  bool Function() stillValid,
  T Function<T>(Provider<T>) read,
) {
  final phase = SchedulerBinding.instance.schedulerPhase;
  final safeToRunNow =
      phase == SchedulerPhase.idle ||
      phase == SchedulerPhase.postFrameCallbacks;
  if (safeToRunNow) {
    _readCallsScreenChain(read);
    return;
  }
  SchedulerBinding.instance.addPostFrameCallback((_) {
    if (!stillValid()) return;
    _readCallsScreenChain(read);
  });
}

/// Πλήρης εκκαθάριση της φόρμας κλήσης — η ΜΟΝΑΔΙΚΗ έγκυρη διαδρομή.
///
/// CONTRACT (μην αλλοιωθεί): η εκκαθάριση είναι ΜΙΑ αδιαίρετη ενέργεια πέντε
/// βημάτων. Αν παραλειφθεί έστω ένα, μένουν «κολλημένες» επιβεβαιώσεις πεδίων,
/// μάνταλο μεγάλης προβολής από ακυρωμένη κλήση, ή — χειρότερα — σημειώσεις της
/// προηγούμενης κλήσης που ξαναεμφανίζονται στην επόμενη. ΚΑΘΕ σημείο που
/// καθαρίζει τη φόρμα (κουμπί «Εκκαθάριση», κόκκινο ×, διάλογος-φρουρός αλλαγής
/// βάσης, μελλοντικές ροές) οφείλει να καλεί **μία από τις δύο** συναρτήσεις
/// αυτού του αρχείου αντί να επαναλαμβάνει τα βήματα.
void clearCallFormCompletely(WidgetRef ref) => _clearCallForm(ref.read);

/// Η ίδια πλήρης εκκαθάριση, μέσα από το [container] αντί για οθόνη.
///
/// Για ροές που καθαρίζουν τη φόρμα **μετά από διάλογο**: όσο ο διάλογος
/// είναι ανοιχτός, η οθόνη που τον άνοιξε μπορεί να κλείσει, και το `ref` της
/// δεν διαβάζεται πια. Το [container] ζει όσο η εφαρμογή.
void clearCallFormCompletelyIn(ProviderContainer container) =>
    _clearCallForm(container.read);

void _clearCallForm(T Function<T>(ProviderListenable<T>) read) {
  read(callHeaderProvider.notifier).clearAll();
  read(callEntryProvider.notifier).reset();
  read(callsFieldConfirmationsProvider.notifier).resetAll();
  read(callsScreenExpandedLatchProvider.notifier).release();
  _readCallsScreenChain(read);
}

/// Ίδια εκκαθάριση, αλλά η οθόνη **μένει ανοιχτή** — το κόκκινο × των πεδίων.
///
/// Η μόνη διαφορά από την πλήρη είναι το μάνταλο: το × το πατά κάποιος που
/// θέλει να ξαναγράψει αμέσως, και η σύμπτυξη θα του έκλεινε τη φόρμα μπροστά
/// στα μάτια. Γράφεται εδώ, δίπλα στην πλήρη, ώστε οι δύο παραλλαγές να μην
/// μπορούν να αποκλίνουν: ό,τι προστεθεί στην εκκαθάριση το κερδίζουν και οι δύο.
void clearCallFormKeepingScreenExpanded(WidgetRef ref) {
  clearCallFormCompletely(ref);
  ref.read(callsScreenExpandedLatchProvider.notifier).engage();
}
