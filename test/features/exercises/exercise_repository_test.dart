import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/database/app_database.dart';
import 'package:gym_tracker/core/database/seed/system_exercises.dart';
import 'package:gym_tracker/core/errors/app_failure.dart';
import 'package:gym_tracker/features/exercises/domain/exercise.dart';
import 'package:gym_tracker/models/exercise_enums.dart';

import '../../helpers/repositories.dart';

const userA = 'user-a';
const userB = 'user-b';

ExerciseDraft draft(
  String name, {
  ExerciseCategory category = ExerciseCategory.other,
  MuscleGroup? primary,
  List<MuscleGroup> secondary = const [],
}) => ExerciseDraft(
  name: name,
  category: category,
  primaryMuscle: primary,
  secondaryMuscles: secondary,
);

void main() {
  late RepoHarness h;

  setUp(() => h = RepoHarness());
  tearDown(() => h.close());

  group('system exercises', () {
    test('are on the device after the database opens, without network', () async {
      final library = await h.exercises.watchLibrary(userA).first;
      expect(library, hasLength(SystemExercises.all.length));
      expect(library.every((e) => e.isSystem), isTrue);
      final pullUp = library.firstWhere((e) => e.id == SystemIds.pullUp);
      expect(pullUp.category, ExerciseCategory.back);
      expect(pullUp.primaryMuscle, MuscleGroup.lats);
      expect(pullUp.usesExternalWeight, isFalse);
    });

    test('catalogue is consistent: unique ids and names, secondary excludes primary', () {
      final all = SystemExercises.all;
      expect(all.map((e) => e.id).toSet(), hasLength(all.length));
      expect(all.map((e) => e.name.toLowerCase()).toSet(), hasLength(all.length));
      for (final e in all) {
        expect(e.secondaryMuscles, isNot(contains(e.primaryMuscle)), reason: e.name);
      }
    });

    test('seeding again is idempotent and never overwrites a newer server copy', () async {
      final newer = SystemExercises.updatedAt.add(const Duration(days: 1));
      await (h.db.update(h.db.exercises)..where((e) => e.id.equals(SystemIds.benchPress))).write(
        ExercisesCompanion(name: const Value('Bench Press (server)'), updatedAt: Value(newer)),
      );
      await h.db.seedSystemExercises();
      final rows = await h.db.select(h.db.exercises).get();
      expect(rows, hasLength(SystemExercises.all.length));
      expect(rows.firstWhere((r) => r.id == SystemIds.benchPress).name, 'Bench Press (server)');
    });

    test('cannot be edited or deleted', () async {
      expect(
        () => h.exercises.updateCustom(userA, SystemIds.benchPress, draft('Hacked')),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => h.exercises.deleteCustom(userA, SystemIds.benchPress),
        throwsA(isA<ValidationFailure>()),
      );
      await pumpEventQueue();
      final row = await (h.db.select(
        h.db.exercises,
      )..where((e) => e.id.equals(SystemIds.benchPress))).getSingle();
      expect(row.name, 'Barbell Bench Press');
      expect(row.deletedAt, isNull);
      expect(await h.queued(), isEmpty);
    });
  });

  group('custom exercises', () {
    test('create stores category and optional muscles, and queues the change', () async {
      final id = await h.exercises.createCustom(
        userA,
        draft(
          '  Sled Push ',
          category: ExerciseCategory.legs,
          secondary: [MuscleGroup.glutes, MuscleGroup.quads],
        ),
      );
      final e = (await h.exercises.watchExercise(userA, id).first)!;
      expect(e.name, 'Sled Push');
      expect(e.isCustom, isTrue);
      expect(e.category, ExerciseCategory.legs);
      expect(e.primaryMuscle, isNull);
      expect(e.secondaryMuscles, [MuscleGroup.glutes, MuscleGroup.quads]);
      expect(await h.queued(), {'exercises:$id'});
    });

    test('are private to their owner', () async {
      final id = await h.exercises.createCustom(userA, draft('Mine'));
      expect(await h.exercises.watchExercise(userB, id).first, isNull);
      final bLibrary = await h.exercises.watchLibrary(userB).first;
      expect(bLibrary.any((e) => e.id == id), isFalse);
      expect(
        () => h.exercises.updateCustom(userB, id, draft('Stolen')),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('validation rejects bad input before writing', () async {
      expect(
        () => h.exercises.createCustom(userA, draft('   ')),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => h.exercises.createCustom(userA, draft('x' * 101)),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => h.exercises.createCustom(
          userA,
          draft('Dup', primary: MuscleGroup.quads, secondary: [MuscleGroup.quads]),
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(await h.queued(), isEmpty);
    });

    test('findByName detects duplicates ignoring case and spaces', () async {
      expect(
        (await h.exercises.findByName(userA, ' barbell bench PRESS '))?.id,
        SystemIds.benchPress,
      );
      final id = await h.exercises.createCustom(userA, draft('Sled Push'));
      expect((await h.exercises.findByName(userA, 'sled push'))?.id, id);
      expect(await h.exercises.findByName(userA, 'sled push', excludeId: id), isNull);
      expect(await h.exercises.findByName(userB, 'sled push'), isNull);
    });

    test('delete is soft, removes it from plans and queues everything', () async {
      final id = await h.exercises.createCustom(userA, draft('Sled Push'));
      final planId = await h.plans.createPlan(userA, name: 'Legs');
      final peId = await h.plans.addExercise(userA, await h.day(planId), id, restSeconds: 90);
      expect(await h.exercises.watchPlanUsageCount(userA, id).first, 1);

      await h.exercises.deleteCustom(userA, id);

      final row = await (h.db.select(h.db.exercises)..where((e) => e.id.equals(id))).getSingle();
      expect(row.deletedAt, isNotNull, reason: 'kept as a tombstone, not hard-deleted');
      expect((await h.exercises.watchLibrary(userA).first).any((e) => e.id == id), isFalse);
      final plan = (await h.plans.watchPlan(userA, planId).first)!;
      expect(plan.exercises, isEmpty);
      final queued = await h.queued();
      expect(queued, containsAll(['exercises:$id', 'plan_exercises:$peId']));
      expect(queued.where((q) => q.startsWith('plan_exercise_sets:')), hasLength(3));
    });
  });

  group('filterExercises', () {
    test('searches name, muscles and equipment; filters by category and custom', () async {
      await h.exercises.createCustom(userA, draft('Sled Push', category: ExerciseCategory.legs));
      final all = await h.exercises.watchLibrary(userA).first;

      expect(
        filterExercises(all, query: 'bench').map((e) => e.name),
        contains('Barbell Bench Press'),
      );
      expect(filterExercises(all, query: 'LATS').map((e) => e.name), contains('Pull-Up'));
      expect(filterExercises(all, query: 'cable row').map((e) => e.name), ['Seated Cable Row']);
      final legs = filterExercises(all, category: ExerciseCategory.legs);
      expect(legs.every((e) => e.category == ExerciseCategory.legs), isTrue);
      expect(legs.map((e) => e.name), contains('Sled Push'));
      expect(filterExercises(all, customOnly: true).map((e) => e.name), ['Sled Push']);
      expect(filterExercises(all, query: 'zzz'), isEmpty);
    });
  });
}
