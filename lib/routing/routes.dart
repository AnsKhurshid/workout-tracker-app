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
  static String planAddExercise(String planId) => '${plan(planId)}/add-exercise';
  static const exercises = '$workouts/exercises';
  static const newExercise = '$exercises/new';
  static String exercise(String exerciseId) => '$exercises/$exerciseId';
  static String editExercise(String exerciseId) => '${exercise(exerciseId)}/edit';

  static const publicRoutes = {welcome, login, register, checkEmail, forgotPassword};
}
