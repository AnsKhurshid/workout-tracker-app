import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/authentication/domain/auth_status.dart';

import '../../helpers/fakes.dart';
import '../../helpers/test_app.dart';

void main() {
  Future<TestApp> pumpSignedIn(WidgetTester tester) => pumpTestApp(
    tester,
    auth: FakeAuthRepository(const Authenticated(testUser)),
    remote: FakeProfileRemote()
      ..rows[testUser.id] = remoteProfile(displayName: 'Sam', updatedAt: DateTime.utc(2026, 10, 1)),
  );

  /// Scrolls the page (the outermost scrollable) until [finder] shows, then taps it.
  Future<void> tapAfterScrolling(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(finder);
  }

  Future<void> openWorkoutsTab(WidgetTester tester) async {
    await tester.tap(
      find.descendant(of: find.byType(NavigationBar), matching: find.text('Workouts')),
    );
    await tester.pumpAndSettle();
  }

  Future<void> createPlan(WidgetTester tester, String name) async {
    await tester.tap(find.text('New plan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Plan name'), name);
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();
  }

  /// Opens a day from the plan screen.
  Future<void> openDay(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> addExercise(WidgetTester tester, String search, String name) async {
    await tester.tap(find.text('Add exercise').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, search);
    await tester.pumpAndSettle();
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
  }

  testWidgets('create a plan, add an exercise and set its sets, weight and rest', (tester) async {
    final app = await pumpSignedIn(tester);
    await openWorkoutsTab(tester);
    expect(find.text('No workout plans yet'), findsOneWidget);
    expect(find.text('58 exercises · browse, search and add your own'), findsOneWidget);

    await createPlan(tester, 'Push Day');
    // A new plan starts with "Day 1".
    expect(find.text('Day 1'), findsOneWidget);
    expect(find.text('No exercises yet'), findsOneWidget);
    await openDay(tester, 'Day 1');
    expect(find.text('No exercises yet'), findsOneWidget);

    await addExercise(tester, 'bench', 'Barbell Bench Press');
    expect(find.text('Barbell Bench Press'), findsOneWidget);
    expect(find.textContaining('3 × 10 · Rest 1:30'), findsOneWidget);

    // Edit the set template with Quick fill, change rest and add a warm-up.
    await tester.tap(find.text('Barbell Bench Press'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quick fill'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Sets'), '4');
    await tester.enterText(find.widgetWithText(TextFormField, 'Reps (optional)'), '8');
    await tester.enterText(find.widgetWithText(TextFormField, 'Weight in kg (optional)'), '60');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More rest').first);
    await tester.pumpAndSettle();
    expect(find.text('1:45'), findsOneWidget);
    // First set becomes a warm-up.
    await tester.tap(find.text('1').first);
    await tester.pumpAndSettle();
    expect(find.text('W'), findsOneWidget);

    await tapAfterScrolling(tester, find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining('1 warm-up + 3 × 8 @ 60 kg · Rest 1:45'), findsOneWidget);

    final sets = await (app.db.select(
      app.db.planExerciseSets,
    )..where((s) => s.deletedAt.isNull())).get();
    expect(sets, hasLength(4));
    expect(sets.where((s) => s.setType == 'warmup'), hasLength(1));
    expect(sets.every((s) => s.targetWeightKg == 60 && s.targetReps == 8), isTrue);
    final queued = await app.db.select(app.db.syncOutbox).get();
    expect(queued.map((e) => e.entityTable).toSet(), {
      'workout_plans',
      'plan_days',
      'plan_exercises',
      'plan_exercise_sets',
    });
  });

  testWidgets('leaving the set editor with unsaved changes asks first', (tester) async {
    await pumpSignedIn(tester);
    await openWorkoutsTab(tester);
    await createPlan(tester, 'Legs');
    await openDay(tester, 'Day 1');
    await addExercise(tester, 'squat', 'Back Squat');
    await tester.tap(find.text('Back Squat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add set'));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 × 10'), findsOneWidget);
  });

  testWidgets('duplicate, deactivate and delete from the plan menu', (tester) async {
    final app = await pumpSignedIn(tester);
    await openWorkoutsTab(tester);
    await createPlan(tester, 'Pull Day');
    await openDay(tester, 'Day 1');
    await addExercise(tester, 'pull-up', 'Pull-Up');
    // Bodyweight exercises show no weight column.
    expect(find.textContaining('3 × 10 · Rest'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Plan options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    expect(find.text('Pull Day (copy)'), findsOneWidget);
    expect(find.text('1 exercise · Pull-Up'), findsOneWidget);

    // Deactivate the copy.
    await tester.tap(find.byTooltip('Plan options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deactivate'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This plan is inactive'), findsOneWidget);

    // Delete it (confirmed); we return to the list.
    await tester.tap(find.byTooltip('Plan options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Pull Day (copy)?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    // Back on the plan, then the list shows only the original.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Active plans (1)'), findsOneWidget);
    expect(find.text('Pull Day'), findsOneWidget);
    expect(find.text('Pull Day (copy)'), findsNothing);
    final rows = await app.db.select(app.db.workoutPlans).get();
    expect(rows, hasLength(2), reason: 'deleted plan is kept as a tombstone for sync');
  });

  testWidgets('library: search, filter, read-only system exercise, create a custom one', (
    tester,
  ) async {
    final app = await pumpSignedIn(tester);
    await openWorkoutsTab(tester);
    await tester.tap(find.text('Exercise library'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'Chest'));
    await tester.pumpAndSettle();
    expect(find.text('Barbell Bench Press'), findsOneWidget);
    expect(find.text('Deadlift'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'deadlift');
    await tester.pumpAndSettle();
    expect(find.text('Romanian Deadlift'), findsOneWidget);
    await tester.tap(find.text('Deadlift'));
    await tester.pumpAndSettle();
    expect(find.text('Built-in exercise'), findsOneWidget);
    expect(find.text('Lower back'), findsOneWidget);
    expect(find.byTooltip('Edit'), findsNothing);
    expect(find.byTooltip('Delete'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Create a custom exercise whose name clashes with a built-in one.
    await tester.enterText(find.byType(TextField).first, '');
    await tester.tap(find.text('New exercise'));
    await tester.pumpAndSettle();
    await tapAfterScrolling(tester, find.widgetWithText(FilledButton, 'Create exercise'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Enter a name.'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Enter a name.'), findsOneWidget);
    expect(find.text('Choose a category.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'deadlift');
    await tester.scrollUntilVisible(
      find.text('Category'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Legs').last);
    await tester.pumpAndSettle();
    await tapAfterScrolling(tester, find.widgetWithText(FilledButton, 'Create exercise'));
    await tester.pumpAndSettle();
    expect(find.text('Name already used'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.widgetWithText(TextFormField, 'Name'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Trap Bar Deadlift');
    await tapAfterScrolling(tester, find.widgetWithText(FilledButton, 'Create exercise'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'My exercises'));
    await tester.pumpAndSettle();
    expect(find.text('Trap Bar Deadlift'), findsOneWidget);
    expect(find.text('Custom'), findsOneWidget);

    final custom = await (app.db.select(
      app.db.exercises,
    )..where((e) => e.ownerId.equals(testUser.id))).getSingle();
    expect(custom.category, 'legs');
    expect(custom.primaryMuscleGroup, isNull);
  });

  testWidgets('days: add a rest day, rename, reorder by menu, start from a day', (tester) async {
    final app = await pumpSignedIn(tester);
    await openWorkoutsTab(tester);
    await createPlan(tester, 'PPL');

    // Rename Day 1 to "Push" and add an exercise.
    await tester.tap(find.byTooltip('Day options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit day'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Day name'), 'Push');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Day 1 · Push'), findsOneWidget);
    await openDay(tester, 'Day 1 · Push');
    await addExercise(tester, 'bench', 'Barbell Bench Press');
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Add a rest day.
    await tester.tap(find.text('Add day'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Day 2'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Day name'), 'Recovery');
    await tester.tap(find.text('Rest day'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.text('Day 2 · Recovery'), findsOneWidget);
    expect(find.text('Rest day'), findsOneWidget);
    expect(find.text('2 days (1 rest) · drag the handle to reorder'), findsOneWidget);
    // Only the training day can be started.
    expect(find.byTooltip('Start Day 1 · Push'), findsOneWidget);
    expect(find.byTooltip('Start Day 2 · Recovery'), findsNothing);

    // The rest day screen explains itself and offers no exercises.
    await openDay(tester, 'Day 2 · Recovery');
    expect(find.text('Rest day'), findsOneWidget);
    expect(find.text('Add exercise'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Start the Push day from the plan.
    await tester.tap(find.byTooltip('Start Day 1 · Push'));
    await tester.pumpAndSettle();
    expect(find.text('PPL · Push'), findsOneWidget);
    expect(find.text('Barbell Bench Press'), findsOneWidget);
    final workout = await app.db.select(app.db.workouts).getSingle();
    expect(workout.planDayId, isNotNull);
  });

  testWidgets('delete a day from its screen', (tester) async {
    final app = await pumpSignedIn(tester);
    await openWorkoutsTab(tester);
    await createPlan(tester, 'PPL');
    await tester.tap(find.text('Add day'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.text('Day 2'), findsOneWidget);

    await openDay(tester, 'Day 1');
    await tester.tap(find.byTooltip('Day options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Day 1?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    // Back on the plan: the old Day 2 is now Day 1.
    expect(find.text('Day 1'), findsOneWidget);
    expect(find.text('Day 2'), findsNothing);
    final live = await (app.db.select(app.db.planDays)..where((d) => d.deletedAt.isNull())).get();
    expect(live.single.position, 0);
  });
}
