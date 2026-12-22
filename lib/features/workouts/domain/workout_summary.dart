import 'package:flutter/foundation.dart';

import 'workout.dart';

/// Totals shown when a workout is finished. Pure, so it is easy to test.
///
/// Volume follows ARCHITECTURE.md §5: weight × reps over completed working
/// sets (warm-ups excluded) of exercises that use added weight.
@immutable
class WorkoutSummary {
  const WorkoutSummary({
    required this.duration,
    required this.exercisesDone,
    required this.completedSets,
    required this.completedWorkingSets,
    required this.totalReps,
    required this.volumeKg,
  });

  factory WorkoutSummary.of(WorkoutDetail detail, DateTime now) {
    var exercisesDone = 0;
    var completed = 0;
    var working = 0;
    var reps = 0;
    var volume = 0.0;
    for (final e in detail.exercises) {
      final done = e.sets.where((s) => s.isCompleted).toList();
      if (done.isNotEmpty) exercisesDone++;
      completed += done.length;
      for (final s in done) {
        if (s.isWarmup) continue;
        working++;
        reps += s.reps ?? 0;
        if (e.usesExternalWeight && s.weightKg != null && s.reps != null) {
          volume += s.weightKg! * s.reps!;
        }
      }
    }
    return WorkoutSummary(
      duration: detail.workout.elapsed(now),
      exercisesDone: exercisesDone,
      completedSets: completed,
      completedWorkingSets: working,
      totalReps: reps,
      volumeKg: volume,
    );
  }

  final Duration duration;
  final int exercisesDone;
  final int completedSets;
  final int completedWorkingSets;

  /// Reps of completed working sets.
  final int totalReps;
  final double volumeKg;
}

/// "1:05:09" or "42:15".
String formatElapsed(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}
