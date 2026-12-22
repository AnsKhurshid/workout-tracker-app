import '../../../core/constants/app_constants.dart';
import 'workout_plan.dart';

/// Validation rules for plans and their set templates. They mirror the CHECK
/// constraints on `workout_plans`, `plan_exercises` and `plan_exercise_sets`.
abstract final class PlanValidators {
  static String? name(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter a plan name.';
    if (v.length > AppConstants.nameMaxLength) {
      return 'Use at most ${AppConstants.nameMaxLength} characters.';
    }
    return null;
  }

  static String? dayName(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter a day name.';
    if (v.length > AppConstants.nameMaxLength) {
      return 'Use at most ${AppConstants.nameMaxLength} characters.';
    }
    return null;
  }

  static String? longText(String? value) {
    if ((value?.trim().length ?? 0) > AppConstants.longTextMaxLength) {
      return 'Use at most ${AppConstants.longTextMaxLength} characters.';
    }
    return null;
  }

  static String? restSeconds(int value) {
    if (value < 0 || value > AppConstants.maxRestSeconds) {
      return 'Rest must be between 0 and ${AppConstants.maxRestSeconds ~/ 60} minutes.';
    }
    return null;
  }

  static String? reps(int? value) {
    if (value == null) return null; // no target is allowed
    if (value < 1 || value > AppConstants.maxReps) {
      return 'Reps must be between 1 and ${AppConstants.maxReps}.';
    }
    return null;
  }

  static String? weightKg(double? value) {
    if (value == null) return null;
    if (value.isNaN || value < 0 || value > AppConstants.maxWeightKg) {
      return 'Weight must be between 0 and ${AppConstants.maxWeightKg.toInt()} kg.';
    }
    return null;
  }

  /// Checks a whole set template. Returns the first problem, or null.
  static String? sets(List<PlanSetTemplate> sets) {
    if (sets.isEmpty) return 'Add at least one set.';
    if (sets.length > AppConstants.maxSetsPerExercise) {
      return 'Use at most ${AppConstants.maxSetsPerExercise} sets.';
    }
    for (var i = 0; i < sets.length; i++) {
      final error = reps(sets[i].targetReps) ?? weightKg(sets[i].targetWeightKg);
      if (error != null) return 'Set ${i + 1}: $error';
    }
    return null;
  }
}
