import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/progress/domain/training_stats.dart';

SetRecord rec(
  String workout,
  DateTime ended, {
  String exercise = 'bench',
  double? kg,
  int? reps,
  bool warmup = false,
  bool done = true,
  bool weighted = true,
  String name = 'Bench Press',
}) => SetRecord(
  workoutId: workout,
  workoutEndedAt: ended,
  exerciseId: exercise,
  exerciseName: name,
  weighted: weighted,
  isWarmup: warmup,
  isCompleted: done,
  weightKg: kg,
  reps: reps,
);

/// Pakistan Standard Time (UTC+5, no daylight saving), like the user's phone.
DateTime karachi(DateTime utc) => utc.add(const Duration(hours: 5));

void main() {
  group('estimated 1RM (Epley)', () {
    test('weight × (1 + reps / 30); one rep is the weight itself', () {
      expect(estimatedOneRepMax(100, 10), closeTo(133.33, 0.01));
      expect(estimatedOneRepMax(60, 5), closeTo(70, 1e-9));
      expect(estimatedOneRepMax(100, 1), 100);
    });

    test('no value without weight or reps', () {
      expect(estimatedOneRepMax(null, 10), isNull);
      expect(estimatedOneRepMax(0, 10), isNull);
      expect(estimatedOneRepMax(100, 0), isNull);
      expect(estimatedOneRepMax(100, null), isNull);
    });
  });

  group('sessions', () {
    final d1 = DateTime.utc(2026, 12, 1, 18);
    final d2 = DateTime.utc(2026, 12, 3, 18);
    final records = [
      rec('w1', d1, kg: 20, reps: 10, warmup: true), // excluded: warm-up
      rec('w1', d1, kg: 60, reps: 8),
      rec('w1', d1, kg: 60, reps: 10),
      rec('w1', d1, kg: 70, reps: 3, done: false), // excluded: not ticked
      rec('w2', d2, kg: 62.5, reps: 8),
      rec('w2', d2, kg: 65, reps: 5),
      rec('w2', d2, exercise: 'pullup', reps: 12, weighted: false, name: 'Pull-Up'),
    ];

    test('aggregate ticked working sets per workout, oldest first', () {
      final s = exerciseSessions('bench', records);
      expect(s.map((x) => x.workoutId), ['w1', 'w2']);
      final first = s.first;
      expect(first.setCount, 2);
      expect(first.topWeightKg, 60);
      expect(first.topSetReps, 10, reason: 'best reps at the top weight');
      expect(first.volumeKg, 60 * 8 + 60 * 10);
      expect(first.totalReps, 18);
      expect(first.bestReps, 10);
      expect(first.bestOneRepMaxKg, closeTo(80, 1e-9)); // 60 × (1 + 10/30)
      expect(s.last.topWeightKg, 65);
      expect(s.last.bestOneRepMaxKg, closeTo(62.5 * (1 + 8 / 30), 1e-9));
    });

    test('bodyweight exercises have reps but no weight numbers', () {
      final s = exerciseSessions('pullup', records).single;
      expect((s.totalReps, s.bestReps), (12, 12));
      expect(s.topWeightKg, isNull);
      expect(s.volumeKg, isNull);
      expect(s.bestOneRepMaxKg, isNull);
    });

    test('records keep the first session that reached each best', () {
      final r = ExerciseRecords.of(exerciseSessions('bench', records));
      expect(r.heaviest!.workoutId, 'w2');
      expect(r.bestOneRepMax!.workoutId, 'w1'); // 80 beats 79.2
      expect(r.mostReps!.workoutId, 'w1');
      expect(r.bestVolume!.workoutId, 'w1');
    });

    test('performed exercises: most recent first, latest name, warm-up-only ignored', () {
      final list = performedExercises([
        ...records,
        rec('w3', DateTime.utc(2026, 12, 5), exercise: 'squat', kg: 20, reps: 5, warmup: true),
        rec('w2', d2, kg: 65, reps: 1, name: 'Barbell Bench Press'),
      ]);
      expect(list.map((e) => e.exerciseId), ['bench', 'pullup']);
      expect(list.first.name, 'Bench Press');
      expect(list.first.sessionCount, 2);
      expect(list.first.lastDate, d2);
    });
  });

  group('weeks', () {
    test('a week runs Monday to Sunday in local time', () {
      // Sunday 20 Dec 2026, 23:30 in Karachi is Sunday 18:30 UTC.
      expect(weekStart(DateTime(2026, 12, 20, 23, 30)), DateTime.utc(2026, 12, 14));
      expect(weekStart(DateTime(2026, 12, 21, 0, 10)), DateTime.utc(2026, 12, 21));
    });

    test('this week counts workouts and ticked sets by local date', () {
      final now = DateTime.utc(2026, 12, 23, 12); // Wednesday
      // Sunday 21:00 UTC is already Monday 02:00 in Karachi: this week.
      final lateSunday = DateTime.utc(2026, 12, 20, 21);
      // Sunday 18:00 UTC is Sunday 23:00 in Karachi: last week.
      final sunday = DateTime.utc(2026, 12, 20, 18);
      final stats = WeekStats.of(
        nowUtc: now,
        workoutEnds: [(id: 'a', endedAt: lateSunday), (id: 'b', endedAt: sunday)],
        sets: [
          rec('a', lateSunday, kg: 100, reps: 5),
          rec('a', lateSunday, kg: 20, reps: 10, warmup: true),
          rec('a', lateSunday, kg: 100, reps: 5, done: false),
          rec('b', sunday, kg: 100, reps: 5),
        ],
        toLocal: karachi,
      );
      expect(stats.workouts, 1);
      expect(stats.completedSets, 2, reason: 'warm-ups count as sets done, unticked do not');
      expect(stats.volumeKg, 500, reason: 'volume excludes warm-ups');
    });

    test('streak: weeks in a row; the current week may still be empty', () {
      final now = DateTime.utc(2026, 12, 23, 12); // Wednesday, week of 21 Dec
      final weeksAgo = [
        for (final w in [1, 2, 3]) now.subtract(Duration(days: 7 * w)),
      ];
      expect(weekStreak(weeksAgo, now, toLocal: karachi), 3, reason: 'not broken yet');
      expect(weekStreak([now, ...weeksAgo], now, toLocal: karachi), 4);
      expect(
        weekStreak([now, now.subtract(const Duration(days: 14))], now, toLocal: karachi),
        1,
        reason: 'a whole week off breaks it',
      );
      expect(weekStreak([now.subtract(const Duration(days: 14))], now, toLocal: karachi), 0);
      expect(weekStreak([], now, toLocal: karachi), 0);
    });

    test('streak uses local weeks across the UTC date line', () {
      // Monday 00:30 in Karachi is Sunday 19:30 UTC the day before.
      final now = DateTime.utc(2026, 12, 20, 19, 30); // = Mon 21 Dec, 00:30 local
      final lastWeek = DateTime.utc(2026, 12, 16, 12); // Wed 16 Dec
      expect(weekStreak([now], now, toLocal: karachi), 1);
      expect(weekStreak([lastWeek, now], now, toLocal: karachi), 2);
      // In UTC both fall in the same week, so the streak would be 1.
      expect(weekStreak([lastWeek, now], now, toLocal: (d) => d), 1);
    });
  });
}
