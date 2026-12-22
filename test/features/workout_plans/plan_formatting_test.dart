import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/utils/duration_format.dart';
import 'package:gym_tracker/features/workout_plans/domain/plan_formatting.dart';
import 'package:gym_tracker/features/workout_plans/domain/plan_validators.dart';
import 'package:gym_tracker/features/workout_plans/domain/workout_plan.dart';
import 'package:gym_tracker/models/exercise_enums.dart';
import 'package:gym_tracker/models/weight_unit.dart';

void main() {
  group('describeSets', () {
    test('uniform working sets with weight', () {
      final sets = List.filled(3, const PlanSetTemplate(targetReps: 10, targetWeightKg: 60));
      expect(describeSets(sets, WeightUnit.kg, weighted: true), '3 × 10 @ 60 kg');
      expect(describeSets(sets, WeightUnit.lbs, weighted: true), '3 × 10 @ 132.28 lbs');
    });

    test('warm-ups are counted separately', () {
      final sets = [
        const PlanSetTemplate(setType: SetType.warmup, targetReps: 10, targetWeightKg: 20),
        ...List.filled(3, const PlanSetTemplate(targetReps: 5, targetWeightKg: 100)),
      ];
      expect(describeSets(sets, WeightUnit.kg, weighted: true), '1 warm-up + 3 × 5 @ 100 kg');
    });

    test('bodyweight and varied sets', () {
      final bodyweight = List.filled(2, const PlanSetTemplate(targetReps: 12));
      expect(describeSets(bodyweight, WeightUnit.kg, weighted: false), '2 × 12');
      final varied = [
        const PlanSetTemplate(targetReps: 12),
        const PlanSetTemplate(targetReps: 10),
        const PlanSetTemplate(),
      ];
      expect(describeSets(varied, WeightUnit.kg, weighted: true), '3 sets: 12, 10, – reps');
      expect(describeSets(const [PlanSetTemplate()], WeightUnit.kg, weighted: true), '1 set');
      expect(describeSets(const [], WeightUnit.kg, weighted: true), 'No sets');
    });
  });

  test('formatRest', () {
    expect(formatRest(0), 'No rest');
    expect(formatRest(45), '0:45');
    expect(formatRest(90), '1:30');
    expect(formatRest(3600), '60:00');
  });

  test('PlanValidators', () {
    expect(PlanValidators.name(' '), isNotNull);
    expect(PlanValidators.name('Push'), isNull);
    expect(PlanValidators.reps(null), isNull);
    expect(PlanValidators.reps(0), isNotNull);
    expect(PlanValidators.weightKg(double.nan), isNotNull);
    expect(PlanValidators.restSeconds(-1), isNotNull);
    expect(PlanValidators.sets(const [PlanSetTemplate(targetReps: 1000)]), startsWith('Set 1:'));
  });
}
