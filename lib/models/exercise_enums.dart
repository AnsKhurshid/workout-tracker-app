// Enumerations shared by exercises, plans and (later) workouts. Each value's
// [dbValue] matches the Postgres enum of the same name in
// `supabase/migrations`, and is what the local database stores.

/// What kind of exercise this is. Required; drives the library filter.
/// Postgres: `exercise_category`.
enum ExerciseCategory {
  chest('chest', 'Chest'),
  back('back', 'Back'),
  shoulders('shoulders', 'Shoulders'),
  biceps('biceps', 'Biceps'),
  triceps('triceps', 'Triceps'),
  legs('legs', 'Legs'),
  core('core', 'Core'),
  cardio('cardio', 'Cardio'),
  other('other', 'Other');

  const ExerciseCategory(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static ExerciseCategory fromDb(String value) =>
      values.firstWhere((c) => c.dbValue == value, orElse: () => other);
}

/// A specific muscle. Optional as an exercise's primary muscle, and used for
/// its secondary muscles. Postgres: `muscle_group`.
enum MuscleGroup {
  chest('chest', 'Chest'),
  lats('lats', 'Lats'),
  upperBack('upper_back', 'Upper back'),
  traps('traps', 'Traps'),
  lowerBack('lower_back', 'Lower back'),
  frontDelts('front_delts', 'Front delts'),
  sideDelts('side_delts', 'Side delts'),
  rearDelts('rear_delts', 'Rear delts'),
  biceps('biceps', 'Biceps'),
  triceps('triceps', 'Triceps'),
  forearms('forearms', 'Forearms'),
  abs('abs', 'Abs'),
  obliques('obliques', 'Obliques'),
  hipFlexors('hip_flexors', 'Hip flexors'),
  glutes('glutes', 'Glutes'),
  quads('quads', 'Quads'),
  hamstrings('hamstrings', 'Hamstrings'),
  adductors('adductors', 'Adductors'),
  calves('calves', 'Calves');

  const MuscleGroup(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static MuscleGroup? fromDb(String? value) {
    for (final m in values) {
      if (m.dbValue == value) return m;
    }
    return null;
  }

  /// Local storage for a list of muscles: comma-separated db values, in enum
  /// order, without duplicates (Postgres stores a `muscle_group[]`).
  static String encodeList(Iterable<MuscleGroup> muscles) {
    final set = muscles.toSet();
    return values.where(set.contains).map((m) => m.dbValue).join(',');
  }

  static List<MuscleGroup> decodeList(String encoded) => [
    for (final part in encoded.split(','))
      if (fromDb(part.trim()) case final MuscleGroup m) m,
  ];
}

/// Postgres: `equipment_type`.
enum EquipmentType {
  barbell('barbell', 'Barbell'),
  dumbbell('dumbbell', 'Dumbbell'),
  machine('machine', 'Machine'),
  cable('cable', 'Cable'),
  kettlebell('kettlebell', 'Kettlebell'),
  bodyweight('bodyweight', 'Bodyweight'),
  band('band', 'Band'),
  other('other', 'Other');

  const EquipmentType(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static EquipmentType? fromDb(String? value) {
    for (final e in values) {
      if (e.dbValue == value) return e;
    }
    return null;
  }
}

/// Postgres: `set_type`.
enum SetType {
  warmup('warmup', 'Warm-up'),
  working('working', 'Working');

  const SetType(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static SetType fromDb(String value) => value == 'warmup' ? warmup : working;
}
