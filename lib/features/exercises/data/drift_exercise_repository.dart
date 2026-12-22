import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/storage_guard.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/services/clock.dart';
import '../../../core/services/id_generator.dart';
import '../../../core/sync/outbox.dart';
import '../../../core/sync/sync_tables.dart';
import '../../../models/exercise_enums.dart';
import '../../workout_plans/data/plan_tombstones.dart';
import '../domain/exercise.dart';
import '../domain/exercise_repository.dart';
import '../domain/exercise_validators.dart';

/// Exercise library over the local database. Every change is written together
/// with its outbox entry in one transaction; the sync engine (Phase 6)
/// uploads the queue.
class DriftExerciseRepository implements ExerciseRepository {
  DriftExerciseRepository({
    required this._db,
    required this._outbox,
    required this._clock,
    required this._ids,
    required this._logger,
  });

  final AppDatabase _db;
  final Outbox _outbox;
  final Clock _clock;
  final IdGenerator _ids;
  final AppLogger _logger;

  static const systemReadOnlyMessage = "Built-in exercises can't be changed or deleted.";

  static Exercise toDomain(ExerciseRow row) => Exercise(
    id: row.id,
    ownerId: row.ownerId,
    name: row.name,
    category: ExerciseCategory.fromDb(row.category),
    primaryMuscle: MuscleGroup.fromDb(row.primaryMuscleGroup),
    secondaryMuscles: MuscleGroup.decodeList(row.secondaryMuscleGroups),
    equipment: EquipmentType.fromDb(row.equipment),
    description: row.description,
    usesExternalWeight: row.usesExternalWeight,
    isDeleted: row.deletedAt != null,
  );

  /// System exercises and [userId]'s own.
  Expression<bool> _visibleTo($ExercisesTable e, String userId) =>
      e.ownerId.isNull() | e.ownerId.equals(userId);

  @override
  Stream<List<Exercise>> watchLibrary(String userId) {
    final query = _db.select(_db.exercises)
      ..where((e) => _visibleTo(e, userId) & e.deletedAt.isNull())
      ..orderBy([(e) => OrderingTerm(expression: e.name.collate(Collate.noCase))]);
    return query.watch().map((rows) => rows.map(toDomain).toList());
  }

  @override
  Stream<Exercise?> watchExercise(String userId, String exerciseId) {
    final query = _db.select(_db.exercises)
      ..where((e) => e.id.equals(exerciseId) & _visibleTo(e, userId));
    return query.watchSingleOrNull().map((row) => row == null ? null : toDomain(row));
  }

  @override
  Future<Exercise?> findByName(String userId, String name, {String? excludeId}) =>
      guardStorage(_logger, 'find exercise by name', () async {
        final wanted = name.trim().toLowerCase();
        if (wanted.isEmpty) return null;
        final query = _db.select(_db.exercises)
          ..where(
            (e) =>
                _visibleTo(e, userId) &
                e.deletedAt.isNull() &
                e.name.trim().lower().equals(wanted) &
                (excludeId == null ? const Constant(true) : e.id.equals(excludeId).not()),
          )
          ..limit(1);
        final row = await query.getSingleOrNull();
        return row == null ? null : toDomain(row);
      });

  @override
  Stream<int> watchPlanUsageCount(String userId, String exerciseId) {
    final pe = _db.planExercises;
    final plans = _db.workoutPlans;
    final count = pe.planId.count(distinct: true);
    final query = _db.selectOnly(pe).join([innerJoin(plans, plans.id.equalsExp(pe.planId))])
      ..addColumns([count])
      ..where(
        pe.exerciseId.equals(exerciseId) &
            pe.userId.equals(userId) &
            pe.deletedAt.isNull() &
            plans.deletedAt.isNull(),
      );
    return query.map((row) => row.read(count) ?? 0).watchSingle();
  }

  static void _validate(ExerciseDraft draft) {
    final error =
        ExerciseValidators.name(draft.name) ??
        ExerciseValidators.description(draft.description) ??
        ExerciseValidators.muscles(draft.primaryMuscle, draft.secondaryMuscles);
    if (error != null) throw ValidationFailure(error);
  }

  static String? _clean(String? text) {
    final t = text?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  ExercisesCompanion _fields(ExerciseDraft draft) => ExercisesCompanion(
    name: Value(draft.name.trim()),
    category: Value(draft.category.dbValue),
    primaryMuscleGroup: Value(draft.primaryMuscle?.dbValue),
    secondaryMuscleGroups: Value(MuscleGroup.encodeList(draft.secondaryMuscles)),
    equipment: Value(draft.equipment?.dbValue),
    description: Value(_clean(draft.description)),
    usesExternalWeight: Value(draft.usesExternalWeight),
  );

  @override
  Future<String> createCustom(String userId, ExerciseDraft draft) {
    _validate(draft);
    return guardStorage(_logger, 'create exercise', () async {
      final id = _ids.newId();
      final now = _clock.nowUtc();
      await _db.transaction(() async {
        await _db
            .into(_db.exercises)
            .insert(
              _fields(draft).copyWith(
                id: Value(id),
                ownerId: Value(userId),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
            );
        await _outbox.enqueue(userId: userId, table: SyncTables.exercises, recordId: id);
      });
      return id;
    });
  }

  /// Loads a custom exercise owned by [userId], or throws.
  Future<ExerciseRow> _ownCustom(String userId, String exerciseId) async {
    final row = await (_db.select(
      _db.exercises,
    )..where((e) => e.id.equals(exerciseId))).getSingleOrNull();
    if (row == null || row.deletedAt != null) {
      throw const ValidationFailure('This exercise no longer exists.');
    }
    if (row.ownerId == null) throw const ValidationFailure(systemReadOnlyMessage);
    if (row.ownerId != userId) throw const ValidationFailure('This exercise is not yours.');
    return row;
  }

  @override
  Future<void> updateCustom(String userId, String exerciseId, ExerciseDraft draft) {
    _validate(draft);
    return guardStorage(_logger, 'update exercise', () async {
      await _db.transaction(() async {
        await _ownCustom(userId, exerciseId);
        await (_db.update(_db.exercises)..where((e) => e.id.equals(exerciseId))).write(
          _fields(draft).copyWith(updatedAt: Value(_clock.nowUtc())),
        );
        await _outbox.enqueue(userId: userId, table: SyncTables.exercises, recordId: exerciseId);
      });
    });
  }

  @override
  Future<void> deleteCustom(String userId, String exerciseId) =>
      guardStorage(_logger, 'delete exercise', () async {
        await _db.transaction(() async {
          await _ownCustom(userId, exerciseId);
          final now = _clock.nowUtc();

          // Remove the exercise from plans first, so no plan points at a
          // deleted exercise.
          final placements =
              await (_db.select(_db.planExercises)..where(
                    (p) =>
                        p.exerciseId.equals(exerciseId) &
                        p.userId.equals(userId) &
                        p.deletedAt.isNull(),
                  ))
                  .get();
          final tombstones = PlanTombstones(_db, _outbox);
          for (final placement in placements) {
            await tombstones.planExercise(userId, placement.id, now);
          }

          await (_db.update(_db.exercises)..where((e) => e.id.equals(exerciseId))).write(
            ExercisesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
          );
          await _outbox.enqueue(userId: userId, table: SyncTables.exercises, recordId: exerciseId);
        });
      });
}
