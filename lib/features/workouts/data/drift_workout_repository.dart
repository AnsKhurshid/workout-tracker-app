import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/storage_guard.dart';
import '../../../core/database/watch_query.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/services/clock.dart';
import '../../../core/services/id_generator.dart';
import '../../../core/sync/outbox.dart';
import '../../../core/sync/sync_tables.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../models/exercise_enums.dart';
import '../../progress/domain/training_stats.dart';
import '../domain/workout.dart';
import '../domain/workout_repository.dart';

/// Workout sessions over the local database. Each change commits together
/// with its outbox entries; the sync engine (Phase 6) uploads them.
class DriftWorkoutRepository implements WorkoutRepository {
  DriftWorkoutRepository({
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

  static const _workoutGone = ValidationFailure('This workout no longer exists.');
  static const _notActive = ValidationFailure('This workout has already ended.');
  static const _notEditable = ValidationFailure("A discarded workout can't be changed.");
  static const _exerciseGone = ValidationFailure('This exercise is no longer in the workout.');
  static const _setGone = ValidationFailure('This set no longer exists.');

  Future<T> _guard<T>(String operation, Future<T> Function() body) =>
      guardStorage(_logger, operation, body);

  Future<void> _enqueue(String userId, String table, String id) =>
      _outbox.enqueue(userId: userId, table: table, recordId: id);

  static String? _clean(String? text) {
    final t = text?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  // ---------------------------------------------------------------------------
  // Mapping
  // ---------------------------------------------------------------------------

  static Workout _workout(WorkoutRow r) => Workout(
    id: r.id,
    name: r.name,
    planId: r.planId,
    planDayId: r.planDayId,
    status: WorkoutStatus.fromDb(r.status),
    startedAt: r.startedAt,
    endedAt: r.endedAt,
    notes: r.notes,
  );

  static LoggedSet _set(WorkoutSetRow r) => LoggedSet(
    id: r.id,
    position: r.position,
    setType: SetType.fromDb(r.setType),
    targetReps: r.targetReps,
    targetWeightKg: r.targetWeightKg,
    weightKg: r.weightKg,
    reps: r.reps,
    isCompleted: r.isCompleted,
    completedAt: r.completedAt,
  );

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  Future<WorkoutRow?> _findActive(String userId) =>
      (_db.select(_db.workouts)
            ..where(
              (w) =>
                  w.userId.equals(userId) & w.status.equals('in_progress') & w.deletedAt.isNull(),
            )
            ..orderBy([(w) => OrderingTerm.desc(w.startedAt)])
            ..limit(1))
          .getSingleOrNull();

  @override
  Stream<Workout?> watchActive(String userId) {
    final query = _db.select(_db.workouts)
      ..where(
        (w) => w.userId.equals(userId) & w.status.equals('in_progress') & w.deletedAt.isNull(),
      )
      ..orderBy([(w) => OrderingTerm.desc(w.startedAt)])
      ..limit(1);
    return query.watchSingleOrNull().map((r) => r == null ? null : _workout(r));
  }

  @override
  Stream<WorkoutDetail?> watchWorkout(String userId, String workoutId) => watchQuery(_db, [
    _db.workouts,
    _db.workoutExercises,
    _db.workoutSets,
  ], () => _guard('load workout', () => _load(userId, workoutId)));

  Future<WorkoutDetail?> _load(String userId, String workoutId) async {
    final w =
        await (_db.select(_db.workouts)..where(
              (w) => w.id.equals(workoutId) & w.userId.equals(userId) & w.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (w == null) return null;
    final items =
        await (_db.select(_db.workoutExercises)
              ..where((e) => e.workoutId.equals(workoutId) & e.deletedAt.isNull())
              ..orderBy([
                (e) => OrderingTerm.asc(e.position),
                (e) => OrderingTerm.asc(e.createdAt),
              ]))
            .get();
    final setsByParent = <String, List<LoggedSet>>{};
    if (items.isNotEmpty) {
      final sets =
          await (_db.select(_db.workoutSets)
                ..where(
                  (s) => s.workoutExerciseId.isIn(items.map((i) => i.id)) & s.deletedAt.isNull(),
                )
                ..orderBy([
                  (s) => OrderingTerm.asc(s.position),
                  (s) => OrderingTerm.asc(s.createdAt),
                ]))
              .get();
      for (final s in sets) {
        setsByParent.putIfAbsent(s.workoutExerciseId, () => []).add(_set(s));
      }
    }
    return WorkoutDetail(
      workout: _workout(w),
      exercises: [
        for (final i in items)
          WorkoutExerciseItem(
            id: i.id,
            exerciseId: i.exerciseId,
            name: i.exerciseNameSnapshot,
            usesExternalWeight: i.usesExternalWeightSnapshot,
            instructions: i.instructionsSnapshot,
            restSeconds: i.restSeconds,
            position: i.position,
            isSkipped: i.isSkipped,
            notes: i.notes,
            sets: setsByParent[i.id] ?? const [],
          ),
      ],
    );
  }

  @override
  Stream<Map<String, PreviousPerformance>> watchPreviousPerformance(
    String userId,
    Set<String> exerciseIds, {
    String? excludeWorkoutId,
  }) => watchQuery(
    _db,
    [_db.workouts, _db.workoutExercises, _db.workoutSets],
    () => _guard(
      'load previous performance',
      () => _previous(userId, exerciseIds, excludeWorkoutId: excludeWorkoutId),
    ),
  );

  Future<Map<String, PreviousPerformance>> _previous(
    String userId,
    Set<String> exerciseIds, {
    String? excludeWorkoutId,
  }) async {
    if (exerciseIds.isEmpty) return const {};
    final w = _db.workouts;
    final we = _db.workoutExercises;
    // When editing a past workout, "previous" means before it started.
    final current = excludeWorkoutId == null
        ? null
        : await (_db.select(w)..where((x) => x.id.equals(excludeWorkoutId))).getSingleOrNull();
    final before = current != null && current.status != 'in_progress' ? current.startedAt : null;
    // Every non-deleted occurrence of these exercises in completed workouts,
    // newest workout first.
    final rows =
        await (_db.select(we).join([innerJoin(w, w.id.equalsExp(we.workoutId))])
              ..where(
                we.userId.equals(userId) &
                    we.exerciseId.isIn(exerciseIds) &
                    we.deletedAt.isNull() &
                    w.status.equals('completed') &
                    w.deletedAt.isNull() &
                    (excludeWorkoutId == null
                        ? const Constant(true)
                        : w.id.equals(excludeWorkoutId).not()) &
                    (before == null ? const Constant(true) : w.endedAt.isSmallerThanValue(before)),
              )
              ..orderBy([OrderingTerm.desc(w.endedAt), OrderingTerm.asc(we.position)]))
            .get();

    final chosen = <String, ({WorkoutExerciseRow item, DateTime endedAt})>{};
    for (final r in rows) {
      final item = r.readTable(we);
      final workout = r.readTable(w);
      final current = chosen[item.exerciseId];
      // The newest workout wins; within it, the first occurrence.
      if (current == null) chosen[item.exerciseId] = (item: item, endedAt: workout.endedAt!);
    }
    if (chosen.isEmpty) return const {};

    final sets =
        await (_db.select(_db.workoutSets)
              ..where(
                (s) =>
                    s.workoutExerciseId.isIn(chosen.values.map((c) => c.item.id)) &
                    s.deletedAt.isNull() &
                    s.isCompleted.equals(true),
              )
              ..orderBy([
                (s) => OrderingTerm.asc(s.position),
                (s) => OrderingTerm.asc(s.createdAt),
              ]))
            .get();
    final byParent = <String, List<PreviousSet>>{};
    for (final s in sets) {
      byParent
          .putIfAbsent(s.workoutExerciseId, () => [])
          .add(PreviousSet(setType: SetType.fromDb(s.setType), weightKg: s.weightKg, reps: s.reps));
    }
    return {
      for (final entry in chosen.entries)
        if (byParent[entry.value.item.id] case final list? when list.isNotEmpty)
          entry.key: PreviousPerformance(workoutEndedAt: entry.value.endedAt, sets: list),
    };
  }

  // ---------------------------------------------------------------------------
  // Ownership helpers
  // ---------------------------------------------------------------------------

  /// A workout whose contents can be changed: in progress, or completed
  /// (editing history). Abandoned workouts are read-only.
  Future<WorkoutRow> _ownEditable(String userId, String workoutId) async {
    final w =
        await (_db.select(_db.workouts)..where(
              (w) => w.id.equals(workoutId) & w.userId.equals(userId) & w.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (w == null) throw _workoutGone;
    if (w.status == 'abandoned') throw _notEditable;
    return w;
  }

  Future<WorkoutRow> _ownActive(String userId, String workoutId) async {
    final w =
        await (_db.select(_db.workouts)..where(
              (w) => w.id.equals(workoutId) & w.userId.equals(userId) & w.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (w == null) throw _workoutGone;
    if (w.status != 'in_progress') throw _notActive;
    return w;
  }

  Future<WorkoutExerciseRow> _ownItem(String userId, String id) async {
    final row =
        await (_db.select(_db.workoutExercises)
              ..where((e) => e.id.equals(id) & e.userId.equals(userId) & e.deletedAt.isNull()))
            .getSingleOrNull();
    if (row == null) throw _exerciseGone;
    await _ownEditable(userId, row.workoutId);
    return row;
  }

  Future<WorkoutSetRow> _ownSet(String userId, String id) async {
    final row =
        await (_db.select(_db.workoutSets)
              ..where((s) => s.id.equals(id) & s.userId.equals(userId) & s.deletedAt.isNull()))
            .getSingleOrNull();
    if (row == null) throw _setGone;
    await _ownItem(userId, row.workoutExerciseId);
    return row;
  }

  /// Marks the workout changed, so it syncs and its `updated_at` is fresh.
  Future<void> _touch(String userId, String workoutId, DateTime now) async {
    await (_db.update(
      _db.workouts,
    )..where((w) => w.id.equals(workoutId))).write(WorkoutsCompanion(updatedAt: Value(now)));
    await _enqueue(userId, SyncTables.workouts, workoutId);
  }

  // ---------------------------------------------------------------------------
  // Starting
  // ---------------------------------------------------------------------------

  Future<void> _ensureNoneActive(String userId) async {
    final active = await _findActive(userId);
    if (active != null) throw WorkoutInProgressException(_workout(active));
  }

  /// "Push Pull Legs · Pull", kept within the name limit.
  static String workoutName(String planName, String dayName) {
    final full = '$planName · $dayName';
    return full.length <= AppConstants.nameMaxLength
        ? full
        : full.substring(0, AppConstants.nameMaxLength).trimRight();
  }

  Future<String> _insertWorkout(
    String userId, {
    required String name,
    String? planId,
    String? planDayId,
  }) async {
    final id = _ids.newId();
    final now = _clock.nowUtc();
    await _db
        .into(_db.workouts)
        .insert(
          WorkoutsCompanion.insert(
            id: id,
            userId: userId,
            planId: Value(planId),
            planDayId: Value(planDayId),
            name: name,
            startedAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await _enqueue(userId, SyncTables.workouts, id);
    return id;
  }

  Future<String> _insertItem(
    String userId,
    String workoutId, {
    required ExerciseRow exercise,
    required int position,
    required int restSeconds,
    String? planExerciseId,
    String? instructions,
    required List<({SetType type, int? targetReps, double? targetWeightKg})> sets,
  }) async {
    final id = _ids.newId();
    final now = _clock.nowUtc();
    await _db
        .into(_db.workoutExercises)
        .insert(
          WorkoutExercisesCompanion.insert(
            id: id,
            userId: userId,
            workoutId: workoutId,
            exerciseId: exercise.id,
            planExerciseId: Value(planExerciseId),
            exerciseNameSnapshot: exercise.name,
            usesExternalWeightSnapshot: exercise.usesExternalWeight,
            instructionsSnapshot: Value(instructions),
            restSeconds: Value(restSeconds),
            position: position,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await _enqueue(userId, SyncTables.workoutExercises, id);
    for (final (i, s) in sets.indexed) {
      await _insertSet(
        userId,
        id,
        position: i,
        type: s.type,
        targetReps: s.targetReps,
        targetWeightKg: exercise.usesExternalWeight ? s.targetWeightKg : null,
      );
    }
    return id;
  }

  Future<String> _insertSet(
    String userId,
    String workoutExerciseId, {
    required int position,
    required SetType type,
    int? targetReps,
    double? targetWeightKg,
  }) async {
    final id = _ids.newId();
    final now = _clock.nowUtc();
    await _db
        .into(_db.workoutSets)
        .insert(
          WorkoutSetsCompanion.insert(
            id: id,
            userId: userId,
            workoutExerciseId: workoutExerciseId,
            position: position,
            setType: Value(type.dbValue),
            targetReps: Value(targetReps),
            targetWeightKg: Value(targetWeightKg),
            createdAt: now,
            updatedAt: now,
          ),
        );
    await _enqueue(userId, SyncTables.workoutSets, id);
    return id;
  }

  @override
  Future<String> startFromDay(String userId, String dayId) => _guard('start workout', () {
    return _db.transaction(() async {
      await _ensureNoneActive(userId);
      final day =
          await (_db.select(_db.planDays)
                ..where((d) => d.id.equals(dayId) & d.userId.equals(userId) & d.deletedAt.isNull()))
              .getSingleOrNull();
      final plan = day == null
          ? null
          : await (_db.select(
              _db.workoutPlans,
            )..where((p) => p.id.equals(day.planId) & p.deletedAt.isNull())).getSingleOrNull();
      if (day == null || plan == null) {
        throw const ValidationFailure('This plan day no longer exists.');
      }
      if (day.isRestDay) throw const ValidationFailure('This is a rest day.');

      final pe = _db.planExercises;
      final ex = _db.exercises;
      final items =
          await (_db.select(pe).join([innerJoin(ex, ex.id.equalsExp(pe.exerciseId))])
                ..where(pe.planDayId.equals(dayId) & pe.deletedAt.isNull())
                ..orderBy([OrderingTerm.asc(pe.position), OrderingTerm.asc(pe.createdAt)]))
              .get();

      final workoutId = await _insertWorkout(
        userId,
        name: workoutName(plan.name, day.name),
        planId: plan.id,
        planDayId: day.id,
      );
      for (final (index, row) in items.indexed) {
        final item = row.readTable(pe);
        final templates =
            await (_db.select(_db.planExerciseSets)
                  ..where((s) => s.planExerciseId.equals(item.id) & s.deletedAt.isNull())
                  ..orderBy([(s) => OrderingTerm.asc(s.position)]))
                .get();
        await _insertItem(
          userId,
          workoutId,
          exercise: row.readTable(ex),
          position: index,
          restSeconds: item.restSeconds,
          planExerciseId: item.id,
          instructions: item.notes,
          sets: [
            for (final t in templates)
              (
                type: SetType.fromDb(t.setType),
                targetReps: t.targetReps,
                targetWeightKg: t.targetWeightKg,
              ),
          ],
        );
      }
      return workoutId;
    });
  });

  @override
  Future<String> startEmpty(String userId, {String name = 'Quick workout'}) =>
      _guard('start workout', () {
        return _db.transaction(() async {
          await _ensureNoneActive(userId);
          return _insertWorkout(userId, name: name);
        });
      });

  // ---------------------------------------------------------------------------
  // Exercises
  // ---------------------------------------------------------------------------

  @override
  Future<String> addExercise(
    String userId,
    String workoutId,
    String exerciseId, {
    required int restSeconds,
  }) => _guard('add exercise to workout', () {
    return _db.transaction(() async {
      await _ownEditable(userId, workoutId);
      final exercise =
          await (_db.select(_db.exercises)..where(
                (e) =>
                    e.id.equals(exerciseId) &
                    e.deletedAt.isNull() &
                    (e.ownerId.isNull() | e.ownerId.equals(userId)),
              ))
              .getSingleOrNull();
      if (exercise == null) {
        throw const ValidationFailure('This exercise is no longer in your library.');
      }
      final we = _db.workoutExercises;
      final maxPosition = we.position.max();
      final last =
          await (_db.selectOnly(we)
                ..addColumns([maxPosition])
                ..where(we.workoutId.equals(workoutId) & we.deletedAt.isNull()))
              .map((r) => r.read(maxPosition))
              .getSingle();

      // Follow the last time this exercise was done, or 3 working sets.
      final previous = (await _previous(userId, {
        exerciseId,
      }, excludeWorkoutId: workoutId))[exerciseId];
      final types = previous == null || previous.sets.isEmpty
          ? List.filled(AppConstants.defaultPlanSets, SetType.working)
          : previous.sets.map((s) => s.setType).toList();

      final id = await _insertItem(
        userId,
        workoutId,
        exercise: exercise,
        position: (last ?? -1) + 1,
        restSeconds: restSeconds,
        sets: [for (final t in types) (type: t, targetReps: null, targetWeightKg: null)],
      );
      await _touch(userId, workoutId, _clock.nowUtc());
      return id;
    });
  });

  Future<void> _tombstoneItem(String userId, String itemId, DateTime now) async {
    final sets = await (_db.select(
      _db.workoutSets,
    )..where((s) => s.workoutExerciseId.equals(itemId) & s.deletedAt.isNull())).get();
    for (final s in sets) {
      await (_db.update(_db.workoutSets)..where((x) => x.id.equals(s.id))).write(
        WorkoutSetsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
      await _enqueue(userId, SyncTables.workoutSets, s.id);
    }
    await (_db.update(_db.workoutExercises)..where((e) => e.id.equals(itemId))).write(
      WorkoutExercisesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
    await _enqueue(userId, SyncTables.workoutExercises, itemId);
  }

  @override
  Future<void> removeExercise(String userId, String workoutExerciseId) =>
      _guard('remove exercise from workout', () async {
        await _db.transaction(() async {
          final item = await _ownItem(userId, workoutExerciseId);
          final now = _clock.nowUtc();
          await _tombstoneItem(userId, item.id, now);
          await _touch(userId, item.workoutId, now);
        });
      });

  Future<void> _updateItem(String userId, String id, WorkoutExercisesCompanion changes) =>
      _guard('update workout exercise', () async {
        await _db.transaction(() async {
          final item = await _ownItem(userId, id);
          final now = _clock.nowUtc();
          await (_db.update(
            _db.workoutExercises,
          )..where((e) => e.id.equals(id))).write(changes.copyWith(updatedAt: Value(now)));
          await _enqueue(userId, SyncTables.workoutExercises, id);
          await _touch(userId, item.workoutId, now);
        });
      });

  @override
  Future<void> setSkipped(String userId, String workoutExerciseId, {required bool skipped}) =>
      _updateItem(userId, workoutExerciseId, WorkoutExercisesCompanion(isSkipped: Value(skipped)));

  @override
  Future<void> updateExerciseNotes(String userId, String workoutExerciseId, String? notes) {
    if ((notes?.trim().length ?? 0) > AppConstants.longTextMaxLength) {
      throw const ValidationFailure('Use at most ${AppConstants.longTextMaxLength} characters.');
    }
    return _updateItem(
      userId,
      workoutExerciseId,
      WorkoutExercisesCompanion(notes: Value(_clean(notes))),
    );
  }

  @override
  Future<void> moveExercise(String userId, String workoutExerciseId, int offset) =>
      _guard('reorder workout', () async {
        await _db.transaction(() async {
          final item = await _ownItem(userId, workoutExerciseId);
          final siblings =
              await (_db.select(_db.workoutExercises)
                    ..where((e) => e.workoutId.equals(item.workoutId) & e.deletedAt.isNull())
                    ..orderBy([
                      (e) => OrderingTerm.asc(e.position),
                      (e) => OrderingTerm.asc(e.createdAt),
                    ]))
                  .get();
          final from = siblings.indexWhere((s) => s.id == item.id);
          final to = (from + offset).clamp(0, siblings.length - 1);
          if (from == to) return;
          final ordered = [...siblings];
          ordered.insert(to, ordered.removeAt(from));
          final now = _clock.nowUtc();
          for (final (index, row) in ordered.indexed) {
            if (row.position == index) continue;
            await (_db.update(_db.workoutExercises)..where((e) => e.id.equals(row.id))).write(
              WorkoutExercisesCompanion(position: Value(index), updatedAt: Value(now)),
            );
            await _enqueue(userId, SyncTables.workoutExercises, row.id);
          }
          await _touch(userId, item.workoutId, now);
        });
      });

  // ---------------------------------------------------------------------------
  // Sets
  // ---------------------------------------------------------------------------

  @override
  Future<String> addSet(String userId, String workoutExerciseId) => _guard('add set', () {
    return _db.transaction(() async {
      final item = await _ownItem(userId, workoutExerciseId);
      final sets =
          await (_db.select(_db.workoutSets)
                ..where((s) => s.workoutExerciseId.equals(item.id) & s.deletedAt.isNull())
                ..orderBy([(s) => OrderingTerm.asc(s.position)]))
              .get();
      if (sets.length >= AppConstants.maxSetsPerExercise * 2) {
        throw const ValidationFailure('That is the most sets one exercise can have.');
      }
      final last = sets.lastOrNull;
      final id = await _insertSet(
        userId,
        item.id,
        position: (last?.position ?? -1) + 1,
        type: SetType.working,
        targetReps: last?.targetReps,
        targetWeightKg: last?.targetWeightKg,
      );
      await _touch(userId, item.workoutId, _clock.nowUtc());
      return id;
    });
  });

  @override
  Future<void> removeSet(String userId, String setId) => _guard('remove set', () async {
    await _db.transaction(() async {
      final set = await _ownSet(userId, setId);
      final now = _clock.nowUtc();
      await (_db.update(_db.workoutSets)..where((s) => s.id.equals(setId))).write(
        WorkoutSetsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
      await _enqueue(userId, SyncTables.workoutSets, setId);
      final item = await _ownItem(userId, set.workoutExerciseId);
      await _touch(userId, item.workoutId, now);
    });
  });

  Future<void> _writeSet(String userId, String setId, WorkoutSetsCompanion changes) =>
      _guard('save set', () async {
        await _db.transaction(() async {
          await _ownSet(userId, setId);
          await (_db.update(_db.workoutSets)..where((s) => s.id.equals(setId))).write(
            changes.copyWith(updatedAt: Value(_clock.nowUtc())),
          );
          await _enqueue(userId, SyncTables.workoutSets, setId);
        });
      });

  @override
  Future<void> toggleSetType(String userId, String setId) => _guard('change set type', () async {
    final set = await _ownSet(userId, setId);
    final next = set.setType == 'warmup' ? SetType.working : SetType.warmup;
    await _writeSet(userId, setId, WorkoutSetsCompanion(setType: Value(next.dbValue)));
  });

  static void _validateValues(double? weightKg, int? reps) {
    if (weightKg != null &&
        (weightKg.isNaN || weightKg < 0 || weightKg > AppConstants.maxWeightKg)) {
      throw const ValidationFailure(
        'Weight must be between 0 and ${AppConstants.maxWeightKg ~/ 1} kg.',
      );
    }
    if (reps != null && (reps < 0 || reps > AppConstants.maxReps)) {
      throw const ValidationFailure('Reps must be between 0 and ${AppConstants.maxReps}.');
    }
  }

  @override
  Future<void> updateSetValues(String userId, String setId, {double? weightKg, int? reps}) {
    _validateValues(weightKg, reps);
    return _writeSet(
      userId,
      setId,
      WorkoutSetsCompanion(
        weightKg: Value(weightKg == null ? null : WeightConverter.roundStored(weightKg)),
        reps: Value(reps),
      ),
    );
  }

  @override
  Future<void> completeSet(String userId, String setId, {double? weightKg, required int reps}) {
    _validateValues(weightKg, reps);
    return _guard('complete set', () async {
      final set = await _ownSet(userId, setId);
      final item = await _ownItem(userId, set.workoutExerciseId);
      final weight = item.usesExternalWeightSnapshot && weightKg != null
          ? WeightConverter.roundStored(weightKg)
          : null;
      await _writeSet(
        userId,
        setId,
        WorkoutSetsCompanion(
          weightKg: Value(weight),
          reps: Value(reps),
          isCompleted: const Value(true),
          completedAt: Value(_clock.nowUtc()),
        ),
      );
    });
  }

  @override
  Future<void> uncompleteSet(String userId, String setId) => _writeSet(
    userId,
    setId,
    const WorkoutSetsCompanion(isCompleted: Value(false), completedAt: Value(null)),
  );

  // ---------------------------------------------------------------------------
  // Workout
  // ---------------------------------------------------------------------------

  Future<void> _updateWorkout(String userId, String workoutId, WorkoutsCompanion changes) =>
      _guard('update workout', () async {
        await _db.transaction(() async {
          await _ownEditable(userId, workoutId);
          await (_db.update(_db.workouts)..where((w) => w.id.equals(workoutId))).write(
            changes.copyWith(updatedAt: Value(_clock.nowUtc())),
          );
          await _enqueue(userId, SyncTables.workouts, workoutId);
        });
      });

  @override
  Future<void> updateWorkoutNotes(String userId, String workoutId, String? notes) {
    if ((notes?.trim().length ?? 0) > AppConstants.longTextMaxLength) {
      throw const ValidationFailure('Use at most ${AppConstants.longTextMaxLength} characters.');
    }
    return _updateWorkout(userId, workoutId, WorkoutsCompanion(notes: Value(_clean(notes))));
  }

  Future<void> _end(String userId, String workoutId, WorkoutStatus status) =>
      _guard('end workout', () async {
        await _db.transaction(() async {
          final w = await _ownActive(userId, workoutId);
          final now = _clock.nowUtc();
          // ended_at must not be before started_at (server CHECK).
          final ended = now.isBefore(w.startedAt) ? w.startedAt : now;
          await (_db.update(_db.workouts)..where((x) => x.id.equals(workoutId))).write(
            WorkoutsCompanion(
              status: Value(status.dbValue),
              endedAt: Value(ended),
              updatedAt: Value(now),
            ),
          );
          await _enqueue(userId, SyncTables.workouts, workoutId);
        });
      });

  @override
  Future<void> finish(String userId, String workoutId) =>
      _end(userId, workoutId, WorkoutStatus.completed);

  @override
  Future<void> abandon(String userId, String workoutId) =>
      _end(userId, workoutId, WorkoutStatus.abandoned);

  // ---------------------------------------------------------------------------
  // History
  // ---------------------------------------------------------------------------

  @override
  Stream<List<HistoryWorkout>> watchHistory(String userId) => watchQuery(
    _db,
    [_db.workouts, _db.workoutExercises, _db.workoutSets],
    () => _guard('load history', () async {
      final workouts =
          await (_db.select(_db.workouts)
                ..where(
                  (w) =>
                      w.userId.equals(userId) &
                      w.deletedAt.isNull() &
                      w.status.isIn(const ['completed', 'abandoned']),
                )
                ..orderBy([(w) => OrderingTerm.desc(w.endedAt)]))
              .get();
      final sets = await _finishedSets(userId, statuses: const ['completed', 'abandoned']);
      final byWorkout = <String, List<SetRecord>>{};
      for (final s in sets) {
        byWorkout.putIfAbsent(s.workoutId, () => []).add(s);
      }
      final exerciseCounts = await _exerciseCountsByWorkout(userId);
      return [
        for (final w in workouts)
          HistoryWorkout.of(
            _workout(w),
            exerciseCount: exerciseCounts[w.id] ?? 0,
            sets: byWorkout[w.id] ?? const [],
          ),
      ];
    }),
  );

  Future<Map<String, int>> _exerciseCountsByWorkout(String userId) async {
    final we = _db.workoutExercises;
    final count = we.id.count();
    final rows =
        await (_db.selectOnly(we)
              ..addColumns([we.workoutId, count])
              ..where(we.userId.equals(userId) & we.deletedAt.isNull() & we.isSkipped.equals(false))
              ..groupBy([we.workoutId]))
            .get();
    return {for (final r in rows) r.read(we.workoutId)!: r.read(count) ?? 0};
  }

  @override
  Stream<List<SetRecord>> watchSetRecords(String userId) => watchQuery(_db, [
    _db.workouts,
    _db.workoutExercises,
    _db.workoutSets,
  ], () => _guard('load statistics', () => _finishedSets(userId, statuses: const ['completed'])));

  /// Sets of non-deleted exercises in non-deleted workouts with [statuses].
  Future<List<SetRecord>> _finishedSets(String userId, {required List<String> statuses}) async {
    final w = _db.workouts;
    final we = _db.workoutExercises;
    final ws = _db.workoutSets;
    final rows =
        await (_db.select(ws).join([
                innerJoin(we, we.id.equalsExp(ws.workoutExerciseId)),
                innerJoin(w, w.id.equalsExp(we.workoutId)),
              ])
              ..where(
                w.userId.equals(userId) &
                    w.status.isIn(statuses) &
                    w.deletedAt.isNull() &
                    we.deletedAt.isNull() &
                    ws.deletedAt.isNull(),
              )
              ..orderBy([
                OrderingTerm.asc(w.endedAt),
                OrderingTerm.asc(we.position),
                OrderingTerm.asc(ws.position),
              ]))
            .get();
    return rows.map((r) {
      final set = r.readTable(ws);
      final item = r.readTable(we);
      final workout = r.readTable(w);
      return SetRecord(
        workoutId: workout.id,
        workoutEndedAt: workout.endedAt ?? workout.startedAt,
        exerciseId: item.exerciseId,
        exerciseName: item.exerciseNameSnapshot,
        weighted: item.usesExternalWeightSnapshot,
        isWarmup: set.setType == SetType.warmup.dbValue,
        isCompleted: set.isCompleted,
        weightKg: set.weightKg,
        reps: set.reps,
      );
    }).toList();
  }

  @override
  Future<void> updateWorkoutDetails(
    String userId,
    String workoutId, {
    required String name,
    required DateTime startedAt,
    required DateTime endedAt,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const ValidationFailure('Enter a workout name.');
    if (trimmed.length > AppConstants.nameMaxLength) {
      throw const ValidationFailure('Use at most ${AppConstants.nameMaxLength} characters.');
    }
    final start = startedAt.toUtc();
    final end = endedAt.toUtc();
    if (end.isBefore(start)) {
      throw const ValidationFailure('The end time must be after the start time.');
    }
    if (end.isAfter(_clock.nowUtc().add(const Duration(minutes: 1)))) {
      throw const ValidationFailure("The end time can't be in the future.");
    }
    if (end.difference(start) > const Duration(hours: 24)) {
      throw const ValidationFailure('A workout can last at most 24 hours.');
    }
    return _guard('update workout', () async {
      await _db.transaction(() async {
        final w = await _ownEditable(userId, workoutId);
        if (w.status != WorkoutStatus.completed.dbValue) {
          throw const ValidationFailure('Only finished workouts can have their times changed.');
        }
        await (_db.update(_db.workouts)..where((x) => x.id.equals(workoutId))).write(
          WorkoutsCompanion(
            name: Value(trimmed),
            startedAt: Value(start),
            endedAt: Value(end),
            updatedAt: Value(_clock.nowUtc()),
          ),
        );
        await _enqueue(userId, SyncTables.workouts, workoutId);
      });
    });
  }

  @override
  Future<void> deleteWorkout(String userId, String workoutId) => _guard('delete workout', () async {
    await _db.transaction(() async {
      final w =
          await (_db.select(_db.workouts)..where(
                (x) => x.id.equals(workoutId) & x.userId.equals(userId) & x.deletedAt.isNull(),
              ))
              .getSingleOrNull();
      if (w == null) throw _workoutGone;
      if (w.status == WorkoutStatus.inProgress.dbValue) {
        throw const ValidationFailure('Finish or discard the workout first.');
      }
      final now = _clock.nowUtc();
      final items = await (_db.select(
        _db.workoutExercises,
      )..where((e) => e.workoutId.equals(workoutId) & e.deletedAt.isNull())).get();
      for (final item in items) {
        await _tombstoneItem(userId, item.id, now);
      }
      await (_db.update(_db.workouts)..where((x) => x.id.equals(workoutId))).write(
        WorkoutsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
      await _enqueue(userId, SyncTables.workouts, workoutId);
    });
  });
}
