import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/exercises/domain/exercise.dart';
import 'package:gym_tracker/features/home/domain/today_suggestion.dart';
import 'package:gym_tracker/features/workout_plans/domain/workout_plan.dart';
import 'package:gym_tracker/models/exercise_enums.dart';

const bench = Exercise(
  id: 'bench',
  ownerId: null,
  name: 'Bench Press',
  category: ExerciseCategory.chest,
  equipment: EquipmentType.barbell,
  usesExternalWeight: true,
);

PlanExerciseItem item(String planId, String dayId) => PlanExerciseItem(
  id: '$dayId-e',
  planId: planId,
  dayId: dayId,
  exercise: bench,
  position: 0,
  restSeconds: 90,
  sets: const [],
);

PlanDetail plan(String id, String name, List<(String, bool)> days, {bool active = true}) {
  return PlanDetail(
    plan: WorkoutPlan(
      id: id,
      name: name,
      isActive: active,
      exerciseCount: 1,
      updatedAt: DateTime.utc(2026),
    ),
    days: [
      for (final (i, (dayName, rest)) in days.indexed)
        PlanDay(
          id: '$id-$i',
          planId: id,
          name: dayName,
          position: i,
          isRestDay: rest,
          exercises: rest ? const [] : [item(id, '$id-$i')],
        ),
    ],
  );
}

void main() {
  final ppl = plan('ppl', 'PPL', [
    ('Push', false),
    ('Pull', false),
    ('Rest', true),
    ('Legs', false),
  ]);
  final upper = plan('ul', 'Upper Lower', [('Upper', false), ('Lower', false)]);

  test('nothing to suggest without an active plan that can be started', () {
    expect(TodaySuggestion.choose([], []), isNull);
    expect(
      TodaySuggestion.choose([
        plan('x', 'X', [('Rest', true)]),
      ], []),
      isNull,
    );
    expect(
      TodaySuggestion.choose([
        plan('y', 'Y', [('A', false)], active: false),
      ], []),
      isNull,
    );
  });

  test('a plan never done comes first, starting at its first day', () {
    final s = TodaySuggestion.choose(
      [ppl, upper],
      [(planId: 'ppl', planDayId: 'ppl-0', endedAt: DateTime.utc(2026, 12, 20))],
    )!;
    expect((s.plan.id, s.day.id, s.lastDone), ('ul', 'ul-0', null));
  });

  test('the least recently done plan, then the day after its last one', () {
    final s = TodaySuggestion.choose(
      [ppl, upper],
      [
        (planId: 'ppl', planDayId: 'ppl-0', endedAt: DateTime.utc(2026, 12, 18)),
        (planId: 'ul', planDayId: 'ul-0', endedAt: DateTime.utc(2026, 12, 20)),
      ],
    )!;
    expect((s.plan.id, s.day.name), ('ppl', 'Pull'));
    expect(s.skippedRestDays, isEmpty);
  });

  test('rest days are passed over and reported; the order wraps round', () {
    final afterPull = TodaySuggestion.choose(
      [ppl],
      [(planId: 'ppl', planDayId: 'ppl-1', endedAt: DateTime.utc(2026, 12, 20))],
    )!;
    expect(afterPull.day.name, 'Legs');
    expect(afterPull.skippedRestDays.map((d) => d.name), ['Rest']);

    final afterLegs = TodaySuggestion.choose(
      [ppl],
      [(planId: 'ppl', planDayId: 'ppl-3', endedAt: DateTime.utc(2026, 12, 21))],
    )!;
    expect(afterLegs.day.name, 'Push');
  });

  test('a deleted day or a quick workout falls back to the first day', () {
    final s = TodaySuggestion.choose(
      [ppl],
      [(planId: 'ppl', planDayId: 'gone', endedAt: DateTime.utc(2026, 12, 20))],
    )!;
    expect(s.day.name, 'Push');
  });
}
