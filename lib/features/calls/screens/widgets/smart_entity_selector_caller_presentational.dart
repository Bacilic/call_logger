import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/lookup_service.dart';
import '../../../../core/utils/name_parser.dart';
import '../../../directory/providers/catalog_validation_provider.dart';
import '../../provider/smart_entity_selector_provider.dart';

/// Οπτική ανατροφοδότηση: πώς θα ερμηνευτεί το κείμενο Καλούντα (Όνομα / Επώνυμο).
///
/// Όταν το κείμενο μοιάζει γραμμένο ανάποδα («Ψαρρά Ελένη» αντί για «Ελένη
/// Ψαρρά»), το λέει εδώ, πριν το «Προσθήκη» δημιουργήσει υπάλληλο με
/// ανάποδα πεδία. Μόνο προειδοποίηση — η καταχώρηση δεν εμποδίζεται.
class CallerNameParseHint extends ConsumerWidget {
  const CallerNameParseHint({
    super.key,
    required this.header,
    required this.theme,
  });

  final SmartEntitySelectorState header;
  final ThemeData theme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (header.selectedCaller != null) return const SizedBox.shrink();
    if (header.isUnknownCaller) return const SizedBox.shrink();
    final text = header.callerDisplayText.trim();
    if (text.isEmpty) return const SizedBox.shrink();

    final parsed = NameParserUtility.parse(text);
    final style = theme.textTheme.bodySmall ?? const TextStyle();
    final reversed = ref
        .watch(catalogValidationServiceProvider)
        .asData
        ?.value
        .reversedNameVerdict(
          firstName: parsed.firstName,
          lastName: parsed.lastName,
          catalog: LookupService.instance.reversedNameDetector,
        );
    final parseLine = RichText(
      textScaler: TextScaler.noScaling,
      text: TextSpan(
        style: style.copyWith(color: theme.colorScheme.onSurface),
        children: [
          TextSpan(
            text: 'Όνομα: ${parsed.firstName} ',
            style: style.copyWith(color: theme.colorScheme.primary),
          ),
          TextSpan(
            text: '- Επώνυμο: ${parsed.lastName}',
            style: style.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          parseLine,
          if (reversed != null)
            Padding(
              key: const ValueKey('caller_reversed_name_warning'),
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '⚠ ${reversed.message}. Γράψτε πρώτα το όνομα και μετά το '
                'επώνυμο.',
                style: style.copyWith(color: Colors.orange.shade800),
              ),
            ),
        ],
      ),
    );
  }
}
