/// Route paths. Paths are deep-link compatible (`/profile` etc.).
abstract final class Routes {
  // Public (signed-out) routes.
  static const welcome = '/welcome';
  static const login = '/login';
  static const register = '/register';
  static const checkEmail = '/register/check-email';
  static const forgotPassword = '/forgot-password';

  // Password recovery (temporary session from the reset email link).
  static const resetPassword = '/reset-password';

  // Authenticated shell tabs.
  static const home = '/home';
  static const workouts = '/workouts';
  static const progress = '/progress';
  static const profile = '/profile';

  // Workouts tab: plans and the exercise library (Phase 3).
  static String plan(String planId) => '$workouts/plans/$planId';
  static String planExercise(String planId, String planExerciseId) =>
      '${plan(planId)}/exercises/$planExerciseId';
  static String planDay(String planId, String dayId) => '${plan(planId)}/days/$dayId';
  static String planDayAddExercise(String planId, String dayId) =>
      '${planDay(planId, dayId)}/add-exercise';
  static const history = '$workouts/history';
  static String historyWorkout(String workoutId) => '$history/$workoutId';
  static const exercises = '$workouts/exercises';
  static const newExercise = '$exercises/new';
  static String exercise(String exerciseId) => '$exercises/$exerciseId';
  static String editExercise(String exerciseId) => '${exercise(exerciseId)}/edit';

  // Workout session (Phase 4): full screen, outside the tab shell.
  static const activeWorkout = '/workout/active';
  static const activeWorkoutAddExercise = '$activeWorkout/add-exercise';
  static const activeWorkoutNewExercise = '$activeWorkout/new-exercise';
  static String workoutSummary(String workoutId) => '/workout/summary/$workoutId';

  // Editing a finished workout (Phase 5): full screen, outside the tab shell.
  static String editWorkout(String workoutId) => '/workout/edit/$workoutId';
  static String editWorkoutAddExercise(String workoutId) =>
      '${editWorkout(workoutId)}/add-exercise';

  // Progress tab (Phase 5).
  static String exerciseProgress(String exerciseId) => '$progress/exercises/$exerciseId';

  static const publicRoutes = {welcome, login, register, checkEmail, forgotPassword};
}
