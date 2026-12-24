import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/database/app_database.dart';
import 'package:gym_tracker/core/errors/app_failure.dart';
import 'package:gym_tracker/features/workout_plans/domain/workout_plan.dart';
import 'package:gym_tracker/features/workouts/domain/workout.dart';
import 'package:gym_tracker/features/workouts/domain/workout_repository.dart';
import 'package:gym_tracker/models/exercise_enums.dart';

import '../../helpers/repositories.dart';

const userA = 'user-a';
const userB = 'user-b';

void main() {
  late RepoHarness h;

  setUp(() => h = RepoHarness());
  tearDown(() => h.close());

  Future<WorkoutDetail> detail(String id, [String user = userA]) async =>
      (await h.workouts.watchWorkout(user, id).first)!;

  /// "Push Day": bench 1 warm-up + 2 × 8 @ 60 kg (rest 120, notes), pull-ups 3 × 10.
  Future<String> pushPlan() async {
    final planId = await h.plans.createPlan(userA, name: 'Push Day');
    final bench = await h.plans.addExercise(
      userA,
      await h.day(planId),
      SystemIds.benchPress,
      restSeconds: 120,
      sets: const [
        PlanSetTemplate(setType: SetType.warmup, targetReps: 10, targetWeightKg: 20),
        PlanSetTemplate(targetReps: 8, targetWeightKg: 60),
        PlanSetTemplate(targetReps: 8, targetWeightKg: 60),
      ],
    );
    await h.plans.updatePlanExercise(
      userA,
      bench,
      restSeconds: 120,
      notes: 'Pause on chest',
      sets: (await h.plans.watchPlan(userA, planId).first)!.exercises.first.sets,
    );
    await h.plans.addExercise(userA, await h.day(planId), SystemIds.pullUp, restSeconds: 90);
    return planId;
  }

  group('starting', () {
    test('from a plan copies a snapshot of exercises, sets and settings', () async {
      final planId = await pushPlan();
      final id = await h.workouts.startFromDay(userA, await h.day(planId));
      final d = await detail(id);

      expect(d.workout.name, 'Push Day · Day 1');
      expect(d.workout.planId, planId);
      expect(d.workout.status, WorkoutStatus.inProgress);
      expect(d.exercises.map((e) => e.name), ['Barbell Bench Press', 'Pull-Up']);
      final bench = d.exercises.first;
      expect(bench.restSeconds, 120);
      expect(bench.instructions, 'Pause on chest');
      expect(bench.usesExternalWeight, isTrue);
      expect(bench.sets.map((s) => (s.setType, s.targetReps, s.targetWeightKg)), [
        (SetType.warmup, 10, 20.0),
        (SetType.working, 8, 60.0),
        (SetType.working, 8, 60.0),
      ]);
      expect(
        bench.sets.every((s) => !s.isCompleted && s.weightKg == null && s.reps == null),
        isTrue,
      );
      expect(d.exercises.last.usesExternalWeight, isFalse);
      expect(await h.workouts.watchActive(userA).first, isNotNull);
    });

    test('the snapshot is independent of later plan and exercise changes', () async {
      final planId = await pushPlan();
      final id = await h.workouts.startFromDay(userA, await h.day(planId));
      final plan = (await h.plans.watchPlan(userA, planId).first)!;

      await h.plans.updatePlanDetails(userA, planId, name: 'Renamed');
      await h.plans.updatePlanExercise(
        userA,
        plan.exercises.first.id,
        restSeconds: 30,
        notes: 'Changed',
        sets: const [PlanSetTemplate(targetReps: 1, targetWeightKg: 200)],
      );
      await h.plans.removeExercise(userA, plan.exercises.last.id);
      await h.plans.deletePlan(userA, planId);

      final d = await detail(id);
      expect(d.workout.name, 'Push Day · Day 1');
      expect(d.exercises, hasLength(2));
      expect(d.exercises.first.restSeconds, 120);
      expect(d.exercises.first.instructions, 'Pause on chest');
      expect(d.exercises.first.sets, hasLength(3));
    });

    test('starts one day of the plan; rest days cannot be started', () async {
      final planId = await h.plans.createPlan(userA, name: 'PPL');
      final push = await h.day(planId);
      await h.plans.updateDay(userA, push, name: 'Push', isRestDay: false);
      await h.plans.addExercise(userA, push, SystemIds.benchPress, restSeconds: 90);
      final pull = await h.plans.addDay(userA, planId, name: 'Pull');
      await h.plans.addExercise(userA, pull, SystemIds.pullUp, restSeconds: 90);
      final rest = await h.plans.addDay(userA, planId, name: 'Rest', isRestDay: true);

      await expectLater(h.workouts.startFromDay(userA, rest), throwsA(isA<ValidationFailure>()));
      final id = await h.workouts.startFromDay(userA, pull);
      final d = await detail(id);
      expect(d.workout.name, 'PPL · Pull');
      expect((d.workout.planId, d.workout.planDayId), (planId, pull));
      expect(d.exercises.map((e) => e.name), ['Pull-Up']);
    });

    test('only one workout can be in progress', () async {
      final id = await h.workouts.startEmpty(userA);
      await expectLater(
        h.workouts.startEmpty(userA),
        throwsA(isA<WorkoutInProgressException>().having((e) => e.active.id, 'active', id)),
      );
      // Another user is unaffected.
      await h.workouts.startEmpty(userB);
      await h.workouts.finish(userA, id);
      await h.workouts.startEmpty(userA);
    });

    test('quick start creates an empty workout and queues it', () async {
      final id = await h.workouts.startEmpty(userA);
      final d = await detail(id);
      expect(d.workout.name, 'Quick workout');
      expect(d.workout.planId, isNull);
      expect(d.exercises, isEmpty);
      expect(await h.queued(), {'workouts:$id'});
    });
  });

  group('logging sets', () {
    test('complete, uncomplete, edit values; weights round to 3 decimals', () async {
      final id = await h.workouts.startFromDay(userA, await h.day(await pushPlan()));
      var set = (await detail(id)).exercises.first.sets[1];

      await h.workouts.updateSetValues(userA, set.id, weightKg: 61.23456, reps: 7);
      set = (await detail(id)).exercises.first.sets[1];
      expect((set.weightKg, set.reps, set.isCompleted), (61.235, 7, false));

      h.clock.advance(const Duration(minutes: 3));
      await h.workouts.completeSet(userA, set.id, weightKg: 62.5, reps: 8);
      set = (await detail(id)).exercises.first.sets[1];
      expect((set.weightKg, set.reps, set.isCompleted), (62.5, 8, true));
      expect(set.completedAt, h.clock.current);

      await h.workouts.uncompleteSet(userA, set.id);
      set = (await detail(id)).exercises.first.sets[1];
      expect((set.weightKg, set.reps, set.isCompleted, set.completedAt), (62.5, 8, false, null));
    });

    test('bodyweight sets never store a weight', () async {
      final id = await h.workouts.startFromDay(userA, await h.day(await pushPlan()));
      final set = (await detail(id)).exercises.last.sets.first;
      await h.workouts.completeSet(userA, set.id, weightKg: 10, reps: 12);
      final saved = (await detail(id)).exercises.last.sets.first;
      expect((saved.weightKg, saved.reps), (null, 12));
    });

    test('validation rejects impossible values', () async {
      final id = await h.workouts.startFromDay(userA, await h.day(await pushPlan()));
      final set = (await detail(id)).exercises.first.sets.first;
      expect(
        () => h.workouts.completeSet(userA, set.id, weightKg: -1, reps: 5),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => h.workouts.completeSet(userA, set.id, weightKg: 2000.1, reps: 5),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => h.workouts.completeSet(userA, set.id, reps: 1000),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('add, remove and retype sets', () async {
      final id = await h.workouts.startFromDay(userA, await h.day(await pushPlan()));
      final bench = (await detail(id)).exercises.first;
      final added = await h.workouts.addSet(userA, bench.id);
      var sets = (await detail(id)).exercises.first.sets;
      expect(sets, hasLength(4));
      expect(sets.last.id, added);
      expect((sets.last.targetReps, sets.last.targetWeightKg), (8, 60.0), reason: 'copies last');

      await h.workouts.removeSet(userA, sets.first.id);
      await h.workouts.toggleSetType(userA, sets[1].id);
      sets = (await detail(id)).exercises.first.sets;
      expect(sets.map((s) => s.setType), [SetType.warmup, SetType.working, SetType.working]);
    });
  });

  group('exercises in a workout', () {
    test('add mid-workout, skip, move, notes, remove', () async {
      final id = await h.workouts.startFromDay(userA, await h.day(await pushPlan()));
      final squat = await h.workouts.addExercise(userA, id, SystemIds.backSquat, restSeconds: 150);
      var d = await detail(id);
      expect(d.exercises.map((e) => e.name), ['Barbell Bench Press', 'Pull-Up', 'Back Squat']);
      expect(d.exercises.last.sets, hasLength(3));
      expect(d.exercises.last.restSeconds, 150);

      await h.workouts.moveExercise(userA, squat, -2);
      await h.workouts.setSkipped(userA, d.exercises[1].id, skipped: true);
      await h.workouts.updateExerciseNotes(userA, squat, '  Belt on  ');
      d = await detail(id);
      expect(d.exercises.map((e) => e.name), ['Back Squat', 'Barbell Bench Press', 'Pull-Up']);
      expect(d.exercises.map((e) => e.position), [0, 1, 2]);
      expect(d.exercises.last.isSkipped, isTrue);
      expect(d.exercises.first.notes, 'Belt on');

      await h.workouts.moveExercise(userA, squat, -1); // already first: no change
      await h.workouts.removeExercise(userA, squat);
      d = await detail(id);
      expect(d.exercises.map((e) => e.name), ['Barbell Bench Press', 'Pull-Up']);
    });

    test('a workout belongs to its user', () async {
      final id = await h.workouts.startFromDay(userA, await h.day(await pushPlan()));
      final set = (await detail(id)).exercises.first.sets.first;
      expect(await h.workouts.watchWorkout(userB, id).first, isNull);
      expect(
        () => h.workouts.completeSet(userB, set.id, reps: 1),
        throwsA(isA<ValidationFailure>()),
      );
      expect(() => h.workouts.finish(userB, id), throwsA(isA<ValidationFailure>()));
    });
  });

  group('finish and abandon', () {
    test('finish keeps unticked sets and records the end time', () async {
      final id = await h.workouts.startFromDay(userA, await h.day(await pushPlan()));
      final set = (await detail(id)).exercises.first.sets[1];
      await h.workouts.completeSet(userA, set.id, weightKg: 60, reps: 8);
      h.clock.advance(const Duration(minutes: 45));
      await h.workouts.finish(userA, id);

      final d = await detail(id);
      expect(d.workout.status, WorkoutStatus.completed);
      expect(d.workout.endedAt, h.clock.current);
      expect(d.workout.elapsed(h.clock.current), const Duration(minutes: 45));
      expect(d.exercises.expand((e) => e.sets), hasLength(6), reason: 'nothing deleted');
      expect(await h.workouts.watchActive(userA).first, isNull);
      // It can't be finished twice (editing it is allowed, see the history tests).
      expect(() => h.workouts.finish(userA, id), throwsA(isA<ValidationFailure>()));
    });

    test('abandon keeps the workout with status abandoned', () async {
      final id = await h.workouts.startEmpty(userA);
      await h.workouts.abandon(userA, id);
      final d = await detail(id);
      expect(d.workout.status, WorkoutStatus.abandoned);
      expect(d.workout.endedAt, isNotNull);
    });
  });

  group('previous performance', () {
    Future<String> logBench(List<(SetType, double, int)> done, {bool finish = true}) async {
      final id = await h.workouts.startEmpty(userA);
      final item = await h.workouts.addExercise(userA, id, SystemIds.benchPress, restSeconds: 90);
      var sets = (await detail(id)).exercises.single.sets;
      while (sets.length < done.length) {
        await h.workouts.addSet(userA, item);
        sets = (await detail(id)).exercises.single.sets;
      }
      for (final (i, (type, kg, reps)) in done.indexed) {
        if (sets[i].setType != type) await h.workouts.toggleSetType(userA, sets[i].id);
        await h.workouts.completeSet(userA, sets[i].id, weightKg: kg, reps: reps);
      }
      h.clock.advance(const Duration(hours: 1));
      if (finish) {
        await h.workouts.finish(userA, id);
      } else {
        await h.workouts.abandon(userA, id);
      }
      h.clock.advance(const Duration(days: 1));
      return id;
    }

    test('uses the most recent completed workout, ignoring abandoned and current', () async {
      await logBench([(SetType.working, 50, 10)]);
      await logBench([
        (SetType.warmup, 20, 10),
        (SetType.working, 60, 8),
        (SetType.working, 60, 6),
      ]);
      await logBench([(SetType.working, 100, 1)], finish: false); // abandoned

      final current = await h.workouts.startEmpty(userA);
      final prev = await h.workouts.watchPreviousPerformance(userA, {
        SystemIds.benchPress,
      }, excludeWorkoutId: current).first;
      final sets = prev[SystemIds.benchPress]!.sets;
      expect(sets.map((s) => (s.setType, s.weightKg, s.reps)), [
        (SetType.warmup, 20.0, 10),
        (SetType.working, 60.0, 8),
        (SetType.working, 60.0, 6),
      ]);

      // Adding the exercise follows the previous set structure (1 + 2).
      final item = await h.workouts.addExercise(
        userA,
        current,
        SystemIds.benchPress,
        restSeconds: 90,
      );
      final added = (await detail(current)).exercises.singleWhere((e) => e.id == item);
      expect(added.sets.map((s) => s.setType), [SetType.warmup, SetType.working, SetType.working]);
    });

    test('nothing for an exercise never completed', () async {
      final prev = await h.workouts.watchPreviousPerformance(userA, {SystemIds.plank}).first;
      expect(prev, isEmpty);
    });
  });

  test('a running workout is restored after the app is closed (database reopened)', () async {
    final dir = Directory.systemTemp.createTempSync('gym_restore');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/app.sqlite');

    final first = RepoHarness(database: AppDatabase(NativeDatabase(file)));
    final id = await first.workouts.startEmpty(userA);
    final we = await first.workouts.addExercise(userA, id, SystemIds.benchPress, restSeconds: 90);
    final setId =
        (await first.workouts.watchWorkout(userA, id).first)!.exercises.single.sets.first.id;
    await first.workouts.completeSet(userA, setId, weightKg: 70, reps: 5);
    await first.workouts.updateExerciseNotes(userA, we, 'Felt strong');
    await first.close();

    final second = RepoHarness(database: AppDatabase(NativeDatabase(file)));
    addTearDown(second.close);
    final active = await second.workouts.watchActive(userA).first;
    expect(active?.id, id);
    final d = (await second.workouts.watchWorkout(userA, id).first)!;
    expect(d.exercises.single.notes, 'Felt strong');
    final logged = d.exercises.single.sets.first;
    expect((logged.isCompleted, logged.weightKg, logged.reps), (true, 70.0, 5));
  });

  group('history', () {
    /// A finished quick workout: bench 60×8 and 60×10 ticked, one set left.
    Future<String> finishedBench({Duration length = const Duration(minutes: 40)}) async {
      final id = await h.workouts.startEmpty(userA);
      await h.workouts.addExercise(userA, id, SystemIds.benchPress, restSeconds: 90);
      final sets = (await detail(id)).exercises.single.sets;
      await h.workouts.completeSet(userA, sets[0].id, weightKg: 60, reps: 8);
      await h.workouts.completeSet(userA, sets[1].id, weightKg: 60, reps: 10);
      h.clock.advance(length);
      await h.workouts.finish(userA, id);
      return id;
    }

    test('lists finished workouts newest first with counts; abandoned ones are marked', () async {
      final first = await finishedBench();
      h.clock.advance(const Duration(days: 1));
      final discarded = await h.workouts.startEmpty(userA);
      await h.workouts.abandon(userA, discarded);
      h.clock.advance(const Duration(days: 1));
      final second = await finishedBench();
      await h.workouts.startEmpty(userA); // in progress: not in history

      final list = await h.workouts.watchHistory(userA).first;
      expect(list.map((x) => x.workout.id), [second, discarded, first]);
      final entry = list.last;
      expect(entry.exerciseCount, 1);
      expect(entry.completedSets, 2);
      expect(entry.volumeKg, 60 * 8 + 60 * 10);
      expect(entry.workout.planId, isNull, reason: 'quick workouts are in history too');
      expect(list[1].workout.status, WorkoutStatus.abandoned);
      expect(await h.workouts.watchHistory(userB).first, isEmpty);
    });

    test('statistics use completed workouts only', () async {
      await finishedBench();
      final discarded = await h.workouts.startEmpty(userA);
      final item = await h.workouts.addExercise(
        userA,
        discarded,
        SystemIds.benchPress,
        restSeconds: 90,
      );
      final set = (await detail(discarded)).exercises.single.sets.first;
      await h.workouts.completeSet(userA, set.id, weightKg: 200, reps: 1);
      await h.workouts.abandon(userA, discarded);
      expect(item, isNotEmpty);

      final records = await h.workouts.watchSetRecords(userA).first;
      expect(records, hasLength(3), reason: '3 sets of the completed workout');
      expect(records.where((r) => r.isCompleted).map((r) => r.weightKg), [60, 60]);
      expect(records.first.exerciseName, 'Barbell Bench Press');
    });

    test('a finished workout can be edited: sets, exercises, notes, name and times', () async {
      final id = await finishedBench();
      final d = await detail(id);
      final last = d.exercises.single.sets.last;
      await h.workouts.completeSet(userA, last.id, weightKg: 62.5, reps: 6);
      await h.workouts.addExercise(userA, id, SystemIds.pullUp, restSeconds: 60);
      await h.workouts.updateWorkoutNotes(userA, id, 'Felt strong');
      final start = DateTime.utc(2026, 12, 21, 17);
      await h.workouts.updateWorkoutDetails(
        userA,
        id,
        name: ' Monday push ',
        startedAt: start,
        endedAt: start.add(const Duration(minutes: 55)),
      );

      final after = await detail(id);
      expect(after.workout.status, WorkoutStatus.completed);
      expect(after.workout.name, 'Monday push');
      expect(after.workout.notes, 'Felt strong');
      expect(after.workout.elapsed(h.clock.current), const Duration(minutes: 55));
      expect(after.exercises.map((e) => e.name), ['Barbell Bench Press', 'Pull-Up']);
      expect(after.exercises.first.sets.last.weightKg, 62.5);
      expect(await h.queued(), contains('workouts:$id'));
    });

    test('time edits are validated', () async {
      final id = await finishedBench();
      final start = DateTime.utc(2026, 12, 21, 17);
      Future<void> edit(DateTime s, DateTime e, [String name = 'Push']) =>
          h.workouts.updateWorkoutDetails(userA, id, name: name, startedAt: s, endedAt: e);
      expect(
        () => edit(start, start.subtract(const Duration(minutes: 1))),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => edit(start, h.clock.current.add(const Duration(hours: 1))),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => edit(start, start.add(const Duration(hours: 25))),
        throwsA(isA<ValidationFailure>()),
      );
      expect(() => edit(start, start, '  '), throwsA(isA<ValidationFailure>()));
    });

    test('a discarded workout is read-only', () async {
      final id = await h.workouts.startEmpty(userA);
      await h.workouts.abandon(userA, id);
      expect(
        () => h.workouts.addExercise(userA, id, SystemIds.benchPress, restSeconds: 90),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => h.workouts.updateWorkoutNotes(userA, id, 'x'),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('delete is a soft delete of the workout and everything in it', () async {
      final id = await finishedBench();
      final itemId = (await detail(id)).exercises.single.id;
      await h.db.delete(h.db.syncOutbox).go();
      await h.workouts.deleteWorkout(userA, id);

      expect(await h.workouts.watchWorkout(userA, id).first, isNull);
      expect(await h.workouts.watchHistory(userA).first, isEmpty);
      expect(await h.workouts.watchSetRecords(userA).first, isEmpty);
      final row = await (h.db.select(h.db.workouts)..where((w) => w.id.equals(id))).getSingle();
      expect(row.deletedAt, isNotNull, reason: 'kept as a tombstone for sync');
      final queued = await h.queued();
      expect(queued, containsAll(['workouts:$id', 'workout_exercises:$itemId']));
      expect(queued.where((q) => q.startsWith('workout_sets:')), hasLength(3));
    });

    test('an in-progress workout cannot be deleted; others cannot delete yours', () async {
      final id = await h.workouts.startEmpty(userA);
      expect(() => h.workouts.deleteWorkout(userA, id), throwsA(isA<ValidationFailure>()));
      await h.workouts.finish(userA, id);
      expect(() => h.workouts.deleteWorkout(userB, id), throwsA(isA<ValidationFailure>()));
    });

    test('editing a past workout shows what was done before it, not after', () async {
      final older = await finishedBench();
      h.clock.advance(const Duration(days: 2));
      final newer = await finishedBench();
      final perf = await h.workouts.watchPreviousPerformance(userA, {
        SystemIds.benchPress,
      }, excludeWorkoutId: older).first;
      expect(perf, isEmpty, reason: 'nothing before the oldest workout');
      final forNewer = await h.workouts.watchPreviousPerformance(userA, {
        SystemIds.benchPress,
      }, excludeWorkoutId: newer).first;
      expect(forNewer[SystemIds.benchPress]!.sets.map((s) => s.reps), [8, 10]);
    });
  });
}
