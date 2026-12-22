import '../../../models/exercise_enums.dart';
import 'workout.dart';

/// Values offered for a set before the user types anything.
typedef SetSuggestion = ({double? weightKg, int? reps});

/// Suggests weight and reps for every set of [item] (open question 5):
/// the previous performance for the same set position (warm-ups and working
/// sets are counted separately), falling back to the plan target, falling
/// back to nothing. Suggestions are only hints; a set counts once ticked.
List<SetSuggestion> suggestSets(WorkoutExerciseItem item, PreviousPerformance? previous) {
  final counters = {SetType.warmup: 0, SetType.working: 0};
  final previousByType = {
    for (final t in SetType.values) t: previous?.ofType(t) ?? const <PreviousSet>[],
  };
  return [for (final s in item.sets) _suggest(s, previousByType[s.setType]!, counters, item)];
}

SetSuggestion _suggest(
  LoggedSet set,
  List<PreviousSet> previous,
  Map<SetType, int> counters,
  WorkoutExerciseItem item,
) {
  final index = counters[set.setType]!;
  counters[set.setType] = index + 1;
  final prev = index < previous.length ? previous[index] : null;
  final weight = item.usesExternalWeight ? (prev?.weightKg ?? set.targetWeightKg) : null;
  final reps = prev?.reps ?? set.targetReps;
  return (weightKg: weight, reps: reps);
}

/// The previous set shown in the "Previous" column for each set, matched
/// the same way as [suggestSets].
List<PreviousSet?> matchPrevious(WorkoutExerciseItem item, PreviousPerformance? previous) {
  final counters = {SetType.warmup: 0, SetType.working: 0};
  return [
    for (final s in item.sets)
      () {
        final list = previous?.ofType(s.setType) ?? const <PreviousSet>[];
        final i = counters[s.setType]!;
        counters[s.setType] = i + 1;
        return i < list.length ? list[i] : null;
      }(),
  ];
}
