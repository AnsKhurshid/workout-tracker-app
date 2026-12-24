import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../workouts/presentation/workout_providers.dart';
import '../domain/training_stats.dart';

/// Exercises the user has performed, most recently done first, with records.
final performedExercisesProvider = Provider.autoDispose<AsyncValue<List<PerformedExercise>>>(
  (ref) => ref.watch(setRecordsProvider).whenData(performedExercises),
);

/// Sessions of one exercise, oldest first.
final exerciseSessionsProvider = Provider.autoDispose
    .family<AsyncValue<List<ExerciseSession>>, String>(
      (ref, exerciseId) =>
          ref.watch(setRecordsProvider).whenData((r) => exerciseSessions(exerciseId, r)),
    );

/// This week's workouts, sets and volume, and the week streak.
final weekSummaryProvider = Provider.autoDispose<AsyncValue<({WeekStats week, int streak})>>((ref) {
  final now = ref.watch(clockProvider).nowUtc();
  final history = ref.watch(historyProvider);
  final sets = ref.watch(setRecordsProvider);
  if (history.hasError) return AsyncError(history.error!, history.stackTrace!);
  if (sets.hasError) return AsyncError(sets.error!, sets.stackTrace!);
  final h = history.value;
  final s = sets.value;
  if (h == null || s == null) return const AsyncLoading();
  final completed = [
    for (final w in h)
      if (w.workout.endedAt != null && w.workout.status.dbValue == 'completed')
        (id: w.workout.id, endedAt: w.workout.endedAt!),
  ];
  return AsyncData((
    week: WeekStats.of(nowUtc: now, workoutEnds: completed, sets: s),
    streak: weekStreak(completed.map((c) => c.endedAt), now),
  ));
});
