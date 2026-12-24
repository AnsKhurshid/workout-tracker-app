import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/error_mapper.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/theme_extensions.dart';
import '../../../core/utils/weight_converter.dart';
import '../../../core/widgets/section_card.dart';
import '../../../core/widgets/stat_tile.dart';
import '../../../core/widgets/state_views.dart';
import '../../../routing/routes.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../../profile/presentation/profile_providers.dart';
import '../../progress/presentation/progress_providers.dart';
import '../../workout_plans/presentation/plan_display.dart';
import '../../workout_plans/presentation/plan_providers.dart';
import '../../workouts/domain/workout.dart';
import '../../workouts/presentation/screens/history_screen.dart';
import '../../workouts/presentation/start_workout.dart';
import '../../workouts/presentation/workout_providers.dart';
import '../domain/today_suggestion.dart';

/// Dashboard: today's suggested workout, quick start, this week's numbers
/// and streak, and the most recent workouts.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: AppSpacing.screenPadding,
          children: [
            const _Greeting(),
            AppSpacing.gapLg,
            const _TodayCard(),
            AppSpacing.gapMd,
            SectionCard(
              title: 'Quick start',
              icon: Icons.bolt_rounded,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Start an empty workout and add exercises as you go.',
                    style: context.text.bodyMedium,
                  ),
                  AppSpacing.gapMd,
                  FilledButton.tonalIcon(
                    onPressed: () => startWorkoutFlow(context, ref),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Start empty workout'),
                  ),
                ],
              ),
            ),
            AppSpacing.gapMd,
            const _WeekCard(),
            AppSpacing.gapMd,
            const _RecentCard(),
            AppSpacing.gapXl,
          ],
        ),
      ),
    );
  }
}

/// The next day of the active plan done least recently (open question 2).
class _TodayCard extends ConsumerWidget {
  const _TodayCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(activePlanDetailsProvider).value;
    final history = ref.watch(historyProvider).value;
    final active = ref.watch(plansProvider).value?.where((p) => p.isActive).length ?? 0;
    final suggestion = plans == null || history == null
        ? null
        : TodaySuggestion.choose(plans, [
            for (final h in history)
              if (h.workout.planId != null &&
                  h.workout.endedAt != null &&
                  h.workout.status == WorkoutStatus.completed)
                (
                  planId: h.workout.planId!,
                  planDayId: h.workout.planDayId,
                  endedAt: h.workout.endedAt!,
                ),
          ]);

    if (suggestion == null) {
      return SectionCard(
        title: "Today's workout",
        icon: Icons.today_rounded,
        child: EmptyState(
          compact: true,
          icon: Icons.event_note_outlined,
          title: active == 0 ? 'No plans yet' : 'Nothing to start yet',
          message: active == 0
              ? 'Create a workout plan with days and exercises, and the next day to do will '
                    'show here.'
              : 'Add exercises to a day of one of your active plans.',
          action: OutlinedButton.icon(
            onPressed: () => context.go(Routes.workouts),
            icon: const Icon(Icons.fitness_center_rounded),
            label: Text(active == 0 ? 'Go to Workouts' : 'View plans'),
          ),
        ),
      );
    }

    final day = suggestion.day;
    final names = day.exercises.map((e) => e.exercise.name).join(', ');
    final rest = suggestion.skippedRestDays;
    return SectionCard(
      title: "Today's workout",
      icon: Icons.today_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            suggestion.plan.name,
            style: context.text.labelLarge?.copyWith(color: context.tokens.mutedText),
          ),
          Text(day.label, style: context.text.titleLarge),
          AppSpacing.gapXxs,
          Text(
            '${day.exercises.length} exercise${day.exercises.length == 1 ? '' : 's'} · $names',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.bodyMedium,
          ),
          if (rest.isNotEmpty) ...[
            AppSpacing.gapXs,
            Row(
              children: [
                Icon(Icons.bedtime_outlined, size: 16, color: context.tokens.mutedText),
                AppSpacing.gapXxs,
                Expanded(
                  child: Text(
                    '${rest.map((d) => d.label).join(', ')} '
                    '${rest.length == 1 ? 'is a rest day' : 'are rest days'} in your plan. '
                    'Take it first if you need it.',
                    style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
                  ),
                ),
              ],
            ),
          ],
          AppSpacing.gapXxs,
          Text(
            suggestion.lastDone == null
                ? 'Suggested: you have not done this plan yet.'
                : 'Suggested: the next day of the plan you did least recently.',
            style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
          ),
          AppSpacing.gapMd,
          FilledButton.icon(
            onPressed: () => startWorkoutFlow(context, ref, dayId: day.id),
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text('Start ${day.label}'),
          ),
          TextButton(
            onPressed: () => context.push(Routes.plan(suggestion.plan.id)),
            child: const Text('Choose another day'),
          ),
        ],
      ),
    );
  }
}

/// Workouts and ticked sets this week (Monday to Sunday), and the streak.
class _WeekCard extends ConsumerWidget {
  const _WeekCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(weekSummaryProvider);
    final unit = ref.watch(displayWeightUnitProvider);
    return SectionCard(
      title: 'This week',
      icon: Icons.calendar_view_week_rounded,
      child: summary.when(
        loading: () => const SkeletonBox(width: double.infinity, height: 72),
        error: (e, _) => Text(mapError(e).userMessage),
        data: (s) {
          final tiles = Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              StatTile(label: 'Workouts', value: '${s.week.workouts}', width: 140),
              StatTile(label: 'Sets done', value: '${s.week.completedSets}', width: 140),
              if (s.week.volumeKg > 0)
                StatTile(
                  label: 'Volume',
                  value:
                      '${WeightConverter.format(s.week.volumeKg, unit, maxDecimals: 0)} '
                      '${unit.dbValue}',
                  width: 140,
                ),
              StatTile(
                label: 'Streak',
                value: '${s.streak} week${s.streak == 1 ? '' : 's'}',
                width: 140,
              ),
            ],
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tiles,
              AppSpacing.gapXs,
              Text(
                s.week.workouts == 0
                    ? (s.streak > 0
                          ? 'Do one workout this week to keep your ${s.streak}-week streak.'
                          : 'Finish a workout to start a streak.')
                    : 'Streak: weeks in a row with at least one workout.',
                style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The last three completed workouts.
class _RecentCard extends ConsumerWidget {
  const _RecentCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyProvider).value;
    final unit = ref.watch(displayWeightUnitProvider);
    final now = ref.watch(clockProvider).nowUtc();
    final recent = [
      for (final h in history ?? const <HistoryWorkout>[])
        if (h.workout.status == WorkoutStatus.completed) h,
    ].take(3).toList();
    return SectionCard(
      title: 'Recent activity',
      icon: Icons.history_rounded,
      child: recent.isEmpty
          ? const EmptyState(
              compact: true,
              icon: Icons.history_toggle_off_rounded,
              title: 'Nothing logged yet',
              message: 'Your completed workouts will appear here.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final h in recent) HistoryWorkoutCard(entry: h, unit: unit, now: now),
                TextButton(
                  onPressed: () => context.push(Routes.history),
                  child: const Text('See all history'),
                ),
              ],
            ),
    );
  }
}

class _Greeting extends ConsumerWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final user = ref.watch(currentUserProvider);
    final name = profile.value?.displayName ?? user?.displayName;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _dateLabel(DateTime.now()),
          style: context.text.labelMedium?.copyWith(color: context.tokens.mutedText),
        ),
        AppSpacing.gapXxs,
        if (profile.isLoading && name == null)
          const SkeletonBox(width: 220, height: 32)
        else
          Text(
            name == null || name.isEmpty ? 'Welcome back' : 'Welcome back, $name',
            style: context.text.headlineMedium,
          ),
      ],
    );
  }

  static const _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static String _dateLabel(DateTime date) =>
      '${_weekdays[date.weekday - 1]}, ${date.day} ${_months[date.month - 1]}';
}
