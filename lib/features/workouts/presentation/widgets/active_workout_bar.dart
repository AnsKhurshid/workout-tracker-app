import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/widgets/tick_builder.dart';
import '../../../../routing/routes.dart';
import '../../domain/workout_summary.dart';
import '../workout_providers.dart';

/// "Resume workout" bar shown above the tabs while a workout is in progress
/// (also after the app was closed and opened again).
class ActiveWorkoutBar extends ConsumerWidget {
  const ActiveWorkoutBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workout = ref.watch(activeWorkoutProvider).value;
    if (workout == null) return const SizedBox.shrink();
    final timer = ref.watch(restTimerProvider);
    final colors = context.colors;

    return Material(
      color: colors.primaryContainer,
      child: InkWell(
        onTap: () => context.push(Routes.activeWorkout),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
          child: Row(
            children: [
              Icon(Icons.fitness_center_rounded, color: colors.onPrimaryContainer),
              AppSpacing.gapSm,
              Expanded(
                child: TickBuilder<String>(
                  compute: (now) {
                    final elapsed = formatElapsed(workout.elapsed(now));
                    final rest = timer == null || timer.isFinished(now)
                        ? ''
                        : ' · Rest ${formatElapsed(timer.remaining(now) + const Duration(milliseconds: 999))}';
                    return '$elapsed$rest';
                  },
                  builder: (context, text) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        workout.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleSmall?.copyWith(color: colors.onPrimaryContainer),
                      ),
                      Text(
                        text,
                        style: context.text.bodySmall?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                'Resume',
                style: context.text.labelLarge?.copyWith(color: colors.onPrimaryContainer),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.onPrimaryContainer),
            ],
          ),
        ),
      ),
    );
  }
}
