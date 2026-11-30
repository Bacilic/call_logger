import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/spell_check_provider.dart';

/// Ό,τι πρέπει να ξαναδιαβαστεί μετά από πλήρες καθάρισμα του πίνακα [table]
/// από τη Συντήρηση, πέρα από τις κοινές ανανεώσεις της οθόνης.
///
/// **Λεξικό χρήστη:** ο ορθογράφος ξαναφορτώνεται
/// ([refreshSpellCheckAfterUserWordsChanged]), αλλιώς οι λέξεις που μόλις
/// σβήστηκαν θα θεωρούνταν σωστές ως την επανεκκίνηση. Τα καθαρίσματα των
/// άλλων πινάκων δεν τον αγγίζουν.
void refreshAfterTableCleared(WidgetRef ref, String table) {
  if (table != 'user_dictionary') return;
  refreshSpellCheckAfterUserWordsChanged(ref);
}
