import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../layout/calls_field_groups.dart';
import '../../provider/call_header_provider.dart';
import '../../../../core/providers/database_settings_route_intent_provider.dart';
import '../../provider/lookup_provider.dart';
import '../../../../core/providers/call_department_prefill_intent_provider.dart';
import '../../../../core/utils/run_after_next_frame.dart';
import '../../../directory/models/catalog_validation_rules.dart';
import '../../../directory/providers/catalog_validation_provider.dart';
import 'call_entry_selector_hooks.dart';
import 'caller_quick_add_bindings.dart';
import 'smart_entity_selector_widget.dart';

/// Ελάχιστο πλάτος γραμμής πεδίων ώστε να χωράει Τηλ. + Καλών. + Τμήμα + Εξοπλισμός + κενά + ×.
/// Πεδία ~120+220+160+150 + 3×12 (κενά) + 4 (πριν trailing) + 40 (κουμπί καθαρισμού) ≈ 750.
const double kCallHeaderRowMinWidth = 790;

/// Κενό μεταξύ πεδίων στη γραμμή [SmartEntitySelectorWidget].
const double _kHeaderFieldGap = 12.0;

/// Κενό πριν τα trailing στοιχεία + ελάχιστο πλάτος κουμπιού «Καθαρισμός όλων».
const double _kHeaderTrailingGap = 4.0;
const double _kHeaderClearAllButtonWidth = 48.0;

/// Χώρος εκτός πεδίων στην ίδια Row: 3 κενά, trailing gap, κουμπί ×.
const double _kHeaderGapsAndIcons =
    _kHeaderFieldGap * 3 + _kHeaderTrailingGap + _kHeaderClearAllButtonWidth;

/// Αναλογίες πλάτους πεδίων (άθροισμα 96· κανονικοποιούνται στο 1.0).
const double _kHeaderWidthRatioPhone = 0.18;
const double _kHeaderWidthRatioCaller = 0.34;
const double _kHeaderWidthRatioDept = 0.24;
const double _kHeaderWidthRatioEquipment = 0.20;
const double _kHeaderWidthRatioSum =
    _kHeaderWidthRatioPhone +
    _kHeaderWidthRatioCaller +
    _kHeaderWidthRatioDept +
    _kHeaderWidthRatioEquipment;

/// Header φόρμα εισαγωγής κλήσης: Τηλέφωνο, Καλούντας, Τμήμα, Κωδικός Εξοπλισμού.
class CallHeaderForm extends ConsumerStatefulWidget {
  const CallHeaderForm({
    super.key,
    this.compactFieldCentering = false,
    this.compactExternalVerticalCentering = false,
  });

  /// Συμπτυγμένη όψη: κάθετο κέντρο της γραμμής πεδίων (όχι ολόκληρου μπλοκ με κενό τίτλο).
  final bool compactFieldCentering;

  /// Συμπτυγμένη όψη: ο γονέας διαχειρίζεται τα Spacer· δεν εισάγονται εσωτερικά.
  final bool compactExternalVerticalCentering;

  @override
  ConsumerState<CallHeaderForm> createState() => _CallHeaderFormState();
}

class _CallHeaderFormState extends ConsumerState<CallHeaderForm> {
  final GlobalKey<SmartEntitySelectorWidgetState> _selectorKey =
      GlobalKey<SmartEntitySelectorWidgetState>();

  @override
  void initState() {
    super.initState();
    // Η οθόνη Κλήσεων φτιάχνει νέα φόρμα σε κάθε αλλαγή όψης· η παλιά μένει
    // ορατή όσο διαρκεί η μετάβαση και κρατά ακόμη την εστίαση.
    runAfterNextFrame(() {
      if (!mounted) return;
      _selectorKey.currentState?.takeOverFocusFromOutgoingForm();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(callDepartmentPrefillIntentProvider, (previous, next) {
      if (next == null || next.trim().isEmpty) return;
      ref.read(callDepartmentPrefillIntentProvider.notifier).clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final lookup = ref.read(lookupServiceProvider).value?.service;
        final dept = lookup?.findDepartmentByName(next.trim());
        final notifier = ref.read(callHeaderProvider.notifier);
        if (dept != null) {
          notifier.selectDepartment(dept);
        } else {
          notifier.updateDepartmentText(next.trim());
        }
      });
    });

    final header = ref.watch(callHeaderProvider);
    final lookupAsync = ref.watch(lookupServiceProvider);
    final lookupBundle = lookupAsync.value;
    final lookupService = lookupBundle?.service;
    final lookupLoadError = lookupBundle?.loadError;
    final lookupLoadErrorDetails = lookupBundle?.loadErrorDetails;
    // «Τι είναι εσωτερικό» — κρίνει αν το «+» προσφέρει το τηλέφωνο.
    final validationRules =
        ref.watch(catalogValidationRulesProvider).value ??
        const CatalogValidationRules();

    final hasAnyContent = ref.watch(
      callHeaderProvider.select((s) => s.hasAnyContent),
    );
    final theme = Theme.of(context);

    Future<void> onAddAssociationPressed() {
      return buildCallerQuickAddController(
        ref: ref,
        context: context,
        messenger: ScaffoldMessenger.of(context),
      ).run(lookupService, rules: validationRules);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final mw = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        // Διαθέσιμο πλάτος μείον κενά και κουμπί × — το άθροισμα πεδίων + _kHeaderGapsAndIcons ≤ mw.
        final available = (mw - _kHeaderGapsAndIcons).clamp(
          0.0,
          double.infinity,
        );
        var w1 = available * _kHeaderWidthRatioPhone / _kHeaderWidthRatioSum;
        var w2 = available * _kHeaderWidthRatioCaller / _kHeaderWidthRatioSum;
        var wDept = available * _kHeaderWidthRatioDept / _kHeaderWidthRatioSum;
        var w3 =
            available * _kHeaderWidthRatioEquipment / _kHeaderWidthRatioSum;
        // Ασφάλεια αριθμητικής ακρίβειας: ποτέ overflow στη Row (υπολογισμός υπολοίπου στο τελευταίο πεδίο).
        final fieldsSum = w1 + w2 + wDept + w3;
        if (fieldsSum > available && fieldsSum > 0) {
          final scale = available / fieldsSum;
          w1 *= scale;
          w2 *= scale;
          wDept *= scale;
          w3 *= scale;
        }
        w3 = (available - w1 - w2 - wDept).clamp(0.0, double.infinity);
        final equipmentColumnOffset =
            w1 +
            _kHeaderFieldGap +
            w2 +
            _kHeaderFieldGap +
            wDept +
            _kHeaderFieldGap;
        final titleText = CallsScreenTitleResolver.resolve(header);
        final showTitleRow = !widget.compactFieldCentering;

        final formCore = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showTitleRow) ...[
              SizedBox(
                height: 34,
                child: Stack(
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        titleText,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (header.needsAssociation(
                      lookupService,
                      rules: validationRules,
                    ))
                      Positioned(
                        left: equipmentColumnOffset,
                        width: w3,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Tooltip(
                            message:
                                header.associationTooltip(
                                  lookupService,
                                  rules: validationRules,
                                ) ??
                                '',
                            child: TextButton(
                              onPressed: onAddAssociationPressed,
                              style: TextButton.styleFrom(
                                foregroundColor: header.associationColor(
                                  lookupService,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                              ),
                              child: Text(
                                header.associationLabel(
                                  lookupService,
                                  rules: validationRules,
                                ),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: header.associationColor(lookupService),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (lookupLoadError != null && lookupLoadError.isNotEmpty)
              Material(
                color: theme.colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: theme.colorScheme.onErrorContainer,
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              lookupLoadError,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onErrorContainer,
                              ),
                            ),
                            if (lookupLoadErrorDetails != null &&
                                lookupLoadErrorDetails.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              SelectableText(
                                lookupLoadErrorDetails,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      // Δύο διέξοδοι, γιατί οι αιτίες είναι δύο ειδών: το
                      // δίκτυο που ξαναήρθε λύνεται με μια επαναδοκιμή, ενώ το
                      // χαλασμένο αρχείο θέλει άλλη βάση ή επαναφορά. Με μόνο
                      // την «Επαναδοκιμή» η δεύτερη περίπτωση ήταν αδιέξοδο:
                      // ξαναφόρτωνε τον ίδιο κατάλογο από την ίδια βάση.
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () {
                              ref.invalidate(lookupServiceProvider);
                              // Άμεσο flush εκτός build ώστε να μη μείνει
                              // «dirty» και ξεπλυθεί σύγχρονα στο επόμενο build
                              // της οθόνης κλήσεων.
                              ref.read(lookupServiceProvider);
                            },
                            child: const Text('Επαναδοκιμή'),
                          ),
                          TextButton.icon(
                            key: const ValueKey(
                              'lookup_error_open_db_settings',
                            ),
                            onPressed: () {
                              // Το άνοιγμα το κάνει το κέλυφος: μόνο εκείνο
                              // κρατά τον χειριστή «άλλαξε η βάση».
                              ref
                                  .read(
                                    databaseSettingsRouteIntentProvider
                                        .notifier,
                                  )
                                  .open(DatabaseSettingsTab.database);
                            },
                            icon: const Icon(Icons.dataset_linked, size: 18),
                            label: const Text('Ρυθμίσεις Βάσης'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            SmartEntitySelectorWidget(
              key: _selectorKey,
              provider: callSmartEntityProvider,
              w1: w1,
              w2: w2,
              wDept: wDept,
              w3: w3,
              callEntryHooks: callEntrySelectorHooks(ref),
              trailingRowChildren: [
                const SizedBox(width: _kHeaderTrailingGap),
                SizedBox(
                  width: _kHeaderClearAllButtonWidth,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Αόρατος placeholder ίδιου ύψους με τη γραμμή ετικέτας (label)
                      // των πεδίων, ώστε το κόκκινο × να κατέβει στο κέντρο του
                      // TextField και να ευθυγραμμιστεί με τα × των πεδίων.
                      // Κείμενο = ένα κενό: κρατά το ύψος γραμμής χωρίς να αυξάνει
                      // το πλάτος (αλλιώς προκαλείται overflow στη Row).
                      Opacity(
                        opacity: 0,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Icon(Icons.circle, size: 16),
                            Text(' ', style: theme.textTheme.labelMedium),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      IgnorePointer(
                        ignoring: !hasAnyContent,
                        child: AnimatedOpacity(
                          opacity: hasAnyContent ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 180),
                          child: AnimatedScale(
                            scale: hasAnyContent ? 1.0 : 0.0,
                            duration: const Duration(milliseconds: 180),
                            child: IconButton(
                              icon: Icon(
                                Icons.clear,
                                color: theme.colorScheme.error,
                              ),
                              tooltip: 'Καθαρισμός όλων των πεδίων',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 40,
                                minHeight: 40,
                              ),
                              onPressed: () => _selectorKey.currentState
                                  ?.performClearAllFields(),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        );

        if (widget.compactFieldCentering &&
            !widget.compactExternalVerticalCentering) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [const Spacer(), formCore, const Spacer()],
          );
        }

        return formCore;
      },
    );
  }
}
