import 'exercise.dart';

/// The exercise library on this device: the system exercises plus the
/// signed-in user's custom exercises. Changes are queued for sync.
abstract interface class ExerciseRepository {
  /// System and own custom exercises, not deleted, sorted by name.
  Stream<List<Exercise>> watchLibrary(String userId);

  /// One exercise (null if it does not exist or belongs to someone else).
  /// Deleted custom exercises are returned with [Exercise.isDeleted].
  Stream<Exercise?> watchExercise(String userId, String exerciseId);

  /// Another visible exercise with the same name (ignoring case and
  /// surrounding spaces), for the duplicate-name warning.
  Future<Exercise?> findByName(String userId, String name, {String? excludeId});

  /// Number of plans (not deleted) that use [exerciseId].
  Stream<int> watchPlanUsageCount(String userId, String exerciseId);

  /// Creates a custom exercise and returns its id.
  Future<String> createCustom(String userId, ExerciseDraft draft);

  /// Edits a custom exercise. System exercises are read-only.
  Future<void> updateCustom(String userId, String exerciseId, ExerciseDraft draft);

  /// Soft-deletes a custom exercise and removes it from the user's plans.
  /// System exercises are read-only.
  Future<void> deleteCustom(String userId, String exerciseId);
}
