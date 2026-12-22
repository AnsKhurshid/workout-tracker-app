import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/confirm_dialog.dart';
import '../../../routing/routes.dart';
import '../domain/workout.dart';
import 'workout_providers.dart';

/// Starts a workout from the plan day [dayId] (or an empty one) and opens it. If another
/// workout is in progress, offers to resume it or discard it first.
Future<void> startWorkoutFlow(BuildContext context, WidgetRef ref, {String? dayId}) async {
  final actions = ref.read(workoutActionsProvider);
  Future<({String? startedId, Workout? alreadyActive, String? error})> start() =>
      dayId == null ? actions.startEmpty() : actions.startFromDay(dayId);

  var result = await start();
  if (!context.mounted) return;

  if (result.alreadyActive case final active?) {
    final choice = await showDialog<_Choice>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Workout in progress'),
        content: Text(
          '"${active.name}" is still in progress. Resume it, or discard it and start a new one?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, _Choice.discard),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Discard and start'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _Choice.resume),
            child: const Text('Resume'),
          ),
        ],
      ),
    );
    if (!context.mounted || choice == null) return;
    if (choice == _Choice.resume) {
      await context.push(Routes.activeWorkout);
      return;
    }
    final abandoned = await actions.abandon(active.id);
    if (!context.mounted) return;
    if (abandoned.error != null) {
      showAppSnackBar(context, abandoned.error!, isError: true);
      return;
    }
    result = await start();
    if (!context.mounted) return;
  }

  if (result.error != null) {
    showAppSnackBar(context, result.error!, isError: true);
    return;
  }
  await context.push(Routes.activeWorkout);
}

enum _Choice { resume, discard }
