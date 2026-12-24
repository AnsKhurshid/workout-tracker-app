import 'package:flutter/foundation.dart';

/// One logged set of a finished workout, flattened for statistics.
///
/// Only sets of non-deleted exercises in non-deleted, finished workouts are
/// loaded. [isCompleted] is kept so history can count ticked sets.
@immutable
class SetRecord {
  const SetRecord({
    required this.workoutId,
    required this.workoutEndedAt,
    required this.exerciseId,
    required this.exerciseName,
    required this.weighted,
    required this.isWarmup,
    required this.isCompleted,
    this.weightKg,
    this.reps,
  });

  final String workoutId;

  /// UTC. Sessions are dated by when they ended.
  final DateTime workoutEndedAt;
  final String exerciseId;

  /// The name at the time of the workout (snapshot).
  final String exerciseName;

  /// Whether the exercise uses external weight (snapshot).
  final bool weighted;
  final bool isWarmup;
  final bool isCompleted;
  final double? weightKg;
  final int? reps;

  /// Counts towards statistics: a ticked working set.
  bool get counts => isCompleted && !isWarmup;
}

/// Estimated one-rep max (Epley): `weight × (1 + reps / 30)`. One rep is the
/// weight itself. Null when there is no weight or no reps.
double? estimatedOneRepMax(double? weightKg, int? reps) {
  if (weightKg == null || weightKg <= 0 || reps == null || reps <= 0) return null;
  if (reps == 1) return weightKg;
  return weightKg * (1 + reps / 30);
}

/// One exercise in one workout, reduced to the numbers the charts plot.
/// Only ticked working sets count (warm-ups are excluded).
@immutable
class ExerciseSession {
  const ExerciseSession({
    required this.workoutId,
    required this.date,
    required this.setCount,
    required this.totalReps,
    required this.bestReps,
    this.topWeightKg,
    this.volumeKg,
    this.bestOneRepMaxKg,
    this.topSetReps,
  });

  final String workoutId;

  /// UTC end of the workout.
  final DateTime date;
  final int setCount;
  final int totalReps;
  final int bestReps;

  /// Heaviest weight lifted (weighted exercises only).
  final double? topWeightKg;

  /// Reps done with [topWeightKg] (the best of them).
  final int? topSetReps;

  /// Σ weight × reps (weighted exercises only).
  final double? volumeKg;

  /// Best estimated 1RM of the session (weighted exercises only).
  final double? bestOneRepMaxKg;
}

/// Sessions of [exerciseId], oldest first. Workouts where no working set of
/// it was ticked are left out.
List<ExerciseSession> exerciseSessions(String exerciseId, Iterable<SetRecord> records) {
  final byWorkout = <String, List<SetRecord>>{};
  for (final r in records) {
    if (r.exerciseId != exerciseId || !r.counts || r.reps == null) continue;
    byWorkout.putIfAbsent(r.workoutId, () => []).add(r);
  }
  final sessions = [for (final sets in byWorkout.values) _session(sets)]
    ..sort((a, b) => a.date.compareTo(b.date));
  return sessions;
}

ExerciseSession _session(List<SetRecord> sets) {
  final first = sets.first;
  final weighted = first.weighted;
  var totalReps = 0;
  var bestReps = 0;
  double? top;
  int? topReps;
  double volume = 0;
  double? best1rm;
  for (final s in sets) {
    final reps = s.reps!;
    totalReps += reps;
    if (reps > bestReps) bestReps = reps;
    if (!weighted) continue;
    final kg = s.weightKg;
    if (kg == null) continue;
    volume += kg * reps;
    if (top == null || kg > top || (kg == top && reps > (topReps ?? 0))) {
      top = kg;
      topReps = reps;
    }
    final e = estimatedOneRepMax(kg, reps);
    if (e != null && (best1rm == null || e > best1rm)) best1rm = e;
  }
  return ExerciseSession(
    workoutId: first.workoutId,
    date: first.workoutEndedAt,
    setCount: sets.length,
    totalReps: totalReps,
    bestReps: bestReps,
    topWeightKg: top,
    topSetReps: topReps,
    volumeKg: weighted ? volume : null,
    bestOneRepMaxKg: best1rm,
  );
}

/// Personal bests for one exercise, from its sessions.
@immutable
class ExerciseRecords {
  const ExerciseRecords({this.heaviest, this.bestOneRepMax, this.mostReps, this.bestVolume});

  /// Heaviest weight and the session it was lifted in.
  final ExerciseSession? heaviest;
  final ExerciseSession? bestOneRepMax;
  final ExerciseSession? mostReps;
  final ExerciseSession? bestVolume;

  /// The first session reaching each best wins ties (the record was set then).
  factory ExerciseRecords.of(List<ExerciseSession> sessions) {
    ExerciseSession? pick(num? Function(ExerciseSession) value) {
      ExerciseSession? best;
      for (final s in sessions) {
        final v = value(s);
        if (v == null) continue;
        if (best == null || v > value(best)!) best = s;
      }
      return best;
    }

    return ExerciseRecords(
      heaviest: pick((s) => s.topWeightKg),
      bestOneRepMax: pick((s) => s.bestOneRepMaxKg),
      mostReps: pick((s) => s.bestReps),
      bestVolume: pick((s) => s.volumeKg == 0 ? null : s.volumeKg),
    );
  }
}

/// An exercise the user has done at least once (a ticked working set).
@immutable
class PerformedExercise {
  const PerformedExercise({
    required this.exerciseId,
    required this.name,
    required this.weighted,
    required this.sessionCount,
    required this.lastDate,
    required this.records,
  });

  final String exerciseId;

  /// The name used in the most recent workout.
  final String name;
  final bool weighted;
  final int sessionCount;
  final DateTime lastDate;
  final ExerciseRecords records;
}

/// Every exercise performed, most recently done first.
List<PerformedExercise> performedExercises(List<SetRecord> records) {
  final ids = <String>{
    for (final r in records)
      if (r.counts && r.reps != null) r.exerciseId,
  };
  final result = <PerformedExercise>[];
  for (final id in ids) {
    final sessions = exerciseSessions(id, records);
    if (sessions.isEmpty) continue;
    final latest = records
        .where((r) => r.exerciseId == id && r.workoutId == sessions.last.workoutId)
        .first;
    result.add(
      PerformedExercise(
        exerciseId: id,
        name: latest.exerciseName,
        weighted: latest.weighted,
        sessionCount: sessions.length,
        lastDate: sessions.last.date,
        records: ExerciseRecords.of(sessions),
      ),
    );
  }
  result.sort((a, b) => b.lastDate.compareTo(a.lastDate));
  return result;
}

// -----------------------------------------------------------------------------
// Weeks and streaks
// -----------------------------------------------------------------------------

/// Converts a UTC instant to the device's local time. Replaceable in tests.
typedef ToLocal = DateTime Function(DateTime utc);

DateTime _deviceLocal(DateTime utc) => utc.toLocal();

/// Monday 00:00 of the local week containing [local] (as a date-only key).
DateTime weekStart(DateTime local) =>
    DateTime.utc(local.year, local.month, local.day - (local.weekday - DateTime.monday));

/// Workouts and ticked sets in the current week (Monday to Sunday, local).
@immutable
class WeekStats {
  const WeekStats({required this.workouts, required this.completedSets, required this.volumeKg});

  final int workouts;

  /// Ticked working and warm-up sets.
  final int completedSets;
  final double volumeKg;

  /// [workoutEnds] are the UTC end times of finished (completed) workouts.
  factory WeekStats.of({
    required DateTime nowUtc,
    required Iterable<({String id, DateTime endedAt})> workoutEnds,
    required Iterable<SetRecord> sets,
    ToLocal toLocal = _deviceLocal,
  }) {
    final week = weekStart(toLocal(nowUtc));
    bool inWeek(DateTime utc) => weekStart(toLocal(utc)) == week;
    final ids = {
      for (final w in workoutEnds)
        if (inWeek(w.endedAt)) w.id,
    };
    var count = 0;
    double volume = 0;
    for (final s in sets) {
      if (!ids.contains(s.workoutId) || !s.isCompleted) continue;
      count++;
      if (s.counts && s.weighted && s.weightKg != null && s.reps != null) {
        volume += s.weightKg! * s.reps!;
      }
    }
    return WeekStats(workouts: ids.length, completedSets: count, volumeKg: volume);
  }
}

/// Weeks in a row (Monday to Sunday, local time) with at least one completed
/// workout. The current week counts once it has a workout; until then the
/// streak runs up to last week, so it only breaks after a whole week off.
int weekStreak(
  Iterable<DateTime> workoutEndsUtc,
  DateTime nowUtc, {
  ToLocal toLocal = _deviceLocal,
}) {
  final weeks = {for (final e in workoutEndsUtc) weekStart(toLocal(e))};
  var week = weekStart(toLocal(nowUtc));
  if (!weeks.contains(week)) week = week.subtract(const Duration(days: 7));
  var streak = 0;
  while (weeks.contains(week)) {
    streak++;
    week = DateTime.utc(week.year, week.month, week.day - 7);
  }
  return streak;
}
