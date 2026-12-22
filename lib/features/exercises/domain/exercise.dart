import 'package:flutter/foundation.dart';

import '../../../models/exercise_enums.dart';

/// An exercise from the library: a system exercise (read-only, shared by
/// everyone) or one of the user's custom exercises.
@immutable
class Exercise {
  const Exercise({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.category,
    this.primaryMuscle,
    this.secondaryMuscles = const [],
    this.equipment,
    this.description,
    this.usesExternalWeight = true,
    this.isDeleted = false,
  });

  final String id;

  /// Null for system exercises.
  final String? ownerId;
  final String name;
  final ExerciseCategory category;
  final MuscleGroup? primaryMuscle;
  final List<MuscleGroup> secondaryMuscles;
  final EquipmentType? equipment;
  final String? description;

  /// False for bodyweight-only exercises: sets then have no weight.
  final bool usesExternalWeight;

  /// A deleted custom exercise can still be shown where it is referenced.
  final bool isDeleted;

  bool get isCustom => ownerId != null;
  bool get isSystem => ownerId == null;

  /// "Back · Lats · Cable"-style summary for list rows.
  String get summary => [
    category.label,
    if (primaryMuscle != null && primaryMuscle!.label != category.label) primaryMuscle!.label,
    if (equipment != null) equipment!.label,
  ].join(' · ');
}

/// What the user entered in the create/edit exercise form.
@immutable
class ExerciseDraft {
  const ExerciseDraft({
    required this.name,
    required this.category,
    this.primaryMuscle,
    this.secondaryMuscles = const [],
    this.equipment,
    this.description,
    this.usesExternalWeight = true,
  });

  final String name;
  final ExerciseCategory category;
  final MuscleGroup? primaryMuscle;
  final List<MuscleGroup> secondaryMuscles;
  final EquipmentType? equipment;
  final String? description;
  final bool usesExternalWeight;
}

/// Search and filter for the library. Pure, so it is easy to test.
///
/// Matches every word of [query] against the name, category, muscles and
/// equipment, ignoring case; [category] narrows to one category; with
/// [customOnly] only the user's own exercises are kept.
List<Exercise> filterExercises(
  List<Exercise> exercises, {
  String query = '',
  ExerciseCategory? category,
  bool customOnly = false,
}) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  return [
    for (final e in exercises)
      if ((category == null || e.category == category) &&
          (!customOnly || e.isCustom) &&
          words.every(_searchText(e).contains))
        e,
  ];
}

String _searchText(Exercise e) => [
  e.name,
  e.category.label,
  e.primaryMuscle?.label,
  ...e.secondaryMuscles.map((m) => m.label),
  e.equipment?.label,
].whereType<String>().join(' ').toLowerCase();
