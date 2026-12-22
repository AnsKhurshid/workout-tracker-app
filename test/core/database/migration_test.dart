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

  test('v3 -> v4 adds plan days and matches a fresh v4 schema', () async {
    final schema = await verifier.schemaAt(3);
    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 4);
  });

  test('v1 -> v4 and v2 -> v4 match a fresh v4 schema', () async {
    for (final from in [1, 2]) {
      final schema = await verifier.schemaAt(from);
      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 4);
      await db.close();
    }
  });

  test('v3 -> v4 moves existing plan exercises into "Day 1" and keeps workouts', () async {
    final schema = await verifier.schemaAt(3);
    const t = "'2026-12-01T00:00:00.000Z'";
    final raw = schema.rawDatabase;
    raw.execute(
      'INSERT INTO workout_plans (id, user_id, name, is_active, created_at, updated_at) VALUES '
      "('p1', 'u1', 'Push Day', 1, $t, $t), ('p2', 'u1', 'Empty', 1, $t, $t)",
    );
    raw.execute(
      'INSERT INTO plan_exercises (id, user_id, plan_id, exercise_id, position, rest_seconds, '
      'created_at, updated_at) VALUES '
      "('e1', 'u1', 'p1', 'x1', 0, 90, $t, $t), ('e2', 'u1', 'p1', 'x2', 1, 120, $t, $t)",
    );
    raw.execute(
      'INSERT INTO workouts (id, user_id, plan_id, name, status, started_at, created_at, '
      "updated_at) VALUES ('w1', 'u1', 'p1', 'Push Day', 'in_progress', $t, $t, $t)",
    );

    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    final days = await db.select(db.planDays).get();
    expect(days.map((d) => (d.planId, d.name, d.position, d.isRestDay)), [
      ('p1', 'Day 1', 0, false),
    ]);
    final items = await (db.select(
      db.planExercises,
    )..orderBy([(e) => OrderingTerm(expression: e.position)])).get();
    expect(items.map((e) => (e.id, e.planDayId, e.restSeconds)), [
      ('e1', days.single.id, 90),
      ('e2', days.single.id, 120),
    ]);
    final workout = await db.select(db.workouts).getSingle();
    expect((workout.name, workout.planDayId), ('Push Day', null));
    final queued = await db.select(db.syncOutbox).get();
    expect(queued.map((q) => (q.entityTable, q.recordId)), [('plan_days', days.single.id)]);
  });

  test('v2 -> latest keeps existing plans', () async {
    final schema = await verifier.schemaAt(2);
    schema.rawDatabase.execute(
      'INSERT INTO workout_plans (id, user_id, name, is_active, created_at, updated_at) '
      "VALUES ('p1', 'u1', 'Push Day', 1, '2026-12-01T00:00:00.000Z', '2026-12-01T00:00:00.000Z')",
    );
    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    final plan = await db.select(db.workoutPlans).getSingle();
    expect(plan.name, 'Push Day');
    expect(await db.select(db.workouts).get(), isEmpty);
  });

  test('v1 -> latest keeps existing data and seeds the system exercises', () async {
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
