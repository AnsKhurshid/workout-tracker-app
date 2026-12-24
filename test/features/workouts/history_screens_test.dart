import 'package:fl_chart/fl_chart.dart';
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

  /// "PPL": Day 1 Push (bench 2 × 10 @ 60 kg), Day 2 rest, Day 3 Pull (pull-ups).
  Future<void> seedPlan(TestApp app) async {
    final plans = DriftPlanRepository(
      db: app.db,
      outbox: Outbox(app.db, app.clock),
      clock: app.clock,
      ids: const IdGenerator(),
      logger: AppLogger(minLevel: LogLevel.error),
    );
    final id = await plans.createPlan(testUser.id, name: 'PPL');
    final push = (await (app.db.select(
      app.db.planDays,
    )..where((d) => d.planId.equals(id))).getSingle()).id;
    await plans.updateDay(testUser.id, push, name: 'Push', isRestDay: false);
    await plans.addExercise(
      testUser.id,
      push,
      SystemIds.benchPress,
      restSeconds: 0,
      sets: List.filled(2, const PlanSetTemplate(targetReps: 10, targetWeightKg: 60)),
    );
    await plans.addDay(testUser.id, id, name: 'Rest', isRestDay: true);
    final pull = await plans.addDay(testUser.id, id, name: 'Pull');
    await plans.addExercise(testUser.id, pull, SystemIds.pullUp, restSeconds: 0);
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) =>
      tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);

  Future<void> tapTab(WidgetTester tester, String label) async {
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
    await tester.pumpAndSettle();
  }

  /// From Home: start today's suggestion, tick both sets, finish, back home.
  Future<void> doTodaysWorkout(TestApp app, WidgetTester tester) async {
    await tester.tap(find.text('Start Day 1 · Push'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Complete set 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Complete set 2'));
    await tester.pumpAndSettle();
    app.clock.advance(const Duration(minutes: 30));
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Finish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  }

  testWidgets('Home suggests the next day, then counts the week and lists recent activity', (
    tester,
  ) async {
    final app = await pumpSignedIn(tester);
    await seedPlan(app);
    await tester.pumpAndSettle();

    expect(find.text('Day 1 · Push'), findsOneWidget);
    expect(find.text('Suggested: you have not done this plan yet.'), findsOneWidget);
    await doTodaysWorkout(app, tester);

    // Next up is Pull; the rest day in between is mentioned.
    expect(find.text('Day 3 · Pull'), findsOneWidget);
    expect(find.textContaining('Day 2 · Rest is a rest day'), findsOneWidget);

    await scrollTo(tester, find.text('Streak'));
    expect(find.text('1 week'), findsOneWidget);
    expect(find.text('1200 kg'), findsOneWidget); // 2 × 60 × 10
    await scrollTo(tester, find.text('PPL · Push'));
    expect(find.text('PPL · Push'), findsOneWidget);
  });

  testWidgets('history: open a workout, edit it, then delete it', (tester) async {
    final app = await pumpSignedIn(tester);
    await seedPlan(app);
    await tester.pumpAndSettle();
    await doTodaysWorkout(app, tester);

    await tapTab(tester, 'Workouts');
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('PPL · Push'), findsOneWidget);
    expect(find.textContaining('2 sets · 1200 kg'), findsOneWidget);

    await tester.tap(find.text('PPL · Push'));
    await tester.pumpAndSettle();
    expect(find.text('What you did'), findsOneWidget);
    expect(find.text('60×10 · 60×10'), findsOneWidget);

    // Edit: untick set 2 and add a note; the detail updates.
    await tester.tap(find.byTooltip('Edit workout'));
    await tester.pumpAndSettle();
    expect(find.text('Edit workout'), findsOneWidget);
    expect(find.byTooltip('Complete set 1'), findsNothing);
    await tester.tap(find.byTooltip('Mark set 2 not done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add workout notes'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Shoulder felt tight');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    expect(find.text('60×10'), findsOneWidget);
    expect(find.text('Shoulder felt tight'), findsOneWidget);

    // Delete (confirmed): back on an empty history.
    await tester.tap(find.byTooltip('Delete workout'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No workouts yet'), findsOneWidget);
    final row = await app.db.select(app.db.workouts).getSingle();
    expect(row.deletedAt, isNotNull);
  });

  testWidgets('progress: records per exercise and a chart per measure', (tester) async {
    final app = await pumpSignedIn(tester);
    await tapTab(tester, 'Progress');
    expect(find.text('No progress to show yet'), findsOneWidget);

    await tapTab(tester, 'Home');
    await seedPlan(app);
    await tester.pumpAndSettle();
    await doTodaysWorkout(app, tester);

    await tapTab(tester, 'Progress');
    expect(find.text('Barbell Bench Press'), findsOneWidget);
    expect(find.textContaining('Est. 1RM 80 kg'), findsOneWidget); // 60 × (1 + 10/30)
    await tester.tap(find.text('Barbell Bench Press'));
    await tester.pumpAndSettle();
    expect(find.byType(LineChart), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Est. 1RM'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Volume'));
    await tester.pumpAndSettle();
    expect(find.text('1200 kg'), findsWidgets);
  });
}
