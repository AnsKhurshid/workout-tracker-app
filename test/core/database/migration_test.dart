import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/database/app_database.dart';
import 'package:gym_tracker/core/database/seed/system_exercises.dart';

import 'generated_migrations/schema.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  test('v1 -> v2 creates the plan tables and matches a fresh v2 schema', () async {
    final schema = await verifier.schemaAt(1);
    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 2);
  });

  test('v1 -> v2 keeps existing data and seeds the system exercises', () async {
    final schema = await verifier.schemaAt(1);
    // Data written by the Phase 2 app.
    schema.rawDatabase.execute(
      'INSERT INTO profiles (id, display_name, weight_unit, default_rest_seconds, '
      'auto_start_rest_timer, created_at, updated_at) '
      "VALUES ('u1', 'Sam', 'lbs', 90, 1, '2026-11-02T00:00:00.000Z', '2026-11-02T00:00:00.000Z')",
    );

    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);

    final profile = await db.select(db.profiles).getSingle();
    expect(profile.displayName, 'Sam');
    expect(profile.weightUnit, 'lbs');
    final exercises = await db.select(db.exercises).get();
    expect(exercises, hasLength(SystemExercises.all.length));
    expect(await db.select(db.workoutPlans).get(), isEmpty);
  });
}
