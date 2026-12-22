/// Names of synced tables, as they appear in Postgres and in the outbox.
///
/// The order is the push order: parents before children, so foreign keys hold
/// on the server.
abstract final class SyncTables {
  static const profiles = 'profiles';
  static const exercises = 'exercises';
  static const workoutPlans = 'workout_plans';
  static const planDays = 'plan_days';
  static const planExercises = 'plan_exercises';
  static const planExerciseSets = 'plan_exercise_sets';
  static const workouts = 'workouts';
  static const workoutExercises = 'workout_exercises';
  static const workoutSets = 'workout_sets';

  static const pushOrder = <String>[
    profiles,
    exercises,
    workoutPlans,
    planDays,
    planExercises,
    planExerciseSets,
    workouts,
    workoutExercises,
    workoutSets,
  ];
}
