import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/error_mapper.dart';
import '../../../../core/providers.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/weight_converter.dart';
import '../../../../core/widgets/section_card.dart';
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
          final s = WorkoutSummary.of(d, now);
          final logged = d.exercises.where((e) => e.completedCount > 0).toList();
          return ListView(
            padding: AppSpacing.screenPadding,
            children: [
              Text(d.workout.name, style: context.text.headlineSmall),
              AppSpacing.gapMd,
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  _Stat(label: 'Duration', value: formatElapsed(s.duration)),
                  _Stat(label: 'Exercises', value: '${s.exercisesDone}'),
                  _Stat(label: 'Sets done', value: '${s.completedSets}'),
                  if (s.volumeKg > 0)
                    _Stat(
                      label: 'Volume',
                      value:
                          '${WeightConverter.format(s.volumeKg, unit, maxDecimals: 0)} '
                          '${unit.dbValue}',
                    )
                  else
                    _Stat(label: 'Reps', value: '${s.totalReps}'),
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
                                _describe(e, unit),
                                style: context.text.bodySmall?.copyWith(
                                  color: context.tokens.mutedText,
                                ),
                              ),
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
              AppSpacing.gapXl,
            ],
          );
        },
      ),
    );
  }

  static String _describe(WorkoutExerciseItem e, WeightUnit unit) {
    final done = e.sets.where((s) => s.isCompleted);
    return done
        .map((s) {
          final reps = s.reps?.toString() ?? '–';
          final w = e.usesExternalWeight && s.weightKg != null
              ? '${WeightConverter.format(s.weightKg!, unit)}×'
              : '';
          return '${s.isWarmup ? 'W ' : ''}$w$reps';
        })
        .join(' · ');
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    width: 150,
    padding: const EdgeInsets.all(AppSpacing.sm),
    decoration: BoxDecoration(
      color: context.colors.surfaceContainerHigh,
      borderRadius: AppRadii.mdAll,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.text.labelMedium?.copyWith(color: context.tokens.mutedText)),
        AppSpacing.gapXxs,
        Text(value, style: context.text.headlineSmall),
      ],
    ),
  );
}
