// ΑΞΙΟΛΟΓΗΘΗΚΕ ΓΙΑ ΔΙΑΣΠΑΣΗ — ΜΕΝΕΙ ΩΣ ΕΧΕΙ (11/10/2026).
//
// Ρόλος: ένας — πώς φαίνεται το παράθυρο «Αναφορές Εκκρεμοτήτων»: εύρος
// ημερομηνιών, κάρτες δεικτών, διαγράμματα υπολοίπου και προέλευσης, κάρτα
// συμπεράσματος, προσαρμογή διάταξης στο πλάτος.
//
// Γιατί δεν διασπάστηκε: οι υπολογισμοί έχουν ήδη φύγει — τα νούμερα έρχονται
// έτοιμα από τα δεδομένα των εκκρεμοτήτων (με δικά τους τεστ). Το αρχείο είναι
// ήδη χωρισμένο σε μικρά, αυτοτελή κομμάτια οθόνης, ένα ανά κάρτα/διάγραμμα.
//
// Τι θα το άλλαζε: ερώτημα βάσης ή υπολογισμός δεικτών μέσα στην οθόνη. Τα
// τρία κείμενα (διάρκεια, προέλευση, συμπέρασμα) ζουν ήδη έξω, στο
// `task_analytics_texts.dart`, με δικά τους τεστ.

import 'dart:math' as math;
import 'dart:ui';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/widgets/calendar_range_picker.dart';
import '../../../core/utils/user_facing_error_messages.dart';
import '../models/task_analytics_date_preset.dart';
import '../models/task_analytics_summary.dart';
import '../providers/task_analytics_date_provider.dart';
import '../providers/task_analytics_provider.dart';
import '../utils/task_analytics_texts.dart';
import 'equal_height_card_grid.dart';
import '../../../core/utils/greek_number_format.dart';

class TaskAnalyticsBottomSheet extends ConsumerWidget {
  const TaskAnalyticsBottomSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final analyticsFilter = ref.watch(taskAnalyticsFilterProvider);
    final asyncSummary = ref.watch(taskAnalyticsProvider);
    final asyncDates = ref.watch(taskAnalyticsDateProvider);
    final theme = Theme.of(context);
    final dateRangeText =
        '${DateFormat('dd/MM/yyyy').format(analyticsFilter.startDate)} - '
        '${DateFormat('dd/MM/yyyy').format(analyticsFilter.endDate)}';
    final activePreset = asyncDates.value?.activePreset;
    final selectedPresetDays = activePreset?.presetDayCount;
    final allRangeSelected = activePreset == TaskAnalyticsDatePreset.all;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          color: const Color(0xFFF8FAFC),
          padding: EdgeInsets.fromLTRB(
            16,
            14,
            16,
            16 + MediaQuery.of(context).viewPadding.bottom,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0E7FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.analytics_outlined,
                        color: Color(0xFF4F46E5),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Αναφορές Εκκρεμοτήτων',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Στατιστική απεικόνιση εκκρεμοτήτων',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: asyncDates.isLoading
                          ? null
                          : () => _pickDateRange(context, ref),
                      icon: const Icon(
                        Icons.event_available_outlined,
                        size: 18,
                      ),
                      label: Text(dateRangeText),
                    ),
                    _TaskAnalyticsDatePresetButton(
                      label: 'Σήμερα',
                      selected: selectedPresetDays == 1,
                      onPressed: asyncDates.isLoading
                          ? null
                          : () => _setDatePreset(
                              ref,
                              TaskAnalyticsDatePreset.today,
                            ),
                    ),
                    _TaskAnalyticsDatePresetButton(
                      label: '7 Ημέρες',
                      selected: selectedPresetDays == 7,
                      onPressed: asyncDates.isLoading
                          ? null
                          : () => _setDatePreset(
                              ref,
                              TaskAnalyticsDatePreset.last7,
                            ),
                    ),
                    _TaskAnalyticsDatePresetButton(
                      label: '30 Ημέρες',
                      selected: selectedPresetDays == 30,
                      onPressed: asyncDates.isLoading
                          ? null
                          : () => _setDatePreset(
                              ref,
                              TaskAnalyticsDatePreset.last30,
                            ),
                    ),
                    allRangeSelected
                        ? FilledButton(
                            onPressed: asyncDates.isLoading
                                ? null
                                : () => _clearToAllTasksRange(ref),
                            child: const Text('Καθαρισμός'),
                          )
                        : TextButton(
                            onPressed: asyncDates.isLoading
                                ? null
                                : () => _clearToAllTasksRange(ref),
                            child: const Text('Καθαρισμός'),
                          ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: asyncSummary.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Center(
                      child: Text(
                        'Αποτυχία φόρτωσης αναφορών: ${humanizeUserFacingError(e)}',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                    data: (summary) => _TaskAnalyticsBody(summary: summary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickDateRange(BuildContext context, WidgetRef ref) async {
    final dates = ref.read(taskAnalyticsDateProvider).value;
    if (dates == null) return;
    final result = await showCalendarRangePickerDialog(
      context,
      initialValue: DateTimeRange(start: dates.startDate, end: dates.endDate),
    );
    if (!context.mounted || result == null) return;
    if (result.wasCleared) {
      await _clearToAllTasksRange(ref);
      return;
    }
    final range = result.range;
    if (range == null) return;
    await ref
        .read(taskAnalyticsDateProvider.notifier)
        .setCustomDateRange(range.start, range.end);
  }

  Future<void> _setDatePreset(
    WidgetRef ref,
    TaskAnalyticsDatePreset preset,
  ) async {
    await ref.read(taskAnalyticsDateProvider.notifier).setDatePreset(preset);
  }

  Future<void> _clearToAllTasksRange(WidgetRef ref) async {
    await ref.read(taskAnalyticsDateProvider.notifier).clearToAllTasksRange();
  }
}

class _TaskAnalyticsDatePresetButton extends StatelessWidget {
  const _TaskAnalyticsDatePresetButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (selected) {
      return FilledButton(onPressed: onPressed, child: Text(label));
    }
    return FilledButton.tonal(onPressed: onPressed, child: Text(label));
  }
}

class _TaskAnalyticsBody extends StatelessWidget {
  const _TaskAnalyticsBody({required this.summary});

  final TaskAnalyticsSummary summary;

  static const _palette = _TaskAnalyticsPalette();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = _TaskAnalyticsLayout.fromWidth(constraints.maxWidth);
        final dominantOrigin = summary.originDistribution.isEmpty
            ? null
            : summary.originDistribution.first;
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Όλες οι κάρτες με το ύψος της ψηλότερης, σε κάθε διάταξη.
              EqualHeightCardGrid(
                columns: layout.kpiColumns,
                children: [
                  _KpiCard(
                    title: 'Ανοιχτές Τώρα',
                    value: '${summary.activeNowCount}',
                    subtitle:
                        'Ανοιχτές στο εύρος: ${summary.activeCreatedInRangeCount}',
                    color: _palette.indigo,
                    icon: Icons.inventory_2_outlined,
                    sparkline: summary.sparklineActive,
                  ),
                  _KpiCard(
                    title: 'Ολοκληρωμένες',
                    value: '${summary.closedInRangeCount}',
                    subtitle:
                        'Ποσοστό ολοκλήρωσης: ${formatDecimalEl(summary.completionRateInRange, 1)}%',
                    color: _palette.emerald,
                    icon: Icons.task_alt_outlined,
                    sparkline: summary.sparklineClosed,
                  ),
                  _KpiCard(
                    title: 'Ακυρωμένες',
                    value: '${summary.cancelledInRangeCount}',
                    subtitle:
                        'Ποσοστό ακύρωσης: ${formatDecimalEl(summary.cancellationRateInRange, 1)}%',
                    color: _palette.criticalRed,
                    icon: Icons.cancel_outlined,
                    sparkline: summary.sparklineCancelled,
                  ),
                  _KpiCard(
                    title: 'Ποσοστό Καθυστερήσεων',
                    value: '${formatDecimalEl(summary.overdueRateActive, 1)}%',
                    subtitle:
                        'Ενεργές: ${formatDecimalEl(summary.overdueRateActive, 1)}% · Εύρος: ${formatDecimalEl(summary.overdueRateRange, 1)}%',
                    color: _palette.criticalRed,
                    icon: Icons.warning_amber_rounded,
                    sparkline: summary.sparklineOverdue,
                  ),
                  _KpiCard(
                    title: 'Δείκτης Αναβολών',
                    value: formatDecimalEl(summary.avgSnoozesPerTask, 2),
                    subtitle:
                        'Μέσος χρόνος ολοκλήρωσης: ${formatTaskAnalyticsDuration(summary.avgCompletionSeconds)}',
                    color: _palette.softAmber,
                    icon: Icons.snooze_outlined,
                    sparkline: summary.sparklineSnoozes,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (layout.isMainRowHorizontal)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: layout.backlogFlex,
                      child: _SectionCard(
                        title: 'Μεταβολή Υπολοίπου Εκκρεμοτήτων',
                        child: _BacklogAreaChart(points: summary.backlogGrowth),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: layout.originFlex,
                      child: _SectionCard(
                        title: 'Κατανομή Προέλευσης',
                        child: _OriginDonutChart(
                          data: summary.originDistribution,
                        ),
                      ),
                    ),
                  ],
                )
              else ...[
                _SectionCard(
                  title: 'Μεταβολή Υπολοίπου Εκκρεμοτήτων',
                  child: _BacklogAreaChart(points: summary.backlogGrowth),
                ),
                const SizedBox(height: 10),
                _SectionCard(
                  title: 'Κατανομή Προέλευσης',
                  child: _OriginDonutChart(data: summary.originDistribution),
                ),
              ],
              const SizedBox(height: 10),
              _SectionCard(
                title: 'Κατανομή ανά Κατηγορία',
                child: _CategoryBars(data: summary.categoryDistribution),
              ),
              const SizedBox(height: 10),
              _InsightsCard(
                text: buildTaskAnalyticsInsight(
                  backlogLastDelta: summary.backlogGrowth.isEmpty
                      ? 0
                      : summary.backlogGrowth.last.delta,
                  overdueRateActive: summary.overdueRateActive,
                  dominantOrigin: dominantOrigin,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Οι εκκρεμότητες του εύρους ανά κατηγορία — μία γραμμή η καθεμία, με το
/// πλήθος και πόσες μένουν ανοιχτές.
class _CategoryBars extends StatelessWidget {
  const _CategoryBars({required this.data});

  final List<TaskAnalyticsCategorySlice> data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (data.isEmpty) {
      return Text(
        'Δεν υπάρχει εκκρεμότητα στο εύρος',
        style: theme.textTheme.bodyMedium,
      );
    }
    final max = data.fold<int>(0, (m, s) => s.count > m ? s.count : m);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final slice in data)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 160,
                  child: Text(
                    slice.name ?? 'Χωρίς κατηγορία',
                    overflow: TextOverflow.ellipsis,
                    style: slice.name == null
                        ? theme.textTheme.bodyMedium?.copyWith(
                            fontStyle: FontStyle.italic,
                          )
                        : theme.textTheme.bodyMedium,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: max == 0 ? 0 : slice.count / max,
                      minHeight: 10,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 150,
                  child: Text(
                    slice.openCount == 0
                        ? '${slice.count}'
                        : '${slice.count} · ${slice.openCount} '
                              '${slice.openCount == 1 ? 'ανοιχτή' : 'ανοιχτές'}',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x120F172A),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.color,
    required this.icon,
    required this.sparkline,
  });

  final String title;
  final String value;
  final String subtitle;
  final Color color;
  final IconData icon;
  final List<double> sparkline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x120F172A),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: const Color(0xFF475569),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: color, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 3,
            overflow: TextOverflow.fade,
            style: theme.textTheme.bodySmall?.copyWith(
              color: const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 8),
          // Οι κάρτες έχουν όλες το ύψος της ψηλότερης· το γράφημα κάθεται
          // στο κάτω μέρος, ώστε να ευθυγραμμίζεται με των διπλανών.
          const Spacer(),
          SizedBox(
            height: 34,
            child: _SparklineMini(points: sparkline, color: color),
          ),
        ],
      ),
    );
  }
}

class _SparklineMini extends StatelessWidget {
  const _SparklineMini({required this.points, required this.color});

  final List<double> points;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final safePoints = points.isEmpty ? const [0.0] : points;
    return LineChart(
      LineChartData(
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(show: false),
        borderData: FlBorderData(show: false),
        lineBarsData: [
          LineChartBarData(
            spots: safePoints.indexed
                .map((e) => FlSpot(e.$1.toDouble(), e.$2))
                .toList(),
            isCurved: true,
            barWidth: 2.2,
            color: color,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: color.withValues(alpha: 0.14),
            ),
          ),
        ],
      ),
    );
  }
}

class _BacklogAreaChart extends StatelessWidget {
  const _BacklogAreaChart({required this.points});

  final List<TaskAnalyticsBacklogPoint> points;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return const SizedBox(
        height: 220,
        child: Center(child: Text('Δεν υπάρχουν δεδομένα στο εύρος')),
      );
    }
    final maxAbs = points
        .map((e) => e.runningDelta.abs())
        .fold<int>(1, (a, b) => math.max(a, b))
        .toDouble();
    final labelInterval = math.max(1, (points.length / 6).floor());
    final lastIndex = points.length - 1;
    return SizedBox(
      height: 240,
      child: LineChart(
        LineChartData(
          minY: -maxAbs * 1.1,
          maxY: maxAbs * 1.1,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: math.max(1, maxAbs / 4),
            getDrawingHorizontalLine: (_) =>
                const FlLine(color: Color(0xFFE2E8F0), strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: labelInterval.toDouble(),
                getTitlesWidget: (value, meta) {
                  final index = value.toInt();
                  if (index < 0 || index >= points.length) {
                    return const SizedBox.shrink();
                  }
                  // Η τελευταία ημέρα παίρνει ετικέτα πάντα· όταν πέφτει
                  // κοντά στην προηγούμενη κανονική, θα την πατούσε.
                  if (index == lastIndex &&
                      index % labelInterval != 0 &&
                      index % labelInterval < labelInterval / 2) {
                    return const SizedBox.shrink();
                  }
                  // Οι ετικέτες των άκρων μετακινούνται προς τα μέσα αντί
                  // να κόβονται στη μέση από το όριο του γραφήματος.
                  return SideTitleWidget(
                    meta: meta,
                    space: 6,
                    fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                    child: Text(
                      DateFormat('dd/MM').format(points[index].date),
                      style: const TextStyle(fontSize: 10),
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: points.indexed
                  .map(
                    (entry) => FlSpot(
                      entry.$1.toDouble(),
                      entry.$2.runningDelta.toDouble(),
                    ),
                  )
                  .toList(),
              color: const Color(0xFF4F46E5),
              barWidth: 2.8,
              isCurved: true,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  colors: [
                    const Color(0xFF4F46E5).withValues(alpha: 0.30),
                    const Color(0xFF4F46E5).withValues(alpha: 0.04),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OriginDonutChart extends StatelessWidget {
  const _OriginDonutChart({required this.data});

  static const double _centerSpaceRadius = 52;

  /// Ορθογώνιο που χωρά ολόκληρο μέσα στον κύκλο της τρύπας.
  static const double _centerLabelWidth = 84;
  static const double _centerLabelMaxHeight = 60;

  static const double _minPercentForSliceTitle = 10;

  final List<TaskAnalyticsOriginSlice> data;

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) {
      return const SizedBox(
        height: 220,
        child: Center(child: Text('Δεν υπάρχουν δεδομένα προέλευσης')),
      );
    }
    final colors = <String, Color>{
      'call_linked': const Color(0xFF4F46E5),
      'manual_fab': const Color(0xFF10B981),
      'quick_add': const Color(0xFFF59E0B),
      'legacy': const Color(0xFF94A3B8),
    };
    final dominant = data.first;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow =
            constraints.maxWidth < _TaskAnalyticsBreakpoints.tablet;
        final chart = SizedBox(
          width: 220,
          height: 220,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  centerSpaceRadius: _centerSpaceRadius,
                  sectionsSpace: 2,
                  sections: data
                      .map(
                        (slice) => PieChartSectionData(
                          color:
                              colors[slice.origin] ?? const Color(0xFF94A3B8),
                          value: slice.count.toDouble(),
                          title: '${formatDecimalEl(slice.percent, 0)}%',
                          // Σε στενή φέτα το ποσοστό δεν χωράει και πατά στις
                          // γειτονικές· διαβάζεται από το υπόμνημα.
                          showTitle: slice.percent >= _minPercentForSliceTitle,
                          radius: 54,
                          titleStyle: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              // Το κείμενο μένει μέσα στην τρύπα: αναδιπλώνεται στο πλάτος της
              // και, αν ακόμη δεν χωρά, μικραίνει.
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: _centerLabelWidth,
                  maxHeight: _centerLabelMaxHeight,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(
                    width: _centerLabelWidth,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          taskAnalyticsOriginLabel(dominant.origin),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${formatDecimalEl(dominant.percent, 1)}%',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: const Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
        final legend = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: data
              .map(
                (slice) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color:
                              colors[slice.origin] ?? const Color(0xFF94A3B8),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          taskAnalyticsOriginLabel(slice.origin),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${slice.count} · ${formatDecimalEl(slice.percent, 1)}%',
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        );
        if (isNarrow) {
          return Column(children: [chart, const SizedBox(height: 8), legend]);
        }
        return Row(
          children: [
            chart,
            const SizedBox(width: 8),
            Expanded(child: legend),
          ],
        );
      },
    );
  }
}

/// Πλήθος των καρτών δεικτών στην κορυφή των αναφορών.
const int _kKpiCardCount = 5;

class _TaskAnalyticsBreakpoints {
  const _TaskAnalyticsBreakpoints._();

  // Πλήρες desktop (desktop): όλοι οι δείκτες σε μία σειρά + οριζόντια κύρια ζώνη.
  static const double desktop = 960;

  // Tablet landscape (tablet): 3 + 2 δείκτες και οριζόντια κύρια ζώνη charts.
  static const double tablet = 760;

  // Compact tablet / μεγάλα κινητά (compact): δύο δείκτες ανά σειρά και κάθετη
  // κύρια ζώνη.
  static const double compact = 560;
}

class _TaskAnalyticsLayout {
  const _TaskAnalyticsLayout({
    required this.kpiColumns,
    required this.isMainRowHorizontal,
    required this.backlogFlex,
    required this.originFlex,
  });

  final int kpiColumns;
  final bool isMainRowHorizontal;
  final int backlogFlex;
  final int originFlex;

  static _TaskAnalyticsLayout fromWidth(double width) {
    if (width >= _TaskAnalyticsBreakpoints.desktop) {
      return const _TaskAnalyticsLayout(
        kpiColumns: _kKpiCardCount,
        isMainRowHorizontal: true,
        backlogFlex: 7,
        originFlex: 5,
      );
    }
    if (width >= _TaskAnalyticsBreakpoints.tablet) {
      return const _TaskAnalyticsLayout(
        kpiColumns: 3,
        isMainRowHorizontal: true,
        backlogFlex: 6,
        originFlex: 4,
      );
    }
    if (width >= _TaskAnalyticsBreakpoints.compact) {
      return const _TaskAnalyticsLayout(
        kpiColumns: 2,
        isMainRowHorizontal: false,
        backlogFlex: 1,
        originFlex: 1,
      );
    }
    return const _TaskAnalyticsLayout(
      kpiColumns: 1,
      isMainRowHorizontal: false,
      backlogFlex: 1,
      originFlex: 1,
    );
  }
}

class _InsightsCard extends StatelessWidget {
  const _InsightsCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x120F172A),
            blurRadius: 14,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: const Color(0xFFE0E7FF),
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(
              Icons.insights_outlined,
              color: Color(0xFF4F46E5),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: const Color(0xFF1E293B), height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskAnalyticsPalette {
  const _TaskAnalyticsPalette();

  final Color indigo = const Color(0xFF4F46E5);
  final Color softAmber = const Color(0xFFF59E0B);
  final Color criticalRed = const Color(0xFFEF4444);
  final Color emerald = const Color(0xFF10B981);
}
