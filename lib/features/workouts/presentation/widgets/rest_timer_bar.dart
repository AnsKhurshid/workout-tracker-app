import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/widgets/tick_builder.dart';
import '../../domain/rest_timer.dart';
import '../../domain/workout_summary.dart';
import '../workout_providers.dart';

/// Sticky rest timer: time left, progress, pause/resume, ±15 s, skip.
class RestTimerBar extends ConsumerWidget {
  const RestTimerBar({super.key, required this.timer});

  final RestTimer timer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(restTimerProvider.notifier);
    final colors = context.colors;

    return Material(
      color: colors.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: TickBuilder<int>(
          // Whole seconds left (rounded up) is all the bar needs.
          compute: (now) => (timer.remaining(now).inMilliseconds / 1000).ceil(),
          builder: (context, secondsLeft) {
            final done = secondsLeft == 0 && !timer.isPaused;
            if (done) HapticFeedback.mediumImpact();
            final progress = timer.totalSeconds <= 0
                ? 1.0
                : (1 - secondsLeft / timer.totalSeconds).clamp(0.0, 1.0);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: progress, minHeight: 3),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.xs,
                    AppSpacing.xs,
                    AppSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          liveRegion: done,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                done
                                    ? 'Rest over'
                                    : 'Rest ${formatElapsed(Duration(seconds: secondsLeft))}'
                                          '${timer.isPaused ? ' (paused)' : ''}',
                                style: context.text.titleLarge?.copyWith(
                                  color: done ? colors.primary : null,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                              if (timer.label != null)
                                Text(
                                  'Next: ${timer.label}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.bodySmall?.copyWith(
                                    color: context.tokens.mutedText,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (!done) ...[
                        TextButton(
                          onPressed: () => controller.adjust(-15),
                          child: const Text('−15s'),
                        ),
                        TextButton(
                          onPressed: () => controller.adjust(15),
                          child: const Text('+15s'),
                        ),
                        IconButton(
                          tooltip: timer.isPaused ? 'Resume rest' : 'Pause rest',
                          onPressed: timer.isPaused ? controller.resume : controller.pause,
                          icon: Icon(
                            timer.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                          ),
                        ),
                      ],
                      TextButton(
                        onPressed: controller.skip,
                        child: Text(done ? 'Dismiss' : 'Skip'),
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
}
