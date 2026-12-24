import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/error_mapper.dart';
import '../../../../core/providers.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../routing/routes.dart';
import '../../../workout_plans/presentation/plan_display.dart';
import '../../domain/workout.dart';
import '../workout_providers.dart';
import 'workout_summary_screen.dart';

/// A finished workout from history: when, stats, what was done, notes.
/// Completed workouts can be edited; any finished workout can be deleted.
class HistoryWorkoutScreen extends ConsumerStatefulWidget {
  const HistoryWorkoutScreen({super.key, required this.workoutId});

  final String workoutId;

  @override
  ConsumerState<HistoryWorkoutScreen> createState() => _HistoryWorkoutScreenState();
}

class _HistoryWorkoutScreenState extends ConsumerState<HistoryWorkoutScreen> {
  bool _deleted = false;

  Future<void> _delete(Workout w) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this workout?',
      message:
          '"${w.name}" on ${AppDates.day(w.endedAt ?? w.startedAt)} will be removed from your '
          'history, records and charts.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final result = await ref.read(workoutActionsProvider).delete(w.id);
    if (!mounted) return;
    if (result.error != null) {
      showAppSnackBar(context, result.error!, isError: true);
      return;
    }
    setState(() => _deleted = true);
    showAppSnackBar(context, 'Workout deleted');
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(workoutDetailProvider(widget.workoutId));
    final unit = ref.watch(displayWeightUnitProvider);
    final now = ref.watch(clockProvider).nowUtc();
    final w = detail.value?.workout;
    final editable = w != null && w.status == WorkoutStatus.completed;

    return Scaffold(
      appBar: AppBar(
        title: Text(w?.name ?? 'Workout'),
        actions: [
          if (editable)
            IconButton(
              tooltip: 'Edit workout',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.push(Routes.editWorkout(w.id)),
            ),
          if (w != null && !w.isInProgress)
            IconButton(
              tooltip: 'Delete workout',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => _delete(w),
            ),
        ],
      ),
      body: SafeArea(
        child: detail.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(message: mapError(e).userMessage),
          data: (d) {
            if (d == null) {
              return _deleted
                  ? const SizedBox.shrink()
                  : const Center(
                      child: EmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'Workout not found',
                        message: 'It may have been deleted.',
                      ),
                    );
            }
            final w = d.workout;
            final ended = w.endedAt ?? now;
            return ListView(
              padding: AppSpacing.screenPadding.copyWith(bottom: AppSpacing.xxl),
              children: [
                Text(
                  '${AppDates.smartDay(w.startedAt, now)} · '
                  '${AppDates.time(w.startedAt)}–${AppDates.time(ended)}',
                  style: context.text.bodyMedium?.copyWith(color: context.tokens.mutedText),
                ),
                if (w.status == WorkoutStatus.abandoned) ...[
                  AppSpacing.gapSm,
                  const FormMessageBanner(
                    message:
                        "This workout was discarded. It doesn't count towards your records "
                        'or charts.',
                    isError: false,
                  ),
                ],
                if (w.notes != null) ...[
                  AppSpacing.gapSm,
                  Text(w.notes!, style: context.text.bodyLarge),
                ],
                AppSpacing.gapMd,
                WorkoutSummaryView(detail: d, now: now, unit: unit),
              ],
            );
          },
        ),
      ),
    );
  }
}
