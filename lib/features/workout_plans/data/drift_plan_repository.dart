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
import '../../exercises/data/drift_exercise_repository.dart';
import '../domain/plan_repository.dart';
import '../domain/plan_validators.dart';
import '../domain/workout_plan.dart';
import 'plan_tombstones.dart';

/// Workout plans over the local database. Every change commits together with
/// its outbox entries; the sync engine (Phase 6) uploads them.
class DriftPlanRepository implements PlanRepository {
  DriftPlanRepository({
    required this._db,
    required this._outbox,
    required this._clock,
    required this._ids,
    required this._logger,
  }) : _tombstones = PlanTombstones(_db, _outbox);

  final AppDatabase _db;
  final Outbox _outbox;
  final Clock _clock;
  final IdGenerator _ids;
  final AppLogger _logger;
  final PlanTombstones _tombstones;

  static const _planGone = ValidationFailure('This plan no longer exists.');
  static const _dayGone = ValidationFailure('This day no longer exists.');
  static const _restDay = ValidationFailure(
    'This is a rest day. Turn off "Rest day" to add exercises.',
  );
  static const _exerciseGone = ValidationFailure('This exercise is no longer in the plan.');

  Future<T> _guard<T>(String operation, Future<T> Function() body) =>
      guardStorage(_logger, operation, body);

  Future<void> _enqueue(String userId, String table, String id) =>
      _outbox.enqueue(userId: userId, table: table, recordId: id);

  static String? _clean(String? text) {
    final t = text?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  static void _check(String? error) {
    if (error != null) throw ValidationFailure(error);
  }

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  @override
  Stream<List<WorkoutPlan>> watchPlans(String userId) => watchQuery(
    _db,
    [_db.workoutPlans, _db.planDays, _db.planExercises],
    () => _guard('load plans', () async {
      final plans =
          await (_db.select(_db.workoutPlans)
                ..where((p) => p.userId.equals(userId) & p.deletedAt.isNull())
                ..orderBy([
                  (p) => OrderingTerm.desc(p.isActive),
                  (p) => OrderingTerm(expression: p.name.collate(Collate.noCase)),
                ]))
              .get();
      final counts = await _exerciseCounts(userId);
      final days = await _dayCounts(userId);
      return [for (final p in plans) _planToDomain(p, counts[p.id] ?? 0, days[p.id] ?? 0)];
    }),
  );

  Future<Map<String, int>> _exerciseCounts(String userId) async {
    final pe = _db.planExercises;
    final count = pe.id.count();
    final rows =
        await (_db.selectOnly(pe)
              ..addColumns([pe.planId, count])
              ..where(pe.userId.equals(userId) & pe.deletedAt.isNull())
              ..groupBy([pe.planId]))
            .get();
    return {for (final r in rows) r.read(pe.planId)!: r.read(count) ?? 0};
  }

  Future<Map<String, int>> _dayCounts(String userId) async {
    final d = _db.planDays;
    final count = d.id.count();
    final rows =
        await (_db.selectOnly(d)
              ..addColumns([d.planId, count])
              ..where(d.userId.equals(userId) & d.deletedAt.isNull())
              ..groupBy([d.planId]))
            .get();
    return {for (final r in rows) r.read(d.planId)!: r.read(count) ?? 0};
  }

  static WorkoutPlan _planToDomain(WorkoutPlanRow row, int exerciseCount, int dayCount) =>
      WorkoutPlan(
        id: row.id,
        name: row.name,
        description: row.description,
        isActive: row.isActive,
        exerciseCount: exerciseCount,
        dayCount: dayCount,
        updatedAt: row.updatedAt,
      );

  @override
  Stream<PlanDetail?> watchPlan(String userId, String planId) => watchQuery(_db, [
    _db.workoutPlans,
    _db.planDays,
    _db.planExercises,
    _db.planExerciseSets,
    _db.exercises,
  ], () => _guard('load plan', () => _loadPlan(userId, planId)));

  @override
  Stream<List<PlanDetail>> watchActivePlanDetails(String userId) => watchQuery(
    _db,
    [_db.workoutPlans, _db.planDays, _db.planExercises, _db.planExerciseSets, _db.exercises],
    () => _guard('load plans', () async {
      final plans =
          await (_db.select(_db.workoutPlans)..where(
                (p) => p.userId.equals(userId) & p.deletedAt.isNull() & p.isActive.equals(true),
              ))
              .get();
      return [for (final p in plans) ?await _loadPlan(userId, p.id)];
    }),
  );

  Future<PlanDetail?> _loadPlan(String userId, String planId) async {
    final plan = await _findPlan(userId, planId);
    if (plan == null) return null;

    final pe = _db.planExercises;
    final ex = _db.exercises;
    final rows =
        await (_db.select(pe).join([innerJoin(ex, ex.id.equalsExp(pe.exerciseId))])
              ..where(pe.planId.equals(planId) & pe.deletedAt.isNull())
              ..orderBy([OrderingTerm.asc(pe.position), OrderingTerm.asc(pe.createdAt)]))
            .get();
    final items = [for (final r in rows) (item: r.readTable(pe), exercise: r.readTable(ex))];

    final setsByParent = <String, List<PlanSetTemplate>>{};
    if (items.isNotEmpty) {
      final sets =
          await (_db.select(_db.planExerciseSets)
                ..where(
                  (s) => s.planExerciseId.isIn(items.map((i) => i.item.id)) & s.deletedAt.isNull(),
                )
                ..orderBy([
                  (s) => OrderingTerm.asc(s.position),
                  (s) => OrderingTerm.asc(s.createdAt),
                ]))
              .get();
      for (final s in sets) {
        setsByParent.putIfAbsent(s.planExerciseId, () => []).add(_setToDomain(s));
      }
    }

    final dayRows = await _liveDays(planId);
    final byDay = <String, List<PlanExerciseItem>>{};
    for (final i in items) {
      byDay
          .putIfAbsent(i.item.planDayId, () => [])
          .add(
            PlanExerciseItem(
              id: i.item.id,
              planId: i.item.planId,
              dayId: i.item.planDayId,
              exercise: DriftExerciseRepository.toDomain(i.exercise),
              position: i.item.position,
              restSeconds: i.item.restSeconds,
              notes: i.item.notes,
              sets: setsByParent[i.item.id] ?? const [],
            ),
          );
    }

    return PlanDetail(
      plan: _planToDomain(plan, items.length, dayRows.length),
      days: [
        for (final (index, d) in dayRows.indexed)
          PlanDay(
            id: d.id,
            planId: d.planId,
            name: d.name,
            // Shown position, so "Day N" is always 1..n even if stored
            // positions have gaps.
            position: index,
            isRestDay: d.isRestDay,
            notes: d.notes,
            exercises: byDay[d.id] ?? const [],
          ),
      ],
    );
  }

  static PlanSetTemplate _setToDomain(PlanExerciseSetRow row) => PlanSetTemplate(
    id: row.id,
    setType: SetType.fromDb(row.setType),
    targetReps: row.targetReps,
    targetWeightKg: row.targetWeightKg,
  );

  Future<List<PlanDayRow>> _liveDays(String planId) =>
      (_db.select(_db.planDays)
            ..where((d) => d.planId.equals(planId) & d.deletedAt.isNull())
            ..orderBy([(d) => OrderingTerm.asc(d.position), (d) => OrderingTerm.asc(d.createdAt)]))
          .get();

  Future<PlanDayRow> _ownDay(String userId, String dayId) async {
    final row =
        await (_db.select(_db.planDays)
              ..where((d) => d.id.equals(dayId) & d.userId.equals(userId) & d.deletedAt.isNull()))
            .getSingleOrNull();
    if (row == null) throw _dayGone;
    await _ownPlan(userId, row.planId);
    return row;
  }

  Future<WorkoutPlanRow?> _findPlan(String userId, String planId) =>
      (_db.select(_db.workoutPlans)
            ..where((p) => p.id.equals(planId) & p.userId.equals(userId) & p.deletedAt.isNull()))
          .getSingleOrNull();

  Future<WorkoutPlanRow> _ownPlan(String userId, String planId) async =>
      await _findPlan(userId, planId) ?? (throw _planGone);

  Future<PlanExerciseRow> _ownPlanExercise(String userId, String planExerciseId) async {
    final row =
        await (_db.select(_db.planExercises)..where(
              (p) => p.id.equals(planExerciseId) & p.userId.equals(userId) & p.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (row == null) throw _exerciseGone;
    await _ownPlan(userId, row.planId);
    return row;
  }

  // ---------------------------------------------------------------------------
  // Plans
  // ---------------------------------------------------------------------------

  @override
  Future<String> createPlan(String userId, {required String name, String? description}) {
    _check(PlanValidators.name(name) ?? PlanValidators.longText(description));
    return _guard('create plan', () async {
      final id = _ids.newId();
      final now = _clock.nowUtc();
      await _db.transaction(() async {
        await _db
            .into(_db.workoutPlans)
            .insert(
              WorkoutPlansCompanion.insert(
                id: id,
                userId: userId,
                name: name.trim(),
                description: Value(_clean(description)),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _enqueue(userId, SyncTables.workoutPlans, id);
        // Every plan starts with one day, so exercises can be added at once.
        final dayId = _ids.newId();
        await _db
            .into(_db.planDays)
            .insert(
              PlanDaysCompanion.insert(
                id: dayId,
                userId: userId,
                planId: id,
                name: 'Day 1',
                position: 0,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _enqueue(userId, SyncTables.planDays, dayId);
      });
      return id;
    });
  }

  @override
  Future<void> updatePlanDetails(
    String userId,
    String planId, {
    required String name,
    String? description,
  }) {
    _check(PlanValidators.name(name) ?? PlanValidators.longText(description));
    return _updatePlan(
      userId,
      planId,
      WorkoutPlansCompanion(name: Value(name.trim()), description: Value(_clean(description))),
    );
  }

  @override
  Future<void> setActive(String userId, String planId, {required bool active}) =>
      _updatePlan(userId, planId, WorkoutPlansCompanion(isActive: Value(active)));

  Future<void> _updatePlan(String userId, String planId, WorkoutPlansCompanion changes) =>
      _guard('update plan', () async {
        await _db.transaction(() async {
          await _ownPlan(userId, planId);
          await (_db.update(_db.workoutPlans)..where((p) => p.id.equals(planId))).write(
            changes.copyWith(updatedAt: Value(_clock.nowUtc())),
          );
          await _enqueue(userId, SyncTables.workoutPlans, planId);
        });
      });

  @override
  Future<void> deletePlan(String userId, String planId) => _guard('delete plan', () async {
    await _db.transaction(() async {
      await _ownPlan(userId, planId);
      await _tombstones.plan(userId, planId, _clock.nowUtc());
    });
  });

  /// "Push Day" -> "Push Day (copy)", kept within the name limit.
  static String copyName(String name) {
    const suffix = ' (copy)';
    final room = AppConstants.nameMaxLength - suffix.length;
    final base = name.length > room ? name.substring(0, room).trimRight() : name;
    return '$base$suffix';
  }

  @override
  Future<String> duplicatePlan(String userId, String planId) => _guard('duplicate plan', () async {
    return _db.transaction(() async {
      final source = await _loadPlan(userId, planId) ?? (throw _planGone);
      final original = await _ownPlan(userId, planId);
      final now = _clock.nowUtc();
      final newPlanId = _ids.newId();

      await _db
          .into(_db.workoutPlans)
          .insert(
            WorkoutPlansCompanion.insert(
              id: newPlanId,
              userId: userId,
              name: copyName(original.name),
              description: Value(original.description),
              isActive: Value(original.isActive),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _enqueue(userId, SyncTables.workoutPlans, newPlanId);

      for (final day in source.days) {
        await _copyDay(userId, newPlanId, day, name: day.name, position: day.position, now: now);
      }
      return newPlanId;
    });
  });

  /// Inserts a copy of [day] (exercises and sets, new IDs) into [planId].
  Future<String> _copyDay(
    String userId,
    String planId,
    PlanDay day, {
    required String name,
    required int position,
    required DateTime now,
  }) async {
    final dayId = _ids.newId();
    await _db
        .into(_db.planDays)
        .insert(
          PlanDaysCompanion.insert(
            id: dayId,
            userId: userId,
            planId: planId,
            name: name,
            position: position,
            isRestDay: Value(day.isRestDay),
            notes: Value(day.notes),
            createdAt: now,
            updatedAt: now,
          ),
        );
    await _enqueue(userId, SyncTables.planDays, dayId);
    for (final (index, item) in day.exercises.indexed) {
      final newItemId = _ids.newId();
      await _db
          .into(_db.planExercises)
          .insert(
            PlanExercisesCompanion.insert(
              id: newItemId,
              userId: userId,
              planId: planId,
              planDayId: dayId,
              exerciseId: item.exercise.id,
              position: index,
              restSeconds: Value(item.restSeconds),
              notes: Value(item.notes),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _enqueue(userId, SyncTables.planExercises, newItemId);
      await _insertSets(userId, newItemId, item.sets.map((s) => s.asNew()).toList(), now);
    }
    return dayId;
  }

  // ---------------------------------------------------------------------------
  // Days
  // ---------------------------------------------------------------------------

  @override
  Future<String> addDay(String userId, String planId, {String? name, bool isRestDay = false}) {
    if (name != null) _check(PlanValidators.dayName(name));
    return _guard('add day', () async {
      return _db.transaction(() async {
        await _ownPlan(userId, planId);
        final days = await _liveDays(planId);
        final now = _clock.nowUtc();
        final id = _ids.newId();
        final position = days.isEmpty ? 0 : days.last.position + 1;
        await _db
            .into(_db.planDays)
            .insert(
              PlanDaysCompanion.insert(
                id: id,
                userId: userId,
                planId: planId,
                name: name?.trim() ?? 'Day ${days.length + 1}',
                position: position,
                isRestDay: Value(isRestDay),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _enqueue(userId, SyncTables.planDays, id);
        await _touchPlan(userId, planId, now);
        return id;
      });
    });
  }

  @override
  Future<void> updateDay(
    String userId,
    String dayId, {
    required String name,
    String? notes,
    required bool isRestDay,
  }) {
    _check(PlanValidators.dayName(name) ?? PlanValidators.longText(notes));
    return _guard('update day', () async {
      await _db.transaction(() async {
        final row = await _ownDay(userId, dayId);
        final now = _clock.nowUtc();
        if (isRestDay && !row.isRestDay) {
          await _tombstones.dayExercises(userId, dayId, now);
        }
        await (_db.update(_db.planDays)..where((d) => d.id.equals(dayId))).write(
          PlanDaysCompanion(
            name: Value(name.trim()),
            notes: Value(_clean(notes)),
            isRestDay: Value(isRestDay),
            updatedAt: Value(now),
          ),
        );
        await _enqueue(userId, SyncTables.planDays, dayId);
        await _touchPlan(userId, row.planId, now);
      });
    });
  }

  @override
  Future<void> deleteDay(String userId, String dayId) => _guard('delete day', () async {
    await _db.transaction(() async {
      final row = await _ownDay(userId, dayId);
      final now = _clock.nowUtc();
      await _tombstones.day(userId, dayId, now);
      await _renumberDays(userId, row.planId, now);
      await _touchPlan(userId, row.planId, now);
    });
  });

  /// Positions 0..n-1 in the current order.
  Future<void> _renumberDays(String userId, String planId, DateTime now) async {
    for (final (index, d) in (await _liveDays(planId)).indexed) {
      await _moveDay(userId, d, index, now);
    }
  }

  static final _numberedName = RegExp(r'^Day \d+$');

  /// Puts [day] at [index]. A day still called "Day N" is renamed to match
  /// its new place. Returns whether anything changed.
  Future<bool> _moveDay(String userId, PlanDayRow day, int index, DateTime now) async {
    final rename = _numberedName.hasMatch(day.name) && day.name != 'Day ${index + 1}';
    if (day.position == index && !rename) return false;
    await (_db.update(_db.planDays)..where((x) => x.id.equals(day.id))).write(
      PlanDaysCompanion(
        position: Value(index),
        name: rename ? Value('Day ${index + 1}') : const Value.absent(),
        updatedAt: Value(now),
      ),
    );
    await _enqueue(userId, SyncTables.planDays, day.id);
    return true;
  }

  @override
  Future<String> duplicateDay(String userId, String dayId) => _guard('duplicate day', () async {
    return _db.transaction(() async {
      final row = await _ownDay(userId, dayId);
      final plan = await _loadPlan(userId, row.planId) ?? (throw _planGone);
      final day = plan.day(dayId) ?? (throw _dayGone);
      final days = await _liveDays(row.planId);
      final now = _clock.nowUtc();
      final id = await _copyDay(
        userId,
        row.planId,
        day,
        name: copyName(day.name),
        position: days.last.position + 1,
        now: now,
      );
      await _touchPlan(userId, row.planId, now);
      return id;
    });
  });

  @override
  Future<void> reorderDays(String userId, String planId, List<String> orderedIds) =>
      _guard('reorder days', () async {
        await _db.transaction(() async {
          await _ownPlan(userId, planId);
          final rows = await _liveDays(planId);
          final current = {for (final r in rows) r.id: r};
          _checkSameIds(orderedIds, current.keys);
          final now = _clock.nowUtc();
          var changed = false;
          for (final (index, id) in orderedIds.indexed) {
            if (await _moveDay(userId, current[id]!, index, now)) changed = true;
          }
          if (changed) await _touchPlan(userId, planId, now);
        });
      });

  static void _checkSameIds(List<String> orderedIds, Iterable<String> current) {
    final set = current.toSet();
    if (orderedIds.length != set.length ||
        orderedIds.toSet().length != orderedIds.length ||
        !orderedIds.every(set.contains)) {
      throw const ValidationFailure(
        'The plan changed while you were reordering. Please try again.',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Plan exercises
  // ---------------------------------------------------------------------------

  static List<PlanSetTemplate> defaultSets() => List.filled(
    AppConstants.defaultPlanSets,
    const PlanSetTemplate(targetReps: AppConstants.defaultPlanReps),
  );

  static List<PlanSetTemplate> _normalise(List<PlanSetTemplate> sets, {required bool weighted}) => [
    for (final s in sets)
      PlanSetTemplate(
        id: s.id,
        setType: s.setType,
        targetReps: s.targetReps,
        targetWeightKg: !weighted || s.targetWeightKg == null
            ? null
            : WeightConverter.roundStored(s.targetWeightKg!),
      ),
  ];

  Future<void> _insertSets(
    String userId,
    String planExerciseId,
    List<PlanSetTemplate> sets,
    DateTime now, {
    int firstPosition = 0,
  }) async {
    for (final (index, s) in sets.indexed) {
      final id = _ids.newId();
      await _db
          .into(_db.planExerciseSets)
          .insert(
            PlanExerciseSetsCompanion.insert(
              id: id,
              userId: userId,
              planExerciseId: planExerciseId,
              position: firstPosition + index,
              setType: Value(s.setType.dbValue),
              targetReps: Value(s.targetReps),
              targetWeightKg: Value(s.targetWeightKg),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _enqueue(userId, SyncTables.planExerciseSets, id);
    }
  }

  @override
  Future<String> addExercise(
    String userId,
    String dayId,
    String exerciseId, {
    required int restSeconds,
    List<PlanSetTemplate>? sets,
  }) {
    final template = sets ?? defaultSets();
    _check(PlanValidators.restSeconds(restSeconds) ?? PlanValidators.sets(template));
    return _guard('add exercise to plan', () async {
      return _db.transaction(() async {
        final day = await _ownDay(userId, dayId);
        if (day.isRestDay) throw _restDay;
        final planId = day.planId;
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

        final pe = _db.planExercises;
        final maxPosition = pe.position.max();
        final last =
            await (_db.selectOnly(pe)
                  ..addColumns([maxPosition])
                  ..where(pe.planDayId.equals(dayId) & pe.deletedAt.isNull()))
                .map((r) => r.read(maxPosition))
                .getSingle();

        final now = _clock.nowUtc();
        final id = _ids.newId();
        await _db
            .into(pe)
            .insert(
              PlanExercisesCompanion.insert(
                id: id,
                userId: userId,
                planId: planId,
                planDayId: dayId,
                exerciseId: exerciseId,
                position: (last ?? -1) + 1,
                restSeconds: Value(restSeconds),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _enqueue(userId, SyncTables.planExercises, id);
        await _insertSets(
          userId,
          id,
          _normalise(
            template.map((s) => s.asNew()).toList(),
            weighted: exercise.usesExternalWeight,
          ),
          now,
        );
        await _touchPlan(userId, planId, now);
        return id;
      });
    });
  }

  /// Marks the plan as changed (its "last edited" time and sync).
  Future<void> _touchPlan(String userId, String planId, DateTime now) async {
    await (_db.update(
      _db.workoutPlans,
    )..where((p) => p.id.equals(planId))).write(WorkoutPlansCompanion(updatedAt: Value(now)));
    await _enqueue(userId, SyncTables.workoutPlans, planId);
  }

  @override
  Future<void> removeExercise(String userId, String planExerciseId) =>
      _guard('remove exercise from plan', () async {
        await _db.transaction(() async {
          final row = await _ownPlanExercise(userId, planExerciseId);
          final now = _clock.nowUtc();
          await _tombstones.planExercise(userId, planExerciseId, now);
          await _touchPlan(userId, row.planId, now);
        });
      });

  @override
  Future<void> reorderExercises(String userId, String dayId, List<String> orderedIds) =>
      _guard('reorder plan', () async {
        await _db.transaction(() async {
          final day = await _ownDay(userId, dayId);
          final rows = await (_db.select(
            _db.planExercises,
          )..where((p) => p.planDayId.equals(dayId) & p.deletedAt.isNull())).get();
          final current = {for (final r in rows) r.id: r};
          _checkSameIds(orderedIds, current.keys);
          final now = _clock.nowUtc();
          var changed = false;
          for (final (index, id) in orderedIds.indexed) {
            if (current[id]!.position == index) continue;
            changed = true;
            await (_db.update(_db.planExercises)..where((p) => p.id.equals(id))).write(
              PlanExercisesCompanion(position: Value(index), updatedAt: Value(now)),
            );
            await _enqueue(userId, SyncTables.planExercises, id);
          }
          if (changed) await _touchPlan(userId, day.planId, now);
        });
      });

  @override
  Future<void> updatePlanExercise(
    String userId,
    String planExerciseId, {
    required int restSeconds,
    String? notes,
    required List<PlanSetTemplate> sets,
  }) {
    _check(
      PlanValidators.restSeconds(restSeconds) ??
          PlanValidators.longText(notes) ??
          PlanValidators.sets(sets),
    );
    return _guard('save plan exercise', () async {
      await _db.transaction(() async {
        final row = await _ownPlanExercise(userId, planExerciseId);
        final exercise = await (_db.select(
          _db.exercises,
        )..where((e) => e.id.equals(row.exerciseId))).getSingle();
        final wanted = _normalise(sets, weighted: exercise.usesExternalWeight);
        final now = _clock.nowUtc();
        var changed = false;

        final cleanNotes = _clean(notes);
        if (row.restSeconds != restSeconds || row.notes != cleanNotes) {
          changed = true;
          await (_db.update(_db.planExercises)..where((p) => p.id.equals(planExerciseId))).write(
            PlanExercisesCompanion(
              restSeconds: Value(restSeconds),
              notes: Value(cleanNotes),
              updatedAt: Value(now),
            ),
          );
          await _enqueue(userId, SyncTables.planExercises, planExerciseId);
        }

        final existing = {
          for (final s in await (_db.select(
            _db.planExerciseSets,
          )..where((s) => s.planExerciseId.equals(planExerciseId) & s.deletedAt.isNull())).get())
            s.id: s,
        };

        for (final (index, s) in wanted.indexed) {
          final id = s.id;
          if (id == null) {
            changed = true;
            await _insertSets(userId, planExerciseId, [s], now, firstPosition: index);
            continue;
          }
          final old = existing.remove(id);
          if (old == null) {
            throw const ValidationFailure('This set was removed elsewhere. Please reopen it.');
          }
          if (old.position == index &&
              old.setType == s.setType.dbValue &&
              old.targetReps == s.targetReps &&
              old.targetWeightKg == s.targetWeightKg) {
            continue;
          }
          changed = true;
          await (_db.update(_db.planExerciseSets)..where((x) => x.id.equals(id))).write(
            PlanExerciseSetsCompanion(
              position: Value(index),
              setType: Value(s.setType.dbValue),
              targetReps: Value(s.targetReps),
              targetWeightKg: Value(s.targetWeightKg),
              updatedAt: Value(now),
            ),
          );
          await _enqueue(userId, SyncTables.planExerciseSets, id);
        }

        for (final removed in existing.keys) {
          changed = true;
          await _tombstones.set(userId, removed, now);
        }

        if (changed) await _touchPlan(userId, row.planId, now);
      });
    });
  }
}
