import 'workout_plan.dart';

/// Workout plans (templates) on this device. Every change is written locally
/// with its outbox entry in one transaction, so plans are fully manageable
/// offline. Deletes are soft (tombstones), so they sync.
abstract interface class PlanRepository {
  /// The user's plans (not deleted): active first, then by name.
  Stream<List<WorkoutPlan>> watchPlans(String userId);

  /// One plan with its days, exercises and set templates, or null if it does
  /// not exist, was deleted, or belongs to someone else.
  Stream<PlanDetail?> watchPlan(String userId, String planId);

  /// Creates a plan with one empty "Day 1". Returns the plan's id.
  /// Active plans with their days, exercises and sets (for "Today's workout").
  Stream<List<PlanDetail>> watchActivePlanDetails(String userId);

  Future<String> createPlan(String userId, {required String name, String? description});

  Future<void> updatePlanDetails(
    String userId,
    String planId, {
    required String name,
    String? description,
  });

  Future<void> setActive(String userId, String planId, {required bool active});

  /// Soft-deletes the plan with its days, exercises and sets. Workout history keeps
  /// its own copies (Phase 4), so it is unaffected.
  Future<void> deletePlan(String userId, String planId);

  /// Deep copy with new IDs. Editing the copy never changes the original.
  /// Returns the new plan's id.
  Future<String> duplicatePlan(String userId, String planId);

  // Days ----------------------------------------------------------------------

  /// Appends a day to the plan. [name] defaults to "Day N". Returns its id.
  Future<String> addDay(String userId, String planId, {String? name, bool isRestDay = false});

  /// Renames a day and/or changes its notes. Marking a day as a rest day
  /// removes its exercises (the screen asks first).
  Future<void> updateDay(
    String userId,
    String dayId, {
    required String name,
    String? notes,
    required bool isRestDay,
  });

  /// Soft-deletes the day with its exercises and sets; later days move up.
  Future<void> deleteDay(String userId, String dayId);

  /// Copies the day (exercises and sets, new IDs) to the end of the plan.
  /// Returns the new day's id.
  Future<String> duplicateDay(String userId, String dayId);

  /// Rewrites positions so the plan's days follow [orderedIds].
  Future<void> reorderDays(String userId, String planId, List<String> orderedIds);

  // Exercises -----------------------------------------------------------------

  /// Appends [exerciseId] to the end of the day with [sets] (or the default
  /// template) and [restSeconds]. Returns the new plan exercise id.
  Future<String> addExercise(
    String userId,
    String dayId,
    String exerciseId, {
    required int restSeconds,
    List<PlanSetTemplate>? sets,
  });

  Future<void> removeExercise(String userId, String planExerciseId);

  /// Rewrites positions so the day's exercises follow [orderedIds].
  Future<void> reorderExercises(String userId, String dayId, List<String> orderedIds);

  /// Saves a plan exercise's settings and its whole set template: existing
  /// sets are updated, new ones (null id) inserted, missing ones deleted.
  Future<void> updatePlanExercise(
    String userId,
    String planExerciseId, {
    required int restSeconds,
    String? notes,
    required List<PlanSetTemplate> sets,
  });
}
