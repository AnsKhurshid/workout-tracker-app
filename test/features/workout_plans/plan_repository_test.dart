import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/errors/app_failure.dart';
import 'package:gym_tracker/features/exercises/domain/exercise.dart';
import 'package:gym_tracker/features/workout_plans/data/drift_plan_repository.dart';
import 'package:gym_tracker/features/workout_plans/domain/workout_plan.dart';
import 'package:gym_tracker/models/exercise_enums.dart';

import '../../helpers/repositories.dart';

const userA = 'user-a';
const userB = 'user-b';

void main() {
  late RepoHarness h;

  setUp(() => h = RepoHarness());
  tearDown(() => h.close());

  Future<PlanDetail> detail(String planId, [String user = userA]) async =>
      (await h.plans.watchPlan(user, planId).first)!;

  group('plan CRUD', () {
    test('create, rename, deactivate; every change is queued', () async {
      final id = await h.plans.createPlan(userA, name: ' Push Day ', description: '  ');
      var plans = await h.plans.watchPlans(userA).first;
      expect(plans.single.name, 'Push Day');
      expect(plans.single.description, isNull);
      expect(plans.single.isActive, isTrue);
      expect(await h.queued(), {'workout_plans:$id'});

      await h.db.delete(h.db.syncOutbox).go();
      await h.plans.updatePlanDetails(userA, id, name: 'Push A', description: 'Chest focus');
      await h.plans.setActive(userA, id, active: false);
      plans = await h.plans.watchPlans(userA).first;
      expect(plans.single.name, 'Push A');
      expect(plans.single.description, 'Chest focus');
      expect(plans.single.isActive, isFalse);
      expect(await h.queued(), {'workout_plans:$id'});
    });

    test('list shows active plans first, then by name, with exercise counts', () async {
      final b = await h.plans.createPlan(userA, name: 'b plan');
      final a = await h.plans.createPlan(userA, name: 'A plan');
      final z = await h.plans.createPlan(userA, name: 'Z plan');
      await h.plans.setActive(userA, a, active: false);
      await h.plans.addExercise(userA, z, SystemIds.benchPress, restSeconds: 90);
      final plans = await h.plans.watchPlans(userA).first;
      expect(plans.map((p) => p.id), [b, z, a]);
      expect(plans[1].exerciseCount, 1);
    });

    test('plans are private to their owner', () async {
      final id = await h.plans.createPlan(userA, name: 'Mine');
      expect(await h.plans.watchPlans(userB).first, isEmpty);
      expect(await h.plans.watchPlan(userB, id).first, isNull);
      expect(() => h.plans.deletePlan(userB, id), throwsA(isA<ValidationFailure>()));
      expect(
        () => h.plans.addExercise(userB, id, SystemIds.benchPress, restSeconds: 60),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('delete is a soft delete of the plan and everything in it', () async {
      final id = await h.plans.createPlan(userA, name: 'Push');
      final pe = await h.plans.addExercise(userA, id, SystemIds.benchPress, restSeconds: 90);
      await h.plans.deletePlan(userA, id);

      expect(await h.plans.watchPlans(userA).first, isEmpty);
      expect(await h.plans.watchPlan(userA, id).first, isNull);
      final planRow = await h.db.select(h.db.workoutPlans).getSingle();
      expect(planRow.deletedAt, isNotNull);
      final peRow = await h.db.select(h.db.planExercises).getSingle();
      expect(peRow.deletedAt, isNotNull);
      final sets = await h.db.select(h.db.planExerciseSets).get();
      expect(sets.every((s) => s.deletedAt != null), isTrue);
      expect(await h.queued(), containsAll(['workout_plans:$id', 'plan_exercises:$pe']));
    });

    test('validation', () async {
      expect(() => h.plans.createPlan(userA, name: ''), throwsA(isA<ValidationFailure>()));
      expect(() => h.plans.createPlan(userA, name: 'x' * 101), throwsA(isA<ValidationFailure>()));
      expect(
        () => h.plans.createPlan(userA, name: 'ok', description: 'x' * 2001),
        throwsA(isA<ValidationFailure>()),
      );
      expect(await h.plans.watchPlans(userA).first, isEmpty);
    });
  });

  group('exercises in a plan', () {
    test('adding uses the default template and appends in order', () async {
      final id = await h.plans.createPlan(userA, name: 'Full body');
      await h.plans.addExercise(userA, id, SystemIds.backSquat, restSeconds: 120);
      await h.plans.addExercise(userA, id, SystemIds.benchPress, restSeconds: 90);
      // The same exercise may appear twice with its own settings.
      await h.plans.addExercise(
        userA,
        id,
        SystemIds.backSquat,
        restSeconds: 60,
        sets: const [PlanSetTemplate(setType: SetType.warmup, targetReps: 5, targetWeightKg: 40)],
      );

      final d = await detail(id);
      expect(d.exercises.map((e) => e.exercise.name), [
        'Back Squat',
        'Barbell Bench Press',
        'Back Squat',
      ]);
      expect(d.exercises.map((e) => e.position), [0, 1, 2]);
      expect(d.exercises[0].restSeconds, 120);
      expect(d.exercises[0].sets, hasLength(3));
      expect(
        d.exercises[0].sets.every((s) => s.targetReps == 10 && s.targetWeightKg == null),
        isTrue,
      );
      expect(d.exercises[2].sets.single.setType, SetType.warmup);
      expect(d.exercises[2].sets.single.targetWeightKg, 40);
    });

    test('bodyweight exercises never store a target weight', () async {
      final id = await h.plans.createPlan(userA, name: 'Core');
      final pe = await h.plans.addExercise(
        userA,
        id,
        SystemIds.plank,
        restSeconds: 60,
        sets: const [PlanSetTemplate(targetReps: 1, targetWeightKg: 20)],
      );
      expect((await detail(id)).exercises.single.sets.single.targetWeightKg, isNull);
      await h.plans.updatePlanExercise(
        userA,
        pe,
        restSeconds: 60,
        sets: const [PlanSetTemplate(targetReps: 2, targetWeightKg: 15)],
      );
      expect((await detail(id)).exercises.single.sets.single.targetWeightKg, isNull);
    });

    test('remove soft-deletes the item and its sets', () async {
      final id = await h.plans.createPlan(userA, name: 'Push');
      final pe = await h.plans.addExercise(userA, id, SystemIds.benchPress, restSeconds: 90);
      await h.plans.removeExercise(userA, pe);
      expect((await detail(id)).exercises, isEmpty);
      final sets = await h.db.select(h.db.planExerciseSets).get();
      expect(sets, hasLength(3));
      expect(sets.every((s) => s.deletedAt != null), isTrue);
    });

    test('reorder rewrites positions and queues only moved rows', () async {
      final id = await h.plans.createPlan(userA, name: 'Order');
      final a = await h.plans.addExercise(userA, id, SystemIds.backSquat, restSeconds: 90);
      final b = await h.plans.addExercise(userA, id, SystemIds.benchPress, restSeconds: 90);
      final c = await h.plans.addExercise(userA, id, SystemIds.pullUp, restSeconds: 90);
      await h.db.delete(h.db.syncOutbox).go();

      await h.plans.reorderExercises(userA, id, [a, c, b]);

      final d = await detail(id);
      expect(d.exercises.map((e) => e.id), [a, c, b]);
      expect(d.exercises.map((e) => e.position), [0, 1, 2]);
      expect(await h.queued(), {'plan_exercises:$b', 'plan_exercises:$c', 'workout_plans:$id'});
    });

    test('reorder with a stale list is rejected', () async {
      final id = await h.plans.createPlan(userA, name: 'Order');
      final a = await h.plans.addExercise(userA, id, SystemIds.backSquat, restSeconds: 90);
      await h.plans.addExercise(userA, id, SystemIds.benchPress, restSeconds: 90);
      expect(() => h.plans.reorderExercises(userA, id, [a]), throwsA(isA<ValidationFailure>()));
      expect(() => h.plans.reorderExercises(userA, id, [a, a]), throwsA(isA<ValidationFailure>()));
    });

    test('updatePlanExercise updates, inserts and deletes sets in one save', () async {
      final id = await h.plans.createPlan(userA, name: 'Push');
      final pe = await h.plans.addExercise(userA, id, SystemIds.benchPress, restSeconds: 90);
      final before = (await detail(id)).exercises.single.sets;

      h.clock.advance(const Duration(minutes: 1));
      await h.plans.updatePlanExercise(
        userA,
        pe,
        restSeconds: 150,
        notes: ' Pause at the bottom ',
        sets: [
          const PlanSetTemplate(setType: SetType.warmup, targetReps: 12, targetWeightKg: 20),
          before[0].copyWith(targetReps: () => 8, targetWeightKg: () => 60.12345),
          before[2], // unchanged; before[1] is removed
        ],
      );

      final item = (await detail(id)).exercises.single;
      expect(item.restSeconds, 150);
      expect(item.notes, 'Pause at the bottom');
      expect(item.sets.map((s) => s.setType), [SetType.warmup, SetType.working, SetType.working]);
      expect(item.sets[1].id, before[0].id);
      expect(item.sets[1].targetWeightKg, 60.123, reason: 'rounded to 3 decimals');
      expect(item.sets[2].id, before[2].id);
      expect(item.sets.map((s) => s.id), isNot(contains(before[1].id)));

      final removed = await (h.db.select(
        h.db.planExerciseSets,
      )..where((s) => s.id.equals(before[1].id!))).getSingle();
      expect(removed.deletedAt, isNotNull);
    });

    test('set template validation', () async {
      final id = await h.plans.createPlan(userA, name: 'Push');
      final pe = await h.plans.addExercise(userA, id, SystemIds.benchPress, restSeconds: 90);
      Future<void> save(List<PlanSetTemplate> sets, {int rest = 90}) =>
          h.plans.updatePlanExercise(userA, pe, restSeconds: rest, sets: sets);

      expect(() => save(const []), throwsA(isA<ValidationFailure>()));
      expect(() => save(const [PlanSetTemplate(targetReps: 0)]), throwsA(isA<ValidationFailure>()));
      expect(
        () => save(const [PlanSetTemplate(targetReps: 1000)]),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => save(const [PlanSetTemplate(targetWeightKg: -1)]),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => save(const [PlanSetTemplate(targetWeightKg: 2000.5)]),
        throwsA(isA<ValidationFailure>()),
      );
      expect(() => save(const [PlanSetTemplate()], rest: 3601), throwsA(isA<ValidationFailure>()));
      expect(
        () => save(List.filled(21, const PlanSetTemplate())),
        throwsA(isA<ValidationFailure>()),
      );
      // Reps may be left empty (no target).
      await save(const [PlanSetTemplate()]);
      expect((await detail(id)).exercises.single.sets.single.targetReps, isNull);
    });

    test('deleted or foreign custom exercises cannot be added', () async {
      final id = await h.plans.createPlan(userA, name: 'Push');
      final other = await h.exercises.createCustom(
        userB,
        const ExerciseDraft(name: 'B only', category: ExerciseCategory.other),
      );
      expect(
        () => h.plans.addExercise(userA, id, other, restSeconds: 90),
        throwsA(isA<ValidationFailure>()),
      );
      final mine = await h.exercises.createCustom(
        userA,
        const ExerciseDraft(name: 'Mine', category: ExerciseCategory.other),
      );
      await h.exercises.deleteCustom(userA, mine);
      expect(
        () => h.plans.addExercise(userA, id, mine, restSeconds: 90),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('duplicate', () {
    test('deep-copies with new IDs and the copy is independent', () async {
      final id = await h.plans.createPlan(userA, name: 'Push Day', description: 'Heavy');
      final pe = await h.plans.addExercise(userA, id, SystemIds.benchPress, restSeconds: 120);
      await h.plans.updatePlanExercise(
        userA,
        pe,
        restSeconds: 120,
        notes: 'Arch',
        sets: const [
          PlanSetTemplate(setType: SetType.warmup, targetReps: 10, targetWeightKg: 40),
          PlanSetTemplate(targetReps: 5, targetWeightKg: 100),
        ],
      );
      await h.plans.addExercise(userA, id, SystemIds.pullUp, restSeconds: 90);
      await h.db.delete(h.db.syncOutbox).go();

      final copyId = await h.plans.duplicatePlan(userA, id);
      final original = await detail(id);
      final copy = await detail(copyId);

      expect(copyId, isNot(id));
      expect(copy.plan.name, 'Push Day (copy)');
      expect(copy.plan.description, 'Heavy');
      expect(
        copy.exercises.map((e) => e.exercise.id),
        original.exercises.map((e) => e.exercise.id),
      );
      expect(copy.exercises.first.notes, 'Arch');
      expect(copy.exercises.first.restSeconds, 120);
      expect(
        copy.exercises.first.sets.map((s) => (s.setType, s.targetReps, s.targetWeightKg)),
        original.exercises.first.sets.map((s) => (s.setType, s.targetReps, s.targetWeightKg)),
      );
      final originalIds = {
        for (final e in original.exercises) e.id,
        for (final e in original.exercises) ...e.sets.map((s) => s.id),
      };
      final copyIds = {
        for (final e in copy.exercises) e.id,
        for (final e in copy.exercises) ...e.sets.map((s) => s.id),
      };
      expect(copyIds.intersection(originalIds), isEmpty, reason: 'all IDs are new');
      // 1 plan + 2 exercises + 2 + 3 sets queued.
      expect(await h.queued(), hasLength(8));

      // Editing the copy never changes the original.
      final copyItem = copy.exercises.first;
      await h.plans.updatePlanExercise(
        userA,
        copyItem.id,
        restSeconds: 30,
        notes: 'Changed',
        sets: [copyItem.sets.last.copyWith(targetReps: () => 1)],
      );
      await h.plans.removeExercise(userA, copy.exercises.last.id);
      await h.plans.updatePlanDetails(userA, copyId, name: 'Copy renamed');

      final after = await detail(id);
      expect(after.plan.name, 'Push Day');
      expect(after.exercises, hasLength(2));
      expect(after.exercises.first.restSeconds, 120);
      expect(after.exercises.first.notes, 'Arch');
      expect(after.exercises.first.sets.map((s) => s.targetReps), [10, 5]);

      // ...and deleting the original leaves the copy intact.
      await h.plans.deletePlan(userA, id);
      expect((await detail(copyId)).exercises, hasLength(1));
    });

    test('copy name stays within the limit', () {
      expect(DriftPlanRepository.copyName('x' * 100).length, 100);
      expect(DriftPlanRepository.copyName('Legs'), 'Legs (copy)');
    });
  });
}
