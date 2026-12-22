import '../../../core/utils/weight_converter.dart';
import '../../../models/exercise_enums.dart';
import '../../../models/weight_unit.dart';
import 'workout_plan.dart';

/// One-line description of a set template for plan lists, e.g.
/// "1 warm-up + 3 × 10 @ 60 kg" or "3 sets: 12, 10, 8 reps".
String describeSets(List<PlanSetTemplate> sets, WeightUnit unit, {required bool weighted}) {
  if (sets.isEmpty) return 'No sets';
  final warmups = sets.where((s) => s.setType == SetType.warmup).length;
  final working = sets.where((s) => s.setType == SetType.working).toList();

  final parts = <String>[
    if (warmups > 0) '$warmups warm-up${warmups == 1 ? '' : 's'}',
    if (working.isNotEmpty) _describeWorking(working, unit, weighted: weighted),
  ];
  return parts.join(' + ');
}

String _describeWorking(List<PlanSetTemplate> sets, WeightUnit unit, {required bool weighted}) {
  final first = sets.first;
  final uniform = sets.every(
    (s) => s.targetReps == first.targetReps && s.targetWeightKg == first.targetWeightKg,
  );
  final count = sets.length;
  if (uniform) {
    final reps = first.targetReps;
    final weight = weighted ? first.targetWeightKg : null;
    final base = reps == null ? '$count set${count == 1 ? '' : 's'}' : '$count × $reps';
    return weight == null ? base : '$base @ ${formatWeight(weight, unit)}';
  }
  final reps = sets.map((s) => s.targetReps?.toString() ?? '–').join(', ');
  return '$count sets: $reps reps';
}

/// "60 kg", "132.28 lbs".
String formatWeight(double kg, WeightUnit unit) =>
    '${WeightConverter.format(kg, unit)} ${unit.dbValue}';
