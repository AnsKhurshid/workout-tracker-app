// Drift's `.check()` refers to the column getter inside its own definition;
// that is the documented Drift pattern, not real recursion.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';

// Local SQLite tables.
//
// Version 1 (Phase 2): profiles, app_settings, sync_outbox, sync_cursors.
// Version 2 (Phase 3): exercises, workout_plans, plan_exercises,
// plan_exercise_sets.
// Version 3 (Phase 4): workouts, workout_exercises, workout_sets.
//
// Mirrors of server tables keep the same column names as
// `supabase/migrations` so the sync layer can map rows one-to-one. Enum
// columns store the Postgres enum's text value.

/// Mirror of `public.profiles`. One row per user who has signed in on this
/// device; rows are isolated by `id` (the auth user id).
@DataClassName('ProfileRow')
class Profiles extends Table {
  TextColumn get id => text()();
  TextColumn get displayName => text().named('display_name').nullable()();

  /// `kg` or `lbs` (Postgres enum `weight_unit`).
  TextColumn get weightUnit => text()
      .named('weight_unit')
      .withDefault(const Constant('kg'))
      .check(weightUnit.isIn(const ['kg', 'lbs']))();
  IntColumn get defaultRestSeconds => integer()
      .named('default_rest_seconds')
      .withDefault(const Constant(90))
      .check(defaultRestSeconds.isBetweenValues(0, 3600))();
  BoolColumn get autoStartRestTimer =>
      boolean().named('auto_start_rest_timer').withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();

  /// Last `server_updated_at` seen for this row; null if never synced.
  DateTimeColumn get serverUpdatedAt => dateTime().named('server_updated_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Device-level key/value settings (theme, etc.). Not synced.
@DataClassName('AppSettingRow')
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Pending local changes waiting to be pushed to Supabase.
///
/// One row per (table, record). The row stores *which* record changed, not a
/// payload: the push always sends the record's current local state. Entries
/// are written in the same transaction as the change they describe.
@DataClassName('OutboxEntry')
class SyncOutbox extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get userId => text().named('user_id')();
  TextColumn get entityTable => text().named('entity_table')();
  TextColumn get recordId => text().named('record_id')();
  DateTimeColumn get enqueuedAt => dateTime().named('enqueued_at')();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextAttemptAt => dateTime().named('next_attempt_at')();
  TextColumn get lastError => text().named('last_error').nullable()();

  /// `pending` (will be retried) or `failed` (rejected by the server; needs
  /// attention, never silently dropped).
  TextColumn get state => text()
      .withDefault(const Constant('pending'))
      .check(state.isIn(const ['pending', 'failed']))();

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {entityTable, recordId},
  ];
}

/// Per-user, per-table pull cursor (the max `server_updated_at` received).
@DataClassName('SyncCursor')
class SyncCursors extends Table {
  TextColumn get userId => text().named('user_id')();
  TextColumn get entityTable => text().named('entity_table')();
  DateTimeColumn get cursor => dateTime().nullable()();
  DateTimeColumn get lastSyncedAt => dateTime().named('last_synced_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {userId, entityTable};
}

// Enum CHECK lists are written inline (not shared constants) because Drift's
// schema export copies them into the generated migration-test code.

/// Mirror of `public.exercises`: the system library (`owner_id` null, shipped
/// with the app and read-only) and each user's custom exercises.
@DataClassName('ExerciseRow')
class Exercises extends Table {
  TextColumn get id => text()();
  TextColumn get ownerId => text().named('owner_id').nullable()();
  TextColumn get name => text().check(name.length.isBetweenValues(1, 100))();

  /// Required. Postgres enum `exercise_category`.
  TextColumn get category => text().check(
    category.isIn(const [
      'chest',
      'back',
      'shoulders',
      'biceps',
      'triceps',
      'legs',
      'core',
      'cardio',
      'other',
    ]),
  )();

  /// Optional. Postgres enum `muscle_group`.
  TextColumn get primaryMuscleGroup => text()
      .named('primary_muscle_group')
      .nullable()
      .check(
        primaryMuscleGroup.isIn(const [
          'chest',
          'lats',
          'upper_back',
          'traps',
          'lower_back',
          'front_delts',
          'side_delts',
          'rear_delts',
          'biceps',
          'triceps',
          'forearms',
          'abs',
          'obliques',
          'hip_flexors',
          'glutes',
          'quads',
          'hamstrings',
          'adductors',
          'calves',
        ]),
      )();

  /// Comma-separated `muscle_group` values (Postgres: `muscle_group[]`).
  TextColumn get secondaryMuscleGroups =>
      text().named('secondary_muscle_groups').withDefault(const Constant(''))();

  TextColumn get equipment => text().nullable().check(
    equipment.isIn(const [
      'barbell',
      'dumbbell',
      'machine',
      'cable',
      'kettlebell',
      'bodyweight',
      'band',
      'other',
    ]),
  )();
  TextColumn get description =>
      text().nullable().check(description.length.isSmallerOrEqualValue(2000))();
  BoolColumn get usesExternalWeight =>
      boolean().named('uses_external_weight').withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();
  DateTimeColumn get serverUpdatedAt => dateTime().named('server_updated_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Mirror of `public.workout_plans`.
@DataClassName('WorkoutPlanRow')
class WorkoutPlans extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().named('user_id')();
  TextColumn get name => text().check(name.length.isBetweenValues(1, 100))();
  TextColumn get description =>
      text().nullable().check(description.length.isSmallerOrEqualValue(2000))();
  BoolColumn get isActive => boolean().named('is_active').withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();
  DateTimeColumn get serverUpdatedAt => dateTime().named('server_updated_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Mirror of `public.plan_days`: a named day of a plan ("Day 1 - Push"),
/// in order. Holds the plan's exercises for that day.
@DataClassName('PlanDayRow')
@TableIndex(name: 'plan_days_plan_idx', columns: {#planId, #position})
class PlanDays extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().named('user_id')();
  TextColumn get planId => text().named('plan_id').references(WorkoutPlans, #id)();
  TextColumn get name => text().check(name.length.isBetweenValues(1, 100))();
  IntColumn get position => integer().check(position.isBiggerOrEqualValue(0))();

  /// A rest day holds no exercises and cannot be started.
  BoolColumn get isRestDay => boolean().named('is_rest_day').withDefault(const Constant(false))();
  TextColumn get notes => text().nullable().check(notes.length.isSmallerOrEqualValue(2000))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();
  DateTimeColumn get serverUpdatedAt => dateTime().named('server_updated_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Mirror of `public.plan_exercises`: an exercise placed in a day of a plan.
/// `plan_id` is kept alongside `plan_day_id` (it is the day's plan).
@DataClassName('PlanExerciseRow')
@TableIndex(name: 'plan_exercises_plan_idx', columns: {#planId, #position})
@TableIndex(name: 'plan_exercises_day_idx', columns: {#planDayId, #position})
class PlanExercises extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().named('user_id')();
  TextColumn get planId => text().named('plan_id').references(WorkoutPlans, #id)();
  TextColumn get planDayId => text().named('plan_day_id').references(PlanDays, #id)();
  TextColumn get exerciseId => text().named('exercise_id').references(Exercises, #id)();
  IntColumn get position => integer().check(position.isBiggerOrEqualValue(0))();
  IntColumn get restSeconds => integer()
      .named('rest_seconds')
      .withDefault(const Constant(90))
      .check(restSeconds.isBetweenValues(0, 3600))();
  TextColumn get notes => text().nullable().check(notes.length.isSmallerOrEqualValue(2000))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();
  DateTimeColumn get serverUpdatedAt => dateTime().named('server_updated_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Mirror of `public.plan_exercise_sets`: the set template of a plan exercise.
@DataClassName('PlanExerciseSetRow')
@TableIndex(name: 'plan_exercise_sets_parent_idx', columns: {#planExerciseId, #position})
class PlanExerciseSets extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().named('user_id')();
  TextColumn get planExerciseId =>
      text().named('plan_exercise_id').references(PlanExercises, #id)();
  IntColumn get position => integer().check(position.isBiggerOrEqualValue(0))();
  TextColumn get setType => text()
      .named('set_type')
      .withDefault(const Constant('working'))
      .check(setType.isIn(const ['warmup', 'working']))();
  IntColumn get targetReps =>
      integer().named('target_reps').nullable().check(targetReps.isBetweenValues(1, 999))();

  /// Kilograms, rounded to 3 decimals (Postgres: `numeric(8,3)`).
  RealColumn get targetWeightKg =>
      real().named('target_weight_kg').nullable().check(targetWeightKg.isBetweenValues(0, 2000))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();
  DateTimeColumn get serverUpdatedAt => dateTime().named('server_updated_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Mirror of `public.workouts`: one workout session. An in-progress and a
/// finished workout are the same row with a different `status`.
@DataClassName('WorkoutRow')
@TableIndex(name: 'workouts_user_status_idx', columns: {#userId, #status, #endedAt})
class Workouts extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().named('user_id')();

  /// Provenance only: the plan this session was started from (null for
  /// Quick Start). Not a foreign key locally, so deleting a plan never
  /// touches history.
  TextColumn get planId => text().named('plan_id').nullable()();

  /// The plan day the workout was started from (provenance only, no FK).
  TextColumn get planDayId => text().named('plan_day_id').nullable()();
  TextColumn get name => text().check(name.length.isBetweenValues(1, 100))();

  /// `in_progress`, `completed` or `abandoned` (Postgres `workout_status`).
  TextColumn get status => text()
      .withDefault(const Constant('in_progress'))
      .check(status.isIn(const ['in_progress', 'completed', 'abandoned']))();
  DateTimeColumn get startedAt => dateTime().named('started_at')();
  DateTimeColumn get endedAt => dateTime().named('ended_at').nullable()();
  TextColumn get notes => text().nullable().check(notes.length.isSmallerOrEqualValue(2000))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();
  DateTimeColumn get serverUpdatedAt => dateTime().named('server_updated_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Mirror of `public.workout_exercises`: a snapshot of an exercise inside a
/// session. Name, weight flag and instructions are copied at start, so later
/// edits to plans or exercises never change history.
@DataClassName('WorkoutExerciseRow')
@TableIndex(name: 'workout_exercises_workout_idx', columns: {#workoutId, #position})
@TableIndex(name: 'workout_exercises_exercise_idx', columns: {#userId, #exerciseId})
class WorkoutExercises extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().named('user_id')();
  TextColumn get workoutId => text().named('workout_id').references(Workouts, #id)();
  TextColumn get exerciseId => text().named('exercise_id').references(Exercises, #id)();

  /// Provenance only (see [Workouts.planId]).
  TextColumn get planExerciseId => text().named('plan_exercise_id').nullable()();
  TextColumn get exerciseNameSnapshot => text()
      .named('exercise_name_snapshot')
      .check(exerciseNameSnapshot.length.isBetweenValues(1, 100))();
  BoolColumn get usesExternalWeightSnapshot => boolean().named('uses_external_weight_snapshot')();
  TextColumn get instructionsSnapshot => text()
      .named('instructions_snapshot')
      .nullable()
      .check(instructionsSnapshot.length.isSmallerOrEqualValue(2000))();
  IntColumn get restSeconds => integer()
      .named('rest_seconds')
      .withDefault(const Constant(90))
      .check(restSeconds.isBetweenValues(0, 3600))();
  IntColumn get position => integer().check(position.isBiggerOrEqualValue(0))();
  BoolColumn get isSkipped => boolean().named('is_skipped').withDefault(const Constant(false))();
  TextColumn get notes => text().nullable().check(notes.length.isSmallerOrEqualValue(2000))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();
  DateTimeColumn get serverUpdatedAt => dateTime().named('server_updated_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Mirror of `public.workout_sets`: one logged set. `target_*` come from the
/// plan; `weight_kg` / `reps` are what the user actually did.
@DataClassName('WorkoutSetRow')
@TableIndex(name: 'workout_sets_parent_idx', columns: {#workoutExerciseId, #position})
class WorkoutSets extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().named('user_id')();
  TextColumn get workoutExerciseId =>
      text().named('workout_exercise_id').references(WorkoutExercises, #id)();
  IntColumn get position => integer().check(position.isBiggerOrEqualValue(0))();
  TextColumn get setType => text()
      .named('set_type')
      .withDefault(const Constant('working'))
      .check(setType.isIn(const ['warmup', 'working']))();
  IntColumn get targetReps =>
      integer().named('target_reps').nullable().check(targetReps.isBetweenValues(1, 999))();
  RealColumn get targetWeightKg =>
      real().named('target_weight_kg').nullable().check(targetWeightKg.isBetweenValues(0, 2000))();

  /// Kilograms, 3 decimals. Null for bodyweight exercises or not entered.
  RealColumn get weightKg =>
      real().named('weight_kg').nullable().check(weightKg.isBetweenValues(0, 2000))();
  IntColumn get reps => integer().nullable().check(reps.isBetweenValues(0, 999))();
  BoolColumn get isCompleted =>
      boolean().named('is_completed').withDefault(const Constant(false))();
  DateTimeColumn get completedAt => dateTime().named('completed_at').nullable()();
  TextColumn get notes => text().nullable().check(notes.length.isSmallerOrEqualValue(500))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();
  DateTimeColumn get serverUpdatedAt => dateTime().named('server_updated_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
