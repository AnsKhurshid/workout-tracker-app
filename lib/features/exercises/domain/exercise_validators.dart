import '../../../core/constants/app_constants.dart';
import '../../../models/exercise_enums.dart';

/// Validation rules for custom exercises. They mirror the CHECK constraints on
/// `public.exercises`.
abstract final class ExerciseValidators {
  static String? name(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter a name.';
    if (v.length > AppConstants.nameMaxLength) {
      return 'Use at most ${AppConstants.nameMaxLength} characters.';
    }
    return null;
  }

  static String? description(String? value) {
    if ((value?.trim().length ?? 0) > AppConstants.longTextMaxLength) {
      return 'Use at most ${AppConstants.longTextMaxLength} characters.';
    }
    return null;
  }

  static String? muscles(MuscleGroup? primary, List<MuscleGroup> secondary) {
    if (primary != null && secondary.contains(primary)) {
      return '${primary.label} is already the primary muscle.';
    }
    return null;
  }
}
