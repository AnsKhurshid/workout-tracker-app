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
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String? description;
  final bool isActive;
  final int exerciseCount;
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
    required this.exercise,
    required this.position,
    required this.restSeconds,
    this.notes,
    required this.sets,
  });

  final String id;
  final String planId;
  final Exercise exercise;
  final int position;
  final int restSeconds;
  final String? notes;
  final List<PlanSetTemplate> sets;

  int get warmupCount => sets.where((s) => s.setType == SetType.warmup).length;
  int get workingCount => sets.length - warmupCount;
}

/// A plan with its exercises in order.
@immutable
class PlanDetail {
  const PlanDetail({required this.plan, required this.exercises});

  final WorkoutPlan plan;
  final List<PlanExerciseItem> exercises;
}
