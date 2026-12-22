import 'package:drift/drift.dart';
import 'package:gym_tracker/core/database/app_database.dart';
import 'package:gym_tracker/core/logging/app_logger.dart';
import 'package:gym_tracker/core/services/clock.dart';
import 'package:gym_tracker/core/services/id_generator.dart';
import 'package:gym_tracker/core/sync/outbox.dart';
import 'package:gym_tracker/features/exercises/data/drift_exercise_repository.dart';
import 'package:gym_tracker/features/workout_plans/data/drift_plan_repository.dart';
import 'package:gym_tracker/features/workouts/data/drift_workout_repository.dart';

import 'test_database.dart';

/// An in-memory database with the Phase 3 repositories wired to a fixed clock.
class RepoHarness {
  RepoHarness({AppDatabase? database, FixedClock? fixedClock})
    : db = database ?? newTestDatabase(),
      clock = fixedClock ?? FixedClock(DateTime.utc(2026, 12, 22, 9)) {
    final logger = AppLogger(minLevel: LogLevel.error);
    outbox = Outbox(db, clock);
    exercises = DriftExerciseRepository(
      db: db,
      outbox: outbox,
      clock: clock,
      ids: const IdGenerator(),
      logger: logger,
    );
    plans = DriftPlanRepository(
      db: db,
      outbox: outbox,
      clock: clock,
      ids: const IdGenerator(),
      logger: logger,
    );
    workouts = DriftWorkoutRepository(
      db: db,
      outbox: outbox,
      clock: clock,
      ids: const IdGenerator(),
      logger: logger,
    );
  }

  final AppDatabase db;
  final FixedClock clock;
  late final Outbox outbox;
  late final DriftExerciseRepository exercises;
  late final DriftPlanRepository plans;
  late final DriftWorkoutRepository workouts;

  /// Outbox entries as `table:recordId`.
  Future<Set<String>> queued() async => {
    for (final e in await db.select(db.syncOutbox).get()) '${e.entityTable}:${e.recordId}',
  };

  /// The first live day of [planId] (every new plan has "Day 1").
  Future<String> day(String planId, [int index = 0]) async {
    final days =
        await (db.select(db.planDays)
              ..where((d) => d.planId.equals(planId) & d.deletedAt.isNull())
              ..orderBy([(d) => OrderingTerm.asc(d.position)]))
            .get();
    return days[index].id;
  }

  Future<void> close() => db.close();
}

/// IDs of system exercises used in tests.
abstract final class SystemIds {
  static const benchPress = 'c8bee7ea-99c2-5dfc-99a5-845ff24957cd'; // Barbell Bench Press
  static const pullUp = 'a3b67c17-7c88-5a7e-8851-35357ab773ba'; // Pull-Up (bodyweight)
  static const backSquat = '80bde4bd-dc08-5b47-9f99-5cffeffb7523'; // Back Squat
  static const plank = 'adf9b811-89e8-5cba-97f2-bca95b887fd4'; // Plank (bodyweight)
}
