import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../services/spell_check_service.dart';
import 'core_lexicon_provider.dart';
import 'greek_dictionary_provider.dart';

/// Ορθογραφικό λεξικό: πυρήνας (αν φορτωμένος) + `user_dictionary` στη βάση.
final spellCheckServiceProvider = FutureProvider<LexiconSpellCheckService>((
  ref,
) async {
  ref.watch(coreLexiconProvider);
  final dict = ref.watch(greekDictionaryServiceProvider);
  final svc = LexiconSpellCheckService();
  ref.onDispose(svc.dispose);
  await svc.init(lexiconVariants: dict.stripKeyToVariantsMap);
  return svc;
});

/// Ξέπλυμα της αλυσίδας λεξικού ΕΚΤΟΣ φάσης build.
///
/// Κάθε `ref.invalidate(coreLexiconProvider)` (ή του ορθογράφου) οφείλει να το
/// καλεί αμέσως μετά: ο [greekDictionaryServiceProvider] και ο
/// [spellCheckServiceProvider] παρακολουθούν τον πυρήνα με `watch`. Αν οι
/// συνδρομές τους είναι σε παύση (η οθόνη Κλήσεων δεν είναι ορατή), μένουν
/// «dirty» και ξεπλένονται σύγχρονα μέσα στο επόμενο build που τους διαβάζει
/// (πεδία με ορθογράφο, φόρμες καταλόγου) → «setState() called during build».
void flushLexiconProviderChain(WidgetRef ref) {
  _flushLexiconChain(() => ref.context.mounted, ref.read);
}

void _flushLexiconChain(
  bool Function() stillValid,
  T Function<T>(ProviderListenable<T>) read,
) {
  void run() {
    if (!stillValid()) return;
    _readLexiconChain(read);
  }

  final phase = SchedulerBinding.instance.schedulerPhase;
  final safeToRunNow =
      phase == SchedulerPhase.idle ||
      phase == SchedulerPhase.postFrameCallbacks;
  if (safeToRunNow) {
    run();
    return;
  }
  SchedulerBinding.instance.addPostFrameCallback((_) => run());
}

/// Οι λέξεις του χρήστη άλλαξαν στη βάση (σβήστηκαν ή προστέθηκαν έξω από
/// τον ίδιο τον ορθογράφο): ο ορθογράφος τις διαβάζει μία φορά, όταν ξεκινά,
/// και τις κρατά στη μνήμη — χωρίς νέο διάβασμα, μια σβησμένη λέξη θα
/// θεωρούνταν σωστή ως την επανεκκίνηση. Ο πυρήνας του λεξικού δεν άλλαξε,
/// οπότε ξαναφορτώνεται μόνο ο ορθογράφος, με το ξέπλυμα εκτός build.
///
/// Κάθε διαδρομή που γράφει στο λεξικό χρήστη χωρίς να περνά από τον
/// ορθογράφο καλεί αυτή εδώ: Συντήρηση (πλήρες καθάρισμα), «Διαγραφή» λέξης
/// στο Λεξικό, αναθεώρηση με ΤΝ.
void refreshSpellCheckAfterUserWordsChanged(WidgetRef ref) {
  ref.invalidate(spellCheckServiceProvider);
  flushLexiconProviderChain(ref);
}

/// Το ίδιο, για ροές που ίσως έχουν χάσει την οθόνη τους μέσα σε αναμονή
/// (`FlowAnchor`): ο ορθογράφος ξαναφορτώνεται ακόμη κι αν ο χρήστης έφυγε.
void refreshSpellCheckAfterUserWordsChangedOn(ProviderContainer container) {
  container.invalidate(spellCheckServiceProvider);
  _flushLexiconChain(() => true, container.read);
}

// Η αλυσίδα σε ΕΝΑ σημείο: αν προστεθεί κρίκος, ενημερώνεται μόνο εδώ.
void _readLexiconChain(T Function<T>(ProviderListenable<T>) read) {
  read(coreLexiconProvider);
  read(greekDictionaryServiceProvider);
  read(spellCheckServiceProvider);
}
