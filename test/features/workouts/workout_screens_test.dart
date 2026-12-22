import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/logging/app_logger.dart';
import 'package:gym_tracker/core/services/id_generator.dart';
import 'package:gym_tracker/core/sync/outbox.dart';
import 'package:gym_tracker/features/authentication/domain/auth_status.dart';
import 'package:gym_tracker/features/workout_plans/data/drift_plan_repository.dart';
import 'package:gym_tracker/features/workout_plans/domain/workout_plan.dart';

import '../../helpers/fakes.dart';
import '../../helpers/repositories.dart';
import '../../helpers/test_app.dart';

void main() {
  Future<TestApp> pumpSignedIn(WidgetTester tester) => pumpTestApp(
    tester,
    auth: FakeAuthRepository(const Authenticated(testUser)),
    remote: FakeProfileRemote()
      ..rows[testUser.id] = remoteProfile(displayName: 'Sam', updatedAt: DateTime.utc(2026, 10, 1)),
  );

  /// Creates "Push Day" with Barbell Bench Press 3 × 10 @ 60 kg, rest 90 s.
  Future<void> seedPlan(TestApp app) async {
    final plans = DriftPlanRepository(
      db: app.db,
      outbox: Outbox(app.db, app.clock),
      clock: app.clock,
      ids: const IdGenerator(),
      logger: AppLogger(minLevel: LogLevel.error),
    );
    final id = await plans.createPlan(testUser.id, name: 'Push Day');
    final day = await (app.db.select(
      app.db.planDays,
    )..where((d) => d.planId.equals(id))).getSingle();
    await plans.addExercise(
      testUser.id,
      day.id,
      SystemIds.benchPress,
      restSeconds: 90,
      sets: List.filled(3, const PlanSetTemplate(targetReps: 10, targetWeightKg: 60)),
    );
  }

  Future<void> tapTab(WidgetTester tester, String label) async {
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
    await tester.pumpAndSettle();
  }

  testWidgets('start from a plan, log sets, rest timer, finish and see the summary', (
    tester,
  ) async {
    final app = await pumpSignedIn(tester);
    await seedPlan(app);
    await tapTab(tester, 'Workouts');
    await tester.tap(find.text('Push Day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Day 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();

    // Active workout: plan targets are offered as hints.
    expect(find.text('Barbell Bench Press'), findsOneWidget);
    expect(find.text('First time doing this exercise'), findsOneWidget);
    expect(find.byTooltip('Complete set 1'), findsOneWidget);

    // Tick set 1 without typing: the suggestion (60 × 10) is logged.
    await tester.tap(find.byTooltip('Complete set 1'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Mark set 1 not done'), findsOneWidget);
    expect(find.text('Rest 01:30'), findsOneWidget);
    expect(app.notifier.pending, app.clock.current.add(const Duration(seconds: 90)));

    // Type 8 reps for set 2 and tick it.
    await tester.enterText(find.byType(TextField).at(3), '8');
    await tester.tap(find.byTooltip('Complete set 2'));
    await tester.pumpAndSettle();

    // Skip the rest timer.
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Rest 01:30'), findsNothing);
    expect(app.notifier.pending, isNull);

    final sets = await (app.db.select(
      app.db.workoutSets,
    )..orderBy([(s) => OrderingTerm.asc(s.position)])).get();
    expect(sets.map((s) => (s.isCompleted, s.weightKg, s.reps)), [
      (true, 60.0, 10),
      (true, 60.0, 8),
      (false, null, null),
    ]);

    // Finish: one set is not ticked.
    app.clock.advance(const Duration(minutes: 30));
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.textContaining("1 set isn't ticked"), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Finish'));
    await tester.pumpAndSettle();

    expect(find.text('Workout complete'), findsOneWidget);
    expect(find.text('30:00'), findsOneWidget);
    expect(find.text('1080 kg'), findsOneWidget); // 60×10 + 60×8
    expect(find.text('60×10 · 60×8'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Resume'), findsNothing);
    final workout = await app.db.select(app.db.workouts).getSingle();
    expect(workout.status, 'completed');
  });

  testWidgets('quick start, add an exercise, leave and resume, then discard', (tester) async {
    final app = await pumpSignedIn(tester);
    await tester.tap(find.text('Start empty workout'));
    await tester.pumpAndSettle();
    expect(find.text('Quick workout'), findsOneWidget);
    expect(find.text('No exercises yet'), findsOneWidget);

    await tester.tap(find.text('Add exercise'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'pull-up');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pull-Up'));
    await tester.pumpAndSettle();
    expect(find.text('Pull-Up'), findsOneWidget);
    expect(find.byTooltip('Complete set 3'), findsOneWidget);
    // Bodyweight: no weight column.
    expect(find.text('KG'), findsNothing);

    // Leave the workout: the resume bar shows on the tabs.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Resume'), findsOneWidget);
    await tapTab(tester, 'Profile');
    expect(find.text('Resume'), findsOneWidget);
    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    expect(find.text('Pull-Up'), findsOneWidget);

    // Starting another workout offers to resume this one.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapTab(tester, 'Home');
    await tester.tap(find.text('Start empty workout'));
    await tester.pumpAndSettle();
    expect(find.text('Workout in progress'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Resume'));
    await tester.pumpAndSettle();

    // Discard (confirmed): kept as abandoned.
    await tester.tap(find.byTooltip('Workout options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Resume'), findsNothing);
    final workout = await app.db.select(app.db.workouts).getSingle();
    expect(workout.status, 'abandoned');
  });

  testWidgets('a rest timer survives the app being reopened', (tester) async {
    final app = await pumpSignedIn(tester);
    await seedPlan(app);
    await tapTab(tester, 'Workouts');
    await tester.tap(find.text('Push Day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Day 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Complete set 1'));
    await tester.pumpAndSettle();

    final stored = await (app.db.select(
      app.db.appSettings,
    )..where((s) => s.key.equals('rest_timer:${testUser.id}'))).getSingleOrNull();
    expect(stored, isNotNull, reason: 'timer is persisted, so a restart restores it');
    expect(stored!.value, contains('endsAt'));
  });
}
