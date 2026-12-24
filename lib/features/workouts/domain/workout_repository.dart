import '../../../core/errors/domain_exception.dart';
import '../../progress/domain/training_stats.dart';
import 'workout.dart';

/// Thrown when starting a workout while another one is in progress. Only
/// one workout may be in progress per user (ARCHITECTURE.md §6).
class WorkoutInProgressException implements DomainException {
  const WorkoutInProgressException(this.active);

  final Workout active;
}

/// Workout sessions on this device. Every change is written immediately
/// (autosave) together with its outbox entry, so a workout survives the app
/// being closed or killed.
abstract interface class WorkoutRepository {
  /// The user's in-progress workout, or null.
  Stream<Workout?> watchActive(String userId);

  /// One workout with its exercises and sets (null if missing or foreign).
  Stream<WorkoutDetail?> watchWorkout(String userId, String workoutId);

  /// For each exercise id: the completed sets from the most recent completed
  /// workout containing it, excluding [excludeWorkoutId] (and, when that
  /// workout is finished, anything after it started). Abandoned and deleted
  /// workouts are ignored.
  Stream<Map<String, PreviousPerformance>> watchPreviousPerformance(
    String userId,
    Set<String> exerciseIds, {
    String? excludeWorkoutId,
  });

  /// Copies one day of a plan into a new workout (snapshot) in one
  /// transaction. Throws [WorkoutInProgressException] if one is already in
  /// progress.
  Future<String> startFromDay(String userId, String dayId);

  /// Starts an empty workout (Quick Start).
  Future<String> startEmpty(String userId, {String name = 'Quick workout'});

  /// Adds an exercise at the end. Its sets follow the last time it was done
  /// (or 3 sets).
  Future<String> addExercise(
    String userId,
    String workoutId,
    String exerciseId, {
    required int restSeconds,
  });

  Future<void> removeExercise(String userId, String workoutExerciseId);
  Future<void> setSkipped(String userId, String workoutExerciseId, {required bool skipped});

  /// Moves an exercise up (negative) or down (positive) by [offset].
  Future<void> moveExercise(String userId, String workoutExerciseId, int offset);
  Future<void> updateExerciseNotes(String userId, String workoutExerciseId, String? notes);

  Future<String> addSet(String userId, String workoutExerciseId);
  Future<void> removeSet(String userId, String setId);
  Future<void> toggleSetType(String userId, String setId);

  /// Saves what the user typed (autosave while typing). Null clears a value.
  Future<void> updateSetValues(String userId, String setId, {double? weightKg, int? reps});

  /// Ticks a set with these values. Reps are required.
  Future<void> completeSet(String userId, String setId, {double? weightKg, required int reps});
  Future<void> uncompleteSet(String userId, String setId);

  Future<void> updateWorkoutNotes(String userId, String workoutId, String? notes);

  /// Ends the workout as completed. Unticked sets are kept but don't count.
  Future<void> finish(String userId, String workoutId);

  /// Ends the workout as abandoned. It is kept (never silently deleted).
  Future<void> abandon(String userId, String workoutId);

  // History -------------------------------------------------------------------

  /// Finished workouts (completed and abandoned), newest first, with counts.
  Stream<List<HistoryWorkout>> watchHistory(String userId);

  /// Every set of every completed workout, oldest first, for statistics.
  Stream<List<SetRecord>> watchSetRecords(String userId);

  /// Renames a completed workout and changes when it started and ended.
  Future<void> updateWorkoutDetails(
    String userId,
    String workoutId, {
    required String name,
    required DateTime startedAt,
    required DateTime endedAt,
  });

  /// Soft-deletes a finished workout with its exercises and sets.
  Future<void> deleteWorkout(String userId, String workoutId);
}
