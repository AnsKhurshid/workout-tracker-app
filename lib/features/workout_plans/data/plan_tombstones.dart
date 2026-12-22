import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/sync/outbox.dart';
import '../../../core/sync/sync_tables.dart';

/// Soft-delete helpers shared by the plan and exercise repositories. Call
/// them inside a transaction. Each tombstoned row is queued for sync, so the
/// delete reaches the server and other devices.
class PlanTombstones {
  PlanTombstones(this._db, this._outbox);

  final AppDatabase _db;
  final Outbox _outbox;

  /// Tombstones one set template row.
  Future<void> set(String userId, String setId, DateTime now) async {
    await (_db.update(_db.planExerciseSets)..where((s) => s.id.equals(setId))).write(
      PlanExerciseSetsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
    await _outbox.enqueue(userId: userId, table: SyncTables.planExerciseSets, recordId: setId);
  }

  /// Tombstones a plan exercise and all of its set templates.
  Future<void> planExercise(String userId, String planExerciseId, DateTime now) async {
    final sets = await (_db.select(
      _db.planExerciseSets,
    )..where((s) => s.planExerciseId.equals(planExerciseId) & s.deletedAt.isNull())).get();
    for (final s in sets) {
      await set(userId, s.id, now);
    }
    await (_db.update(_db.planExercises)..where((p) => p.id.equals(planExerciseId))).write(
      PlanExercisesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
    await _outbox.enqueue(
      userId: userId,
      table: SyncTables.planExercises,
      recordId: planExerciseId,
    );
  }

  /// Tombstones a plan with everything in it.
  Future<void> plan(String userId, String planId, DateTime now) async {
    final items = await (_db.select(
      _db.planExercises,
    )..where((p) => p.planId.equals(planId) & p.deletedAt.isNull())).get();
    for (final item in items) {
      await planExercise(userId, item.id, now);
    }
    await (_db.update(_db.workoutPlans)..where((p) => p.id.equals(planId))).write(
      WorkoutPlansCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
    await _outbox.enqueue(userId: userId, table: SyncTables.workoutPlans, recordId: planId);
  }
}
