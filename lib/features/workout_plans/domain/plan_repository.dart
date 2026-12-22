import 'workout_plan.dart';

/// Workout plans (templates) on this device. Every change is written locally
/// with its outbox entry in one transaction, so plans are fully manageable
/// offline. Deletes are soft (tombstones), so they sync.
abstract interface class PlanRepository {
  /// The user's plans (not deleted): active first, then by name.
  Stream<List<WorkoutPlan>> watchPlans(String userId);

  /// One plan with its exercises and set templates, or null if it does not
  /// exist, was deleted, or belongs to someone else.
  Stream<PlanDetail?> watchPlan(String userId, String planId);

  Future<String> createPlan(String userId, {required String name, String? description});

  Future<void> updatePlanDetails(
    String userId,
    String planId, {
    required String name,
    String? description,
  });

  Future<void> setActive(String userId, String planId, {required bool active});

  /// Soft-deletes the plan with its exercises and sets. Workout history keeps
  /// its own copies (Phase 4), so it is unaffected.
  Future<void> deletePlan(String userId, String planId);

  /// Deep copy with new IDs. Editing the copy never changes the original.
  /// Returns the new plan's id.
  Future<String> duplicatePlan(String userId, String planId);

  /// Appends [exerciseId] to the end of the plan with [sets] (or the default
  /// template) and [restSeconds]. Returns the new plan exercise id.
  Future<String> addExercise(
    String userId,
    String planId,
    String exerciseId, {
    required int restSeconds,
    List<PlanSetTemplate>? sets,
  });

  Future<void> removeExercise(String userId, String planExerciseId);

  /// Rewrites positions so the plan's exercises follow [orderedIds].
  Future<void> reorderExercises(String userId, String planId, List<String> orderedIds);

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
