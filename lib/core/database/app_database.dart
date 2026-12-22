import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../models/exercise_enums.dart';
import '../constants/app_constants.dart';
import '../services/id_generator.dart';
import 'seed/system_exercises.dart';
import 'tables.dart';

part 'app_database.g.dart';

/// The on-device SQLite database: the source of truth for everything the
/// user does (see ARCHITECTURE.md §6).
@DriftDatabase(
  tables: [
    Profiles,
    AppSettings,
    SyncOutbox,
    SyncCursors,
    Exercises,
    WorkoutPlans,
    PlanDays,
    PlanExercises,
    PlanExerciseSets,
    Workouts,
    WorkoutExercises,
    WorkoutSets,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Opens the app's database file. `drift_flutter` stores it in the
  /// application support directory and runs SQLite on a background isolate,
  /// so queries never block the UI thread.
  factory AppDatabase.open() => AppDatabase(
    driftDatabase(
      name: AppConstants.databaseName,
      native: const DriftNativeOptions(shareAcrossIsolates: true),
    ),
  );

  /// Bump when the schema changes and add a step in [migration].
  ///
  /// * 1: Phase 2 (profiles, settings, sync bookkeeping).
  /// * 2: Phase 3 (exercises and workout plans).
  /// * 3: Phase 4 (workout sessions).
  /// * 4: plan days (plan -> days -> exercises).
  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // One step per version. Run `dart run drift_dev schema dump` after a
      // schema change and keep the old dumps in drift_schemas/.
      if (from < 2) {
        await m.createTable(exercises);
        await m.createTable(workoutPlans);
        await m.createTable(planExercises);
        await m.createTable(planExerciseSets);
        await m.createIndex(planExercisesPlanIdx);
        await m.createIndex(planExerciseSetsParentIdx);
      }
      if (from < 3) {
        await m.createTable(workouts);
        await m.createTable(workoutExercises);
        await m.createTable(workoutSets);
        await m.createIndex(workoutsUserStatusIdx);
        await m.createIndex(workoutExercisesWorkoutIdx);
        await m.createIndex(workoutExercisesExerciseIdx);
        await m.createIndex(workoutSetsParentIdx);
      }
      if (from < 4) {
        await m.createTable(planDays);
        await m.createIndex(planDaysPlanIdx);
        // Tables created by the steps above already have the new columns.
        if (from >= 2) await _movePlanExercisesIntoDays(m);
        if (from >= 3) await m.addColumn(workouts, workouts.planDayId);
        await m.createIndex(planExercisesDayIdx);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await seedSystemExercises();
    },
  );

  /// Schema 4: every existing plan that has exercises gets a "Day 1" holding
  /// them, so nothing is lost. The new days are queued for upload.
  Future<void> _movePlanExercisesIntoDays(Migrator m) async {
    final plans = await customSelect(
      'SELECT id, user_id, created_at, updated_at, deleted_at FROM workout_plans p '
      'WHERE EXISTS (SELECT 1 FROM plan_exercises e WHERE e.plan_id = p.id)',
    ).get();
    final now = DateTime.now().toUtc();
    for (final p in plans) {
      final dayId = const IdGenerator().newId();
      final userId = p.read<String>('user_id');
      await customStatement(
        'INSERT INTO plan_days (id, user_id, plan_id, name, position, created_at, updated_at, '
        'deleted_at) VALUES (?, ?, ?, ?, 0, ?, ?, ?)',
        [
          dayId,
          userId,
          p.read<String>('id'),
          'Day 1',
          p.read<String>('created_at'),
          p.read<String>('updated_at'),
          p.readNullable<String>('deleted_at'),
        ],
      );
      await into(syncOutbox).insert(
        SyncOutboxCompanion.insert(
          userId: userId,
          entityTable: 'plan_days',
          recordId: dayId,
          enqueuedAt: now,
          nextAttemptAt: now,
        ),
      );
    }
    await m.alterTable(
      TableMigration(
        planExercises,
        newColumns: [planExercises.planDayId],
        columnTransformer: {
          planExercises.planDayId: const CustomExpression<String>(
            '(SELECT d.id FROM plan_days d WHERE d.plan_id = plan_exercises.plan_id '
            'ORDER BY d.position LIMIT 1)',
          ),
        },
      ),
    );
  }

  /// Makes sure the built-in exercise library is on the device. Inserts
  /// missing rows and refreshes rows older than [SystemExercises.updatedAt];
  /// a newer copy (received from the server) is left alone. Idempotent.
  Future<void> seedSystemExercises() async {
    final version = SystemExercises.updatedAt;
    await batch((b) {
      for (final e in SystemExercises.all) {
        final row = ExercisesCompanion.insert(
          id: e.id,
          name: e.name,
          category: e.category.dbValue,
          primaryMuscleGroup: Value(e.primaryMuscle?.dbValue),
          secondaryMuscleGroups: Value(MuscleGroup.encodeList(e.secondaryMuscles)),
          equipment: Value(e.equipment.dbValue),
          usesExternalWeight: Value(e.usesExternalWeight),
          createdAt: version,
          updatedAt: version,
        );
        b.insert(
          exercises,
          row,
          onConflict: DoUpdate(
            (_) => row,
            where: ($ExercisesTable old) =>
                old.ownerId.isNull() & old.updatedAt.isSmallerThanValue(version),
          ),
        );
      }
    });
  }

  /// Forces the database to open (and migrate) now, so failures surface during
  /// app startup instead of on the first screen that reads data.
  Future<void> ensureOpen() async {
    await customSelect('SELECT 1').get();
  }
}
