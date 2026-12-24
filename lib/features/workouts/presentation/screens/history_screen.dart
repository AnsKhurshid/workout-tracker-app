import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/error_mapper.dart';
import '../../../../core/providers.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/duration_format.dart';
import '../../../../core/utils/weight_converter.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../models/weight_unit.dart';
import '../../../../routing/routes.dart';
import '../../../exercises/presentation/widgets/exercise_tile.dart' show TagChip;
import '../../../workout_plans/presentation/plan_display.dart';
import '../../../workout_plans/presentation/plan_providers.dart';
import '../../domain/workout.dart';
import '../workout_providers.dart';

/// Which workouts the history shows.
sealed class HistoryFilter {
  const HistoryFilter();
  bool matches(Workout w);
}

class AllWorkouts extends HistoryFilter {
  const AllWorkouts();
  @override
  bool matches(Workout w) => true;
}

class QuickWorkouts extends HistoryFilter {
  const QuickWorkouts();
  @override
  bool matches(Workout w) => w.planId == null;
}

class PlanWorkouts extends HistoryFilter {
  const PlanWorkouts(this.planId);
  final String planId;
  @override
  bool matches(Workout w) => w.planId == planId;
  @override
  bool operator ==(Object other) => other is PlanWorkouts && other.planId == planId;
  @override
  int get hashCode => planId.hashCode;
}

/// Finished workouts, newest first, grouped by month. Filter by plan or quick
/// workouts; discarded workouts are hidden unless asked for.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  HistoryFilter _filter = const AllWorkouts();
  bool _showDiscarded = false;

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(historyProvider);
    final plans = ref.watch(plansProvider).value ?? const [];
    final unit = ref.watch(displayWeightUnitProvider);
    final now = ref.watch(clockProvider).nowUtc();

    final filterLabel = switch (_filter) {
      AllWorkouts() => 'All workouts',
      QuickWorkouts() => 'Quick workouts',
      PlanWorkouts(:final planId) =>
        plans.where((p) => p.id == planId).firstOrNull?.name ?? 'Deleted plan',
    };

    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: SafeArea(
        child: history.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(
            title: "Couldn't load your history",
            message: mapError(e).userMessage,
            onRetry: () => ref.invalidate(historyProvider),
          ),
          data: (all) {
            final shown = [
              for (final h in all)
                if ((_showDiscarded || h.workout.status == WorkoutStatus.completed) &&
                    _filter.matches(h.workout))
                  h,
            ];
            final discarded = all.where((h) => h.workout.status == WorkoutStatus.abandoned).length;
            final children = <Widget>[
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  PopupMenuButton<HistoryFilter>(
                    tooltip: 'Filter workouts',
                    onSelected: (f) => setState(() => _filter = f),
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: AllWorkouts(), child: Text('All workouts')),
                      const PopupMenuItem(value: QuickWorkouts(), child: Text('Quick workouts')),
                      for (final p in plans)
                        PopupMenuItem(value: PlanWorkouts(p.id), child: Text(p.name)),
                    ],
                    child: Chip(
                      avatar: const Icon(Icons.filter_list_rounded, size: 18),
                      label: Text(filterLabel),
                    ),
                  ),
                  if (discarded > 0)
                    FilterChip(
                      label: Text('Show discarded ($discarded)'),
                      selected: _showDiscarded,
                      onSelected: (v) => setState(() => _showDiscarded = v),
                    ),
                ],
              ),
              AppSpacing.gapSm,
            ];
            if (all.isEmpty) {
              children.add(
                const EmptyState(
                  icon: Icons.history_rounded,
                  title: 'No workouts yet',
                  message: 'Finished workouts appear here, from plans and quick starts.',
                ),
              );
            } else if (shown.isEmpty) {
              children.add(
                const EmptyState(
                  compact: true,
                  icon: Icons.filter_alt_off_outlined,
                  title: 'Nothing matches this filter',
                  message: 'Choose "All workouts" to see everything.',
                ),
              );
            } else {
              String? month;
              for (final h in shown) {
                final m = AppDates.month(h.workout.endedAt ?? h.workout.startedAt);
                if (m != month) {
                  month = m;
                  children.add(
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
                      child: Text(m, style: context.text.titleSmall),
                    ),
                  );
                }
                children.add(HistoryWorkoutCard(entry: h, unit: unit, now: now));
              }
            }
            return ListView(
              padding: AppSpacing.screenPadding.copyWith(bottom: AppSpacing.xxl),
              children: children,
            );
          },
        ),
      ),
    );
  }
}

/// One finished workout: name, date, duration, sets and volume.
class HistoryWorkoutCard extends StatelessWidget {
  const HistoryWorkoutCard({super.key, required this.entry, required this.unit, required this.now});

  final HistoryWorkout entry;
  final WeightUnit unit;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final w = entry.workout;
    final ended = w.endedAt ?? w.startedAt;
    final abandoned = w.status == WorkoutStatus.abandoned;
    final details = [
      '${AppDates.smartDay(ended, now)} · ${formatDurationShort(w.elapsed(now))}',
      [
        '${entry.exerciseCount} exercise${entry.exerciseCount == 1 ? '' : 's'}',
        '${entry.completedSets} set${entry.completedSets == 1 ? '' : 's'}',
        if (entry.volumeKg > 0)
          '${WeightConverter.format(entry.volumeKg, unit, maxDecimals: 0)} ${unit.dbValue}',
      ].join(' · '),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: ListTile(
        onTap: () => context.push(Routes.historyWorkout(w.id)),
        title: Row(
          children: [
            Flexible(child: Text(w.name, overflow: TextOverflow.ellipsis)),
            if (w.planId == null) ...[AppSpacing.gapXs, const TagChip(label: 'Quick')],
            if (abandoned) ...[AppSpacing.gapXs, const TagChip(label: 'Discarded')],
          ],
        ),
        subtitle: Text(details.join('\n')),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}
