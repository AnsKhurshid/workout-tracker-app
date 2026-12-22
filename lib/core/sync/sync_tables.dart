/// Names of synced tables, as they appear in Postgres and in the outbox.
///
/// The order is the push order: parents before children, so foreign keys hold
/// on the server. Phase 4 adds the workout session tables here.
abstract final class SyncTables {
  static const profiles = 'profiles';
  static const exercises = 'exercises';
  static const workoutPlans = 'workout_plans';
  static const planExercises = 'plan_exercises';
  static const planExerciseSets = 'plan_exercise_sets';

  static const pushOrder = <String>[
    profiles,
    exercises,
    workoutPlans,
    planExercises,
    planExerciseSets,
  ];
}
