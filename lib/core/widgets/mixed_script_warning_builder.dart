import 'package:flutter/material.dart';

import '../utils/mixed_script_search_warning.dart';

/// Ξαναχτίζει ένα πεδίο αναζήτησης με την προειδοποίηση ανάμειξης αλφαβήτων
/// του τρέχοντος κειμένου (`null` όταν δεν υπάρχει).
///
/// Το πεδίο τη βάζει στο `errorText` του, ώστε να κοκκινίσει και να δείξει το
/// μήνυμα από κάτω. Ακούει μόνο τον [controller]: δεν ξαναχτίζει τίποτα άλλο
/// της οθόνης σε κάθε πλήκτρο.
class MixedScriptWarningBuilder extends StatelessWidget {
  const MixedScriptWarningBuilder({
    super.key,
    required this.controller,
    required this.builder,
  });

  final TextEditingController controller;
  final Widget Function(BuildContext context, String? warning) builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) =>
          builder(context, mixedScriptSearchWarning(value.text)),
    );
  }
}
