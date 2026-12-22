import 'package:flutter/foundation.dart';

import '../../../models/exercise_enums.dart';
import '../../exercises/domain/exercise.dart';

/// A plan in the plans list.
@immutable
class WorkoutPlan {
  const WorkoutPlan({
    required this.id,
    required this.name,
    this.description,
    required this.isActive,
    required this.exerciseCount,
    this.dayCount = 0,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String? description;
  final bool isActive;

  /// Exercises across all days.
  final int exerciseCount;

  /// Days, rest days included.
  final int dayCount;
  final DateTime updatedAt;
}

/// One set of a plan exercise's template. [id] is null for a set that has not
/// been saved yet.
@immutable
class PlanSetTemplate {
  const PlanSetTemplate({
    this.id,
    this.setType = SetType.working,
    this.targetReps,
    this.targetWeightKg,
  });

  final String? id;
  final SetType setType;
  final int? targetReps;

  /// Kilograms. Null when no weight is planned (or the exercise has none).
  final double? targetWeightKg;

  PlanSetTemplate copyWith({
    SetType? setType,
    ValueGetter<int?>? targetReps,
    ValueGetter<double?>? targetWeightKg,
  }) => PlanSetTemplate(
    id: id,
    setType: setType ?? this.setType,
    targetReps: targetReps == null ? this.targetReps : targetReps(),
    targetWeightKg: targetWeightKg == null ? this.targetWeightKg : targetWeightKg(),
  );

  /// The same values as a new, unsaved set.
  PlanSetTemplate asNew() =>
      PlanSetTemplate(setType: setType, targetReps: targetReps, targetWeightKg: targetWeightKg);

  @override
  bool operator ==(Object other) =>
      other is PlanSetTemplate &&
      other.id == id &&
      other.setType == setType &&
      other.targetReps == targetReps &&
      other.targetWeightKg == targetWeightKg;

  @override
  int get hashCode => Object.hash(id, setType, targetReps, targetWeightKg);
}

/// An exercise placed in a plan, with its plan-specific settings.
@immutable
class PlanExerciseItem {
  const PlanExerciseItem({
    required this.id,
    required this.planId,
    required this.dayId,
    required this.exercise,
    required this.position,
    required this.restSeconds,
    this.notes,
    required this.sets,
  });

  final String id;
  final String planId;
  final String dayId;
  final Exercise exercise;
  final int position;
  final int restSeconds;
  final String? notes;
  final List<PlanSetTemplate> sets;

  int get warmupCount => sets.where((s) => s.setType == SetType.warmup).length;
  int get workingCount => sets.length - warmupCount;
}

/// A day of a plan ("Day 1", "Push"...), with its exercises in order. A rest
/// day has no exercises and cannot be started.
@immutable
class PlanDay {
  const PlanDay({
    required this.id,
    required this.planId,
    required this.name,
    required this.position,
    this.isRestDay = false,
    this.notes,
    this.exercises = const [],
  });

  final String id;
  final String planId;
  final String name;
  final int position;
  final bool isRestDay;
  final String? notes;
  final List<PlanExerciseItem> exercises;

  /// "Day 2" for the second day.
  String get number => 'Day ${position + 1}';

  /// "Day 2 · Pull", or just "Day 2" when the name is the number.
  String get label => name == number ? name : '$number · $name';

  bool get canStart => !isRestDay && exercises.isNotEmpty;
}

/// A plan with its days in order.
@immutable
class PlanDetail {
  const PlanDetail({required this.plan, required this.days});

  final WorkoutPlan plan;
  final List<PlanDay> days;

  /// Every exercise of every day, in day order.
  List<PlanExerciseItem> get exercises => [for (final d in days) ...d.exercises];

  PlanDay? day(String dayId) => days.where((d) => d.id == dayId).firstOrNull;
}
