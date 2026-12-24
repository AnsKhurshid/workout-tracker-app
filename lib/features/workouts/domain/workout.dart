import 'package:flutter/foundation.dart';

import '../../../models/exercise_enums.dart';
import '../../progress/domain/training_stats.dart';

/// Postgres `workout_status`.
enum WorkoutStatus {
  inProgress('in_progress'),
  completed('completed'),
  abandoned('abandoned');

  const WorkoutStatus(this.dbValue);

  final String dbValue;

  static WorkoutStatus fromDb(String value) =>
      values.firstWhere((s) => s.dbValue == value, orElse: () => inProgress);
}

/// A workout session.
@immutable
class Workout {
  const Workout({
    required this.id,
    required this.name,
    this.planId,
    this.planDayId,
    required this.status,
    required this.startedAt,
    this.endedAt,
    this.notes,
  });

  final String id;
  final String name;

  /// The plan it was started from (null for Quick Start).
  final String? planId;

  /// The plan day it was started from (null for Quick Start).
  final String? planDayId;
  final WorkoutStatus status;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String? notes;

  bool get isInProgress => status == WorkoutStatus.inProgress;

  /// Time from start to end, or to [now] while in progress.
  Duration elapsed(DateTime now) {
    final end = endedAt ?? now;
    final d = end.difference(startedAt);
    return d.isNegative ? Duration.zero : d;
  }
}

/// One set in a workout. [weightKg] and [reps] are what the user entered;
/// the set counts only once [isCompleted].
@immutable
class LoggedSet {
  const LoggedSet({
    required this.id,
    required this.position,
    this.setType = SetType.working,
    this.targetReps,
    this.targetWeightKg,
    this.weightKg,
    this.reps,
    this.isCompleted = false,
    this.completedAt,
  });

  final String id;
  final int position;
  final SetType setType;
  final int? targetReps;
  final double? targetWeightKg;
  final double? weightKg;
  final int? reps;
  final bool isCompleted;
  final DateTime? completedAt;

  bool get isWarmup => setType == SetType.warmup;
}

/// An exercise inside a workout (a snapshot taken at start).
@immutable
class WorkoutExerciseItem {
  const WorkoutExerciseItem({
    required this.id,
    required this.exerciseId,
    required this.name,
    required this.usesExternalWeight,
    this.instructions,
    required this.restSeconds,
    required this.position,
    this.isSkipped = false,
    this.notes,
    required this.sets,
  });

  final String id;
  final String exerciseId;
  final String name;
  final bool usesExternalWeight;

  /// The plan's notes for this exercise, copied at start.
  final String? instructions;
  final int restSeconds;
  final int position;
  final bool isSkipped;
  final String? notes;
  final List<LoggedSet> sets;

  int get completedCount => sets.where((s) => s.isCompleted).length;
  bool get isDone => sets.isNotEmpty && completedCount == sets.length;
}

/// A workout with its exercises and sets, in order.
@immutable
class WorkoutDetail {
  const WorkoutDetail({required this.workout, required this.exercises});

  final Workout workout;
  final List<WorkoutExerciseItem> exercises;

  /// Sets not ticked, in exercises that are not skipped.
  int get incompleteSetCount => exercises
      .where((e) => !e.isSkipped)
      .fold(0, (n, e) => n + e.sets.where((s) => !s.isCompleted).length);
}

/// A completed set from an earlier workout.
@immutable
class PreviousSet {
  const PreviousSet({required this.setType, this.weightKg, this.reps});

  final SetType setType;
  final double? weightKg;
  final int? reps;
}

/// What the user did for an exercise the last time they completed a workout
/// containing it.
@immutable
class PreviousPerformance {
  const PreviousPerformance({required this.workoutEndedAt, required this.sets});

  final DateTime workoutEndedAt;

  /// Completed sets in order.
  final List<PreviousSet> sets;

  List<PreviousSet> ofType(SetType type) => sets.where((s) => s.setType == type).toList();
}

/// A finished workout in the history list.
@immutable
class HistoryWorkout {
  const HistoryWorkout({
    required this.workout,
    required this.exerciseCount,
    required this.completedSets,
    required this.volumeKg,
  });

  final Workout workout;

  /// Exercises not skipped.
  final int exerciseCount;

  /// Ticked sets (warm-ups included).
  final int completedSets;

  /// Σ weight × reps of ticked working sets of weighted exercises.
  final double volumeKg;

  factory HistoryWorkout.of(
    Workout workout, {
    required int exerciseCount,
    required List<SetRecord> sets,
  }) {
    var done = 0;
    double volume = 0;
    for (final s in sets) {
      if (!s.isCompleted) continue;
      done++;
      if (s.counts && s.weighted && s.weightKg != null && s.reps != null) {
        volume += s.weightKg! * s.reps!;
      }
    }
    return HistoryWorkout(
      workout: workout,
      exerciseCount: exerciseCount,
      completedSets: done,
      volumeKg: volume,
    );
  }
}
