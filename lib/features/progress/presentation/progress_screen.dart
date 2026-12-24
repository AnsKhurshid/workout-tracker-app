import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/error_mapper.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/theme_extensions.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../core/widgets/state_views.dart';
import '../../../models/weight_unit.dart';
import '../../../routing/routes.dart';
import '../../workout_plans/presentation/plan_display.dart';
import '../../workouts/presentation/workout_providers.dart';
import '../domain/training_stats.dart';
import 'progress_providers.dart';

/// Every exercise the user has performed with its personal bests. Tapping one
/// opens its charts. Only completed workouts and ticked working sets count.
class ProgressScreen extends ConsumerStatefulWidget {
  const ProgressScreen({super.key});

  @override
  ConsumerState<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends ConsumerState<ProgressScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final performed = ref.watch(performedExercisesProvider);
    final unit = ref.watch(displayWeightUnitProvider);
    final now = ref.watch(clockProvider).nowUtc();

    return Scaffold(
      appBar: AppBar(title: const Text('Progress')),
      body: SafeArea(
        child: performed.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(
            title: "Couldn't load your progress",
            message: mapError(e).userMessage,
            onRetry: () => ref.invalidate(setRecordsProvider),
          ),
          data: (all) {
            if (all.isEmpty) {
              return const SingleChildScrollView(
                padding: AppSpacing.screenPadding,
                child: EmptyState(
                  icon: Icons.insights_rounded,
                  title: 'No progress to show yet',
                  message:
                      'Finish a workout with at least one ticked set. Each exercise you do '
                      'then gets charts and personal records here.',
                ),
              );
            }
            final q = _query.trim().toLowerCase();
            final shown = q.isEmpty
                ? all
                : all.where((e) => e.name.toLowerCase().contains(q)).toList();
            return ListView(
              padding: AppSpacing.screenPadding.copyWith(bottom: AppSpacing.xxl),
              children: [
                if (all.length > 5) ...[
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'Search your exercises',
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  AppSpacing.gapSm,
                ],
                Text('Personal records', style: context.text.titleSmall),
                Text(
                  'Estimated 1RM uses the Epley formula. Warm-ups and discarded workouts '
                  "don't count.",
                  style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
                ),
                AppSpacing.gapSm,
                for (final e in shown) _ExerciseRecordCard(exercise: e, unit: unit, now: now),
                if (shown.isEmpty)
                  const EmptyState(
                    compact: true,
                    icon: Icons.search_off_rounded,
                    title: 'No matching exercise',
                    message: 'Try another name.',
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ExerciseRecordCard extends StatelessWidget {
  const _ExerciseRecordCard({required this.exercise, required this.unit, required this.now});

  final PerformedExercise exercise;
  final WeightUnit unit;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final r = exercise.records;
    String kg(double v) => '${WeightConverter.format(v, unit, maxDecimals: 1)} ${unit.dbValue}';
    final lines = <String>[
      if (exercise.weighted && r.bestOneRepMax?.bestOneRepMaxKg != null)
        'Est. 1RM ${kg(r.bestOneRepMax!.bestOneRepMaxKg!)}',
      if (exercise.weighted && r.heaviest?.topWeightKg != null)
        'Heaviest ${kg(r.heaviest!.topWeightKg!)} × ${r.heaviest!.topSetReps}',
      if (!exercise.weighted && r.mostReps != null) 'Most reps ${r.mostReps!.bestReps}',
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: ListTile(
        onTap: () => context.push(Routes.exerciseProgress(exercise.exerciseId)),
        title: Text(exercise.name),
        subtitle: Text(
          [
            lines.join(' · '),
            '${exercise.sessionCount} session${exercise.sessionCount == 1 ? '' : 's'} · '
                'last ${AppDates.smartDay(exercise.lastDate, now)}',
          ].where((l) => l.isNotEmpty).join('\n'),
        ),
        isThreeLine: lines.isNotEmpty,
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}
