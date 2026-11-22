import 'package:call_logger/core/providers/settings_provider.dart';
import 'package:call_logger/core/providers/spell_check_provider.dart';
import 'package:call_logger/core/services/spell_check_service.dart';
import 'package:riverpod/misc.dart' show Override;

/// Για τεστ που ανοίγουν πεδίο με ορθογράφο χωρίς να ελέγχουν τον ίδιο τον
/// ορθογράφο: κενό λεξικό, χωρίς βάση και ρυθμίσεις.
List<Override> spellCheckTestOverrides({bool enabled = false}) => [
  enableSpellCheckProvider.overrideWith((ref) async => enabled),
  spellCheckServiceProvider.overrideWith((ref) async {
    final svc = LexiconSpellCheckService();
    await svc.init(lexiconVariants: {});
    return svc;
  }),
];
