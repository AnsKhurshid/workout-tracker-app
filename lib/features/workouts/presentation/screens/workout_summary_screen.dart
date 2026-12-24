import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/error_mapper.dart';
import '../../../../core/providers.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/weight_converter.dart';
import '../../../../core/widgets/section_card.dart';
import '../../../../core/widgets/stat_tile.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../models/weight_unit.dart';
import '../../../../routing/routes.dart';
import '../../../workout_plans/presentation/plan_display.dart';
import '../../domain/workout.dart';
import '../../domain/workout_summary.dart';
import '../workout_providers.dart';

/// Shown after finishing a workout: duration, sets, volume, and per exercise
/// what was completed.
class WorkoutSummaryScreen extends ConsumerWidget {
  const WorkoutSummaryScreen({super.key, required this.workoutId});

  final String workoutId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(workoutDetailProvider(workoutId));
    final unit = ref.watch(displayWeightUnitProvider);
    final now = ref.watch(clockProvider).nowUtc();

    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false, title: const Text('Workout complete')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: AppSpacing.screenPadding,
          child: FilledButton(onPressed: () => context.go(Routes.home), child: const Text('Done')),
        ),
      ),
      body: detail.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(message: mapError(e).userMessage),
        data: (d) {
          if (d == null) {
            return const Center(
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Workout not found',
                message: 'It may have been deleted.',
              ),
            );
          }
          return ListView(
            padding: AppSpacing.screenPadding,
            children: [
              Text(d.workout.name, style: context.text.headlineSmall),
              AppSpacing.gapMd,
              WorkoutSummaryView(detail: d, now: now, unit: unit),
              AppSpacing.gapXl,
            ],
          );
        },
      ),
    );
  }
}

/// Stat tiles and per-exercise sets of a finished workout. Shared by the
/// summary after finishing and the history detail screen.
class WorkoutSummaryView extends StatelessWidget {
  const WorkoutSummaryView({
    super.key,
    required this.detail,
    required this.now,
    required this.unit,
  });

  final WorkoutDetail detail;
  final DateTime now;
  final WeightUnit unit;

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final s = WorkoutSummary.of(d, now);
    final logged = d.exercises.where((e) => e.completedCount > 0).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            StatTile(label: 'Duration', value: formatElapsed(s.duration)),
            StatTile(label: 'Exercises', value: '${s.exercisesDone}'),
            StatTile(label: 'Sets done', value: '${s.completedSets}'),
            if (s.volumeKg > 0)
              StatTile(
                label: 'Volume',
                value:
                    '${WeightConverter.format(s.volumeKg, unit, maxDecimals: 0)} ${unit.dbValue}',
              )
            else
              StatTile(label: 'Reps', value: '${s.totalReps}'),
          ],
        ),
        AppSpacing.gapLg,
        if (logged.isEmpty)
          const EmptyState(
            compact: true,
            icon: Icons.info_outline_rounded,
            title: 'No sets were ticked',
            message: 'The workout is saved, but nothing counts towards your stats.',
          )
        else
          SectionCard(
            title: 'What you did',
            icon: Icons.fitness_center_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final e in logged)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.name, style: context.text.titleSmall),
                        Text(
                          describeLoggedSets(e, unit),
                          style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
                        ),
                        if (e.notes != null) Text(e.notes!, style: context.text.bodySmall),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (d.incompleteSetCount > 0) ...[
          AppSpacing.gapSm,
          Text(
            '${d.incompleteSetCount} unticked '
            'set${d.incompleteSetCount == 1 ? ' was' : 's were'} kept but not counted.',
            style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
          ),
        ],
      ],
    );
  }
}

/// "W 20×10 · 60×8 · 60×8": the ticked sets of one exercise.
String describeLoggedSets(WorkoutExerciseItem e, WeightUnit unit) => e.sets
    .where((s) => s.isCompleted)
    .map((s) {
      final reps = s.reps?.toString() ?? '–';
      final w = e.usesExternalWeight && s.weightKg != null
          ? '${WeightConverter.format(s.weightKg!, unit)}×'
          : '';
      return '${s.isWarmup ? 'W ' : ''}$w$reps';
    })
    .join(' · ');
