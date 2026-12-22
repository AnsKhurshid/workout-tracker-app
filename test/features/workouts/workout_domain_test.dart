import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/workouts/domain/rest_timer.dart';
import 'package:gym_tracker/features/workouts/domain/set_suggestions.dart';
import 'package:gym_tracker/features/workouts/domain/workout.dart';
import 'package:gym_tracker/features/workouts/domain/workout_summary.dart';
import 'package:gym_tracker/models/exercise_enums.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 22, 10);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

  group('RestTimer (wall-clock based)', () {
    test('counts down from endsAt, across simulated background time', () {
      final timer = RestTimer.start(90, t0);
      expect(timer.remaining(at(0)), const Duration(seconds: 90));
      expect(timer.remaining(at(30)), const Duration(seconds: 60));
      // App in background for 10 minutes: finished, never negative.
      expect(timer.remaining(at(600)), Duration.zero);
      expect(timer.isFinished(at(600)), isTrue);
      expect(timer.progress(at(45)), closeTo(0.5, 0.001));
    });

    test('pause freezes the remaining time; resume continues from it', () {
      final paused = RestTimer.start(90, t0).pause(at(30));
      expect(paused.isPaused, isTrue);
      expect(paused.remaining(at(500)), const Duration(seconds: 60));
      expect(paused.isFinished(at(500)), isFalse);
      final resumed = paused.resume(at(500));
      expect(resumed.remaining(at(510)), const Duration(seconds: 50));
    });

    test('±15 s adjusts, never below zero', () {
      final timer = RestTimer.start(60, t0);
      expect(timer.adjust(15, at(10)).remaining(at(10)), const Duration(seconds: 65));
      expect(timer.adjust(-15, at(10)).remaining(at(10)), const Duration(seconds: 35));
      expect(timer.adjust(-120, at(10)).remaining(at(10)), Duration.zero);
      final paused = timer.pause(at(10)).adjust(15, at(99));
      expect(paused.remaining(at(1000)), const Duration(seconds: 65));
    });

    test('survives a restart through JSON', () {
      final running = RestTimer.start(120, t0, label: 'Squat');
      final restored = RestTimer.fromJson(running.toJson())!;
      expect(restored.remaining(at(20)), const Duration(seconds: 100));
      expect(restored.label, 'Squat');
      final paused = RestTimer.fromJson(running.pause(at(20)).toJson())!;
      expect(paused.remaining(at(999)), const Duration(seconds: 100));
      expect(RestTimer.fromJson({'total': 'x'}), isNull);
      expect(RestTimer.fromJson({'total': 1}), isNull);
    });
  });

  WorkoutExerciseItem item(List<LoggedSet> sets, {bool weighted = true}) => WorkoutExerciseItem(
    id: 'we',
    exerciseId: 'ex',
    name: 'Bench',
    usesExternalWeight: weighted,
    restSeconds: 90,
    position: 0,
    sets: sets,
  );

  LoggedSet set(
    int i, {
    SetType type = SetType.working,
    int? targetReps,
    double? targetKg,
    bool done = false,
    double? kg,
    int? reps,
  }) => LoggedSet(
    id: 's$i',
    position: i,
    setType: type,
    targetReps: targetReps,
    targetWeightKg: targetKg,
    isCompleted: done,
    weightKg: kg,
    reps: reps,
  );

  group('suggestSets (open question 5)', () {
    test('previous same-position set, then plan target, then nothing', () {
      final exercise = item([
        set(0, type: SetType.warmup, targetReps: 12, targetKg: 20),
        set(1, targetReps: 8, targetKg: 60),
        set(2, targetReps: 8, targetKg: 60),
        set(3),
      ]);
      final previous = PreviousPerformance(
        workoutEndedAt: DateTime.utc(2026, 12, 20),
        sets: const [
          PreviousSet(setType: SetType.working, weightKg: 62.5, reps: 8),
          PreviousSet(setType: SetType.warmup, weightKg: 25, reps: 10),
        ],
      );
      expect(suggestSets(exercise, previous), [
        (weightKg: 25.0, reps: 10), // warm-up 1 ← previous warm-up 1
        (weightKg: 62.5, reps: 8), // working 1 ← previous working 1
        (weightKg: 60.0, reps: 8), // working 2 ← plan target
        (weightKg: null, reps: null), // nothing known
      ]);
      expect(matchPrevious(exercise, previous).map((p) => p?.reps), [10, 8, null, null]);
    });

    test('bodyweight exercises suggest reps only', () {
      final exercise = item([set(0, targetReps: 10, targetKg: 5)], weighted: false);
      expect(suggestSets(exercise, null), [(weightKg: null, reps: 10)]);
    });
  });

  test('WorkoutSummary counts completed working sets; warm-ups excluded from volume', () {
    final detail = WorkoutDetail(
      workout: Workout(
        id: 'w',
        name: 'Push',
        status: WorkoutStatus.completed,
        startedAt: t0,
        endedAt: t0.add(const Duration(minutes: 52, seconds: 5)),
      ),
      exercises: [
        item([
          set(0, type: SetType.warmup, done: true, kg: 20, reps: 10),
          set(1, done: true, kg: 60, reps: 8),
          set(2, done: true, kg: 60, reps: 6),
          set(3, kg: 60, reps: 8), // not ticked
        ]),
        item([set(0, done: true, reps: 12)], weighted: false),
        item([set(0)]),
      ],
    );
    final s = WorkoutSummary.of(detail, t0);
    expect(s.duration, const Duration(minutes: 52, seconds: 5));
    expect(s.exercisesDone, 2);
    expect(s.completedSets, 4);
    expect(s.completedWorkingSets, 3);
    expect(s.totalReps, 26);
    expect(s.volumeKg, 60 * 8 + 60 * 6);
    expect(detail.incompleteSetCount, 2);
    expect(formatElapsed(s.duration), '52:05');
    expect(formatElapsed(const Duration(hours: 1, minutes: 5, seconds: 9)), '1:05:09');
  });
}
