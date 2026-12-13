import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/history_entity_display_utils.dart';
import '../../../../core/providers/main_nav_request_provider.dart';
import '../../../../core/widgets/main_nav_destination.dart';
import '../../../directory/services/equipment_form_launcher.dart';
import '../../../history/providers/history_provider.dart';
import '../../../history/utils/history_navigation_feedback.dart';
import '../../models/call_model.dart';
import '../../provider/calls_dashboard_providers.dart';
import '../../../../core/utils/text_layout_utils.dart';
import 'equipment_printers_dialog.dart';
import 'user_logoff_dialog.dart';

DateTime? _equipmentRecentParseSqlDateOnly(String? raw) {
  final s = raw?.trim();
  if (s == null || s.isEmpty) return null;
  final parts = s.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  return DateTime(y, m, d);
}

/// Πρώτη στήλη: `ηη-μμ-εε ώρα` (αν υπάρχει `date`), αλλιώς μόνο ώρα / `--:--`.
String _equipmentRecentDateTimeLabel(CallModel c) {
  final t = (c.time ?? '').trim();
  final timePart = t.isEmpty ? '--:--' : t;
  final d = _equipmentRecentParseSqlDateOnly(c.date);
  if (d == null) return timePart;
  final dd = d.day.toString().padLeft(2, '0');
  final mm = d.month.toString().padLeft(2, '0');
  final yy = (d.year % 100).toString().padLeft(2, '0');
  return '$dd-$mm-$yy $timePart';
}

/// Κατηγορία· αν κενή → σημειώσεις (`issue`)· αν και αυτό κενό → παύλα.
///
/// Κατηγορία που διαγράφηκε από τον Κατάλογο φέρει «(διαγραμμένο)», όπως στο
/// Ιστορικό κλήσεων.
String _equipmentRecentCategoryOrNotesLine(CallModel c) {
  final category = (c.category ?? '').trim();
  if (category.isNotEmpty) {
    return historyDeletedDisplayLabel(
      category,
      isDeleted: c.categoryLinkedDeleted,
      deletedSuffix: kCatalogEntityDeletedSuffix,
    );
  }
  final notes = (c.issue ?? '').trim();
  if (notes.isNotEmpty) return notes;
  return '—';
}

/// Η γραμμή δείχνει διαγραμμένη κατηγορία — όχι σημειώσεις στη θέση της.
bool _categoryIsDeleted(CallModel c) =>
    c.categoryLinkedDeleted && (c.category ?? '').trim().isNotEmpty;

String _equipmentRecentCardClipboardText(
  String equipmentCode,
  List<CallModel> calls,
) {
  final buf = StringBuffer()..writeln('Ιστορικό Εξοπλισμού: $equipmentCode');
  for (final c in calls) {
    buf.writeln(
      '${_equipmentRecentDateTimeLabel(c)}\t${_equipmentRecentCategoryOrNotesLine(c)}',
    );
  }
  return buf.toString().trimRight();
}

enum _EquipmentRecentTitleMenu {
  copyAll,
  openHistory,
  openEquipmentEdit,
  logoffUser,
  stationPrinters,
}

/// Οροφή πλάτους κάρτας ιστορικού εξοπλισμού (βλ. σταθερά στήλης layout).
const double _kEquipmentRecentCardMaxWidth = 560;

/// Σταθερό πλάτος στήλης ημερομηνίας/ώρας στις γραμμές της κάρτας.
const double _kEquipmentRecentDateColWidth = 132;

/// Εσωτερικό περιθώριο κάρτας (12px αριστερά + 12px δεξιά).
const double _kEquipmentRecentCardHorizontalPadding = 24;

/// Ελάχιστο ωφέλιμο πλάτος ώστε τίτλος + μενού ⋮ να μη συνθλίβονται.
const double _kEquipmentRecentMinContentWidth = 280;

/// ΚΑΝΟΝΑΣ: «έξυπνο» πλάτος κάρτας ιστορικού — καθορίζεται από την πιο
/// επιμήκη εγγραφή που εμφανίζεται, με οροφή [_kEquipmentRecentCardMaxWidth].
/// Οι κάρτες ιστορικού δεν απλώνονται ανεξέλεγκτα ούτε αφήνουν νεκρό κενό.
double _equipmentRecentSmartCardWidth(
  BuildContext context,
  ThemeData theme,
  List<CallModel> calls,
) {
  final textScaler = MediaQuery.textScalerOf(context);
  final lineStyle = theme.textTheme.bodyMedium ?? const TextStyle();

  var maxLine = 0.0;
  for (final c in calls) {
    final w = singleLineTextWidth(
      text: _equipmentRecentCategoryOrNotesLine(c),
      style: lineStyle,
      textScaler: textScaler,
    );
    if (w > maxLine) maxLine = w;
  }

  final contentW = math.max(
    _kEquipmentRecentMinContentWidth,
    _kEquipmentRecentDateColWidth + 8 + maxLine,
  );
  return math.min(
    _kEquipmentRecentCardMaxWidth,
    contentW + _kEquipmentRecentCardHorizontalPadding,
  );
}

class EquipmentRecentCallsPanel extends ConsumerWidget {
  const EquipmentRecentCallsPanel({super.key, required this.equipmentCode});

  final String equipmentCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = equipmentCode.trim();
    if (code.isEmpty) return const SizedBox.shrink();
    final asyncCalls = ref.watch(recentCallsByEquipmentProvider(code));
    return asyncCalls.when(
      data: (calls) {
        if (calls.isEmpty) return const SizedBox.shrink();
        final theme = Theme.of(context);
        return LayoutBuilder(
          builder: (context, constraints) {
            final parentMax = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
            final cardWidth = math.min(
              _equipmentRecentSmartCardWidth(context, theme, calls),
              parentMax,
            );
            return Align(
              alignment: Alignment.topLeft,
              widthFactor: 1,
              heightFactor: 1,
              child: SizedBox(
                width: cardWidth,
                child: Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                'Ιστορικό Εξοπλισμού',
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            PopupMenuButton<_EquipmentRecentTitleMenu>(
                              tooltip: 'Ενέργειες',
                              icon: const Icon(Icons.more_vert, size: 22),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 40,
                                minHeight: 36,
                              ),
                              onSelected: (action) {
                                switch (action) {
                                  case _EquipmentRecentTitleMenu.copyAll:
                                    final text =
                                        _equipmentRecentCardClipboardText(
                                          code,
                                          calls,
                                        );
                                    Clipboard.setData(
                                      ClipboardData(text: text),
                                    );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Το κείμενο αντιγράφηκε στο πρόχειρο',
                                              ),
                                            ),
                                          );
                                    }
                                  case _EquipmentRecentTitleMenu.openHistory:
                                    final messenger = ScaffoldMessenger.of(
                                      context,
                                    );
                                    final cleared = ref
                                        .read(historyFilterProvider.notifier)
                                        .focus(keyword: code);
                                    ref
                                        .read(mainNavRequestProvider.notifier)
                                        .request(
                                          const MainNavRequest(
                                            destination:
                                                MainNavDestination.history,
                                          ),
                                        );
                                    showHistoryFiltersClearedSnackBar(
                                      messenger,
                                      cleared,
                                    );
                                  case _EquipmentRecentTitleMenu
                                      .openEquipmentEdit:
                                    EquipmentFormLauncher.openByCode(
                                      context,
                                      ref,
                                      code,
                                    );
                                  case _EquipmentRecentTitleMenu.logoffUser:
                                    showUserLogoffDialog(
                                      context,
                                      equipmentCode: code,
                                    );
                                  case _EquipmentRecentTitleMenu
                                      .stationPrinters:
                                    showEquipmentPrintersDialog(
                                      context,
                                      equipmentCode: code,
                                    );
                                }
                              },
                              itemBuilder: (ctx) => [
                                const PopupMenuItem(
                                  value: _EquipmentRecentTitleMenu.copyAll,
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.copy),
                                    title: Text('Αντιγραφή Κειμένου'),
                                    subtitle: Text(
                                      'Αντιγράφει όλες τις γραμμές για επικόλληση',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: _EquipmentRecentTitleMenu.openHistory,
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.history),
                                    title: Text('Μετάβαση στο Ιστορικό'),
                                    subtitle: Text(
                                      'Φίλτρο αναζήτησης με τον κωδικό εξοπλισμού',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: _EquipmentRecentTitleMenu
                                      .openEquipmentEdit,
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.edit_outlined),
                                    title: Text('Άνοιγμα Καρτέλας Εξοπλισμού'),
                                    subtitle: Text(
                                      'Άμεσο άνοιγμα φόρμας επεξεργασίας εξοπλισμού',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                                const PopupMenuDivider(),
                                const PopupMenuItem(
                                  value: _EquipmentRecentTitleMenu.logoffUser,
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.logout),
                                    title: Text('Αποσύνδεση Χρήστη…'),
                                    subtitle: Text(
                                      'Τερματισμός συνεδρίας στον διακομιστή',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                                const PopupMenuItem(
                                  value:
                                      _EquipmentRecentTitleMenu.stationPrinters,
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.print_outlined),
                                    title: Text('Εκτυπωτές στον Διακομιστή…'),
                                    subtitle: Text(
                                      'Ουρές εκτύπωσης και εκκαθάριση για αυτόν τον υπολογιστή',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        for (final c in calls)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 132,
                                  child: Text(
                                    _equipmentRecentDateTimeLabel(c),
                                    style: theme.textTheme.bodySmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _equipmentRecentCategoryOrNotesLine(c),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontStyle: _categoryIsDeleted(c)
                                          ? FontStyle.italic
                                          : null,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
      loading: () => const Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: EdgeInsets.all(12),
          child: SizedBox(
            height: 60,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        ),
      ),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}
