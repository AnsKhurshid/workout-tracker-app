import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/error_mapper.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/theme_extensions.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../core/widgets/section_card.dart';
import '../../../core/widgets/stat_tile.dart';
import '../../../core/widgets/state_views.dart';
import '../../../models/weight_unit.dart';
import '../../../routing/routes.dart';
import '../../workout_plans/presentation/plan_display.dart';
import '../domain/training_stats.dart';
import 'progress_providers.dart';

/// What the chart plots.
enum ProgressMetric {
  oneRepMax('Est. 1RM', weighted: true),
  topWeight('Top weight', weighted: true),
  volume('Volume', weighted: true),
  bestReps('Best reps', weighted: null),
  totalReps('Total reps', weighted: false);

  const ProgressMetric(this.label, {required this.weighted});

  final String label;

  /// true: weighted exercises only; false: bodyweight only; null: both.
  final bool? weighted;

  static List<ProgressMetric> forExercise({required bool weighted}) => [
    for (final m in values)
      if (m.weighted == null || m.weighted == weighted) m,
  ];

  /// The value in kilograms (weights) or a count.
  double? of(ExerciseSession s) => switch (this) {
    oneRepMax => s.bestOneRepMaxKg,
    topWeight => s.topWeightKg,
    volume => s.volumeKg,
    bestReps => s.bestReps.toDouble(),
    totalReps => s.totalReps.toDouble(),
  };

  bool get isWeight => this == oneRepMax || this == topWeight || this == volume;
}

/// One exercise over time: a chart of the chosen metric, personal records,
/// and every session (newest first), which doubles as the chart's table.
class ExerciseProgressScreen extends ConsumerStatefulWidget {
  const ExerciseProgressScreen({super.key, required this.exerciseId});

  final String exerciseId;

  @override
  ConsumerState<ExerciseProgressScreen> createState() => _ExerciseProgressScreenState();
}

class _ExerciseProgressScreenState extends ConsumerState<ExerciseProgressScreen> {
  ProgressMetric? _metric;

  @override
  Widget build(BuildContext context) {
    final performed = ref.watch(performedExercisesProvider).value;
    final exercise = performed?.where((e) => e.exerciseId == widget.exerciseId).firstOrNull;
    final sessions = ref.watch(exerciseSessionsProvider(widget.exerciseId));
    final unit = ref.watch(displayWeightUnitProvider);
    final now = ref.watch(clockProvider).nowUtc();

    return Scaffold(
      appBar: AppBar(title: Text(exercise?.name ?? 'Progress')),
      body: SafeArea(
        child: sessions.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(message: mapError(e).userMessage),
          data: (list) {
            if (list.isEmpty || exercise == null) {
              return const Center(
                child: EmptyState(
                  icon: Icons.insights_rounded,
                  title: 'No sessions yet',
                  message: 'Tick at least one working set of this exercise in a workout.',
                ),
              );
            }
            final metrics = ProgressMetric.forExercise(weighted: exercise.weighted);
            final metric = metrics.contains(_metric) ? _metric! : metrics.first;
            String format(double v, {int decimals = 1}) => metric.isWeight
                ? '${WeightConverter.format(v, unit, maxDecimals: decimals)} ${unit.dbValue}'
                : v.round().toString();

            return ListView(
              padding: AppSpacing.screenPadding.copyWith(bottom: AppSpacing.xxl),
              children: [
                _Records(exercise: exercise, unit: unit, now: now),
                AppSpacing.gapMd,
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final m in metrics)
                      ChoiceChip(
                        label: Text(m.label),
                        selected: m == metric,
                        onSelected: (_) => setState(() => _metric = m),
                      ),
                  ],
                ),
                AppSpacing.gapSm,
                _ProgressChart(sessions: list, metric: metric, unit: unit, format: format),
                if (metric == ProgressMetric.oneRepMax)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      'Estimated with the Epley formula: weight × (1 + reps ÷ 30), best set '
                      'of each session.',
                      style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
                    ),
                  ),
                AppSpacing.gapMd,
                SectionCard(
                  title: 'Sessions',
                  icon: Icons.history_rounded,
                  child: Column(
                    children: [
                      for (final s in list.reversed)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          onTap: () => context.push(Routes.historyWorkout(s.workoutId)),
                          title: Text(AppDates.smartDay(s.date, now)),
                          subtitle: Text(_sessionLine(s, exercise.weighted, unit)),
                          trailing: Text(
                            metric.of(s) == null ? '–' : format(metric.of(s)!),
                            style: context.text.titleSmall,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static String _sessionLine(ExerciseSession s, bool weighted, WeightUnit unit) {
    final sets = '${s.setCount} set${s.setCount == 1 ? '' : 's'}';
    if (!weighted || s.topWeightKg == null) return '$sets · ${s.totalReps} reps';
    return '$sets · top ${WeightConverter.format(s.topWeightKg!, unit)}×${s.topSetReps}';
  }
}

class _Records extends StatelessWidget {
  const _Records({required this.exercise, required this.unit, required this.now});

  final PerformedExercise exercise;
  final WeightUnit unit;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final r = exercise.records;
    String kg(double v) => '${WeightConverter.format(v, unit, maxDecimals: 1)} ${unit.dbValue}';
    final tiles = <Widget>[
      if (exercise.weighted && r.bestOneRepMax?.bestOneRepMaxKg != null)
        StatTile(label: 'Est. 1RM', value: kg(r.bestOneRepMax!.bestOneRepMaxKg!)),
      if (exercise.weighted && r.heaviest?.topWeightKg != null)
        StatTile(
          label: 'Heaviest (×${r.heaviest!.topSetReps})',
          value: kg(r.heaviest!.topWeightKg!),
        ),
      if (r.mostReps != null) StatTile(label: 'Most reps', value: '${r.mostReps!.bestReps}'),
      if (exercise.weighted && r.bestVolume?.volumeKg != null)
        StatTile(
          label: 'Best volume',
          value:
              '${WeightConverter.format(r.bestVolume!.volumeKg!, unit, maxDecimals: 0)} '
              '${unit.dbValue}',
        ),
    ];
    return Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: tiles);
  }
}

/// A single-series line chart: one point per session, evenly spaced, dated
/// on the bottom axis. Touch a point for its value.
class _ProgressChart extends StatelessWidget {
  const _ProgressChart({
    required this.sessions,
    required this.metric,
    required this.unit,
    required this.format,
  });

  final List<ExerciseSession> sessions;
  final ProgressMetric metric;
  final WeightUnit unit;
  final String Function(double v, {int decimals}) format;

  @override
  Widget build(BuildContext context) {
    final points = <FlSpot>[];
    final dates = <DateTime>[];
    for (final s in sessions) {
      final v = metric.of(s);
      if (v == null) continue;
      final shown = metric.isWeight ? WeightConverter.fromKg(v, unit) : v;
      points.add(FlSpot(points.length.toDouble(), shown));
      dates.add(s.date);
    }
    if (points.isEmpty) {
      return const SizedBox(
        height: 120,
        child: Center(child: Text('No values for this measure yet.')),
      );
    }
    final ys = points.map((p) => p.y);
    final minY = ys.reduce(math.min);
    final maxY = ys.reduce(math.max);
    final pad = maxY == minY ? math.max(1.0, maxY * 0.1) : (maxY - minY) * 0.15;
    final line = context.colors.primary;
    final grid = context.colors.outlineVariant.withValues(alpha: 0.4);
    final label = context.text.labelSmall?.copyWith(color: context.tokens.mutedText);
    final last = points.length - 1;
    // At most ~4 date labels so they never collide.
    final step = math.max(1, (points.length / 4).ceil());

    return Semantics(
      label:
          '${metric.label} chart, ${points.length} sessions, '
          'from ${format(metric.isWeight ? WeightConverter.toKg(points.first.y, unit) : points.first.y)} '
          'to ${format(metric.isWeight ? WeightConverter.toKg(points.last.y, unit) : points.last.y)}',
      child: SizedBox(
        height: 220,
        child: Padding(
          padding: const EdgeInsets.only(right: AppSpacing.sm, top: AppSpacing.xs),
          child: LineChart(
            LineChartData(
              minX: points.length == 1 ? -1 : 0,
              maxX: points.length == 1 ? 1 : last.toDouble(),
              minY: math.max(0, minY - pad),
              maxY: maxY + pad,
              gridData: FlGridData(
                drawVerticalLine: false,
                getDrawingHorizontalLine: (_) => FlLine(color: grid, strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 44,
                    getTitlesWidget: (value, meta) => SideTitleWidget(
                      meta: meta,
                      child: Text(meta.formattedValue, style: label),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: 1,
                    reservedSize: 28,
                    getTitlesWidget: (value, meta) {
                      final i = value.round();
                      if (value != i || i < 0 || i > last) return const SizedBox.shrink();
                      final show = i == last || (i % step == 0 && last - i >= step / 2);
                      if (!show) return const SizedBox.shrink();
                      return SideTitleWidget(
                        meta: meta,
                        child: Text(AppDates.short(dates[i]), style: label),
                      );
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => context.colors.inverseSurface,
                  getTooltipItems: (spots) => [
                    for (final s in spots)
                      LineTooltipItem(
                        '${AppDates.short(dates[s.x.round()])}\n'
                        '${format(metric.isWeight ? WeightConverter.toKg(s.y, unit) : s.y)}',
                        TextStyle(color: context.colors.onInverseSurface, fontSize: 12),
                      ),
                  ],
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: points,
                  color: line,
                  barWidth: 2,
                  isCurved: false,
                  dotData: FlDotData(
                    getDotPainter: (spot, _, _, _) => FlDotCirclePainter(
                      radius: 4,
                      color: line,
                      strokeWidth: 2,
                      strokeColor: context.colors.surface,
                    ),
                  ),
                  belowBarData: BarAreaData(show: true, color: line.withValues(alpha: 0.08)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
