import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/error_mapper.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../routing/routes.dart';
import '../../../exercises/presentation/exercise_providers.dart';
import '../../../exercises/presentation/widgets/exercise_tile.dart';
import '../../../workouts/domain/workout.dart';
import '../../../workouts/presentation/workout_providers.dart';
import '../../domain/workout_plan.dart';
import '../plan_providers.dart';
import '../widgets/plan_dialogs.dart';

/// Workouts tab: the user's plans and a way into the exercise library.
class WorkoutsScreen extends ConsumerWidget {
  const WorkoutsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(plansProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Workouts'),
        actions: [
          IconButton(
            tooltip: 'Exercise library',
            icon: const Icon(Icons.menu_book_outlined),
            onPressed: () => context.push(Routes.exercises),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => createPlanFlow(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New plan'),
      ),
      body: SafeArea(
        child: plans.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(
            title: "Couldn't load your plans",
            message: mapError(e).userMessage,
            onRetry: () => ref.invalidate(plansProvider),
          ),
          data: (list) {
            final active = list.where((p) => p.isActive).toList();
            final inactive = list.where((p) => !p.isActive).toList();
            return ListView(
              padding: AppSpacing.screenPadding.copyWith(bottom: 96),
              children: [
                const _HistoryCard(),
                AppSpacing.gapXs,
                const _LibraryCard(),
                AppSpacing.gapLg,
                if (list.isEmpty)
                  EmptyState(
                    icon: Icons.fitness_center_rounded,
                    title: 'No workout plans yet',
                    message:
                        'Create a plan such as Push Day or Full Body, then add exercises '
                        'with their sets, reps, weight and rest time.',
                    action: FilledButton.icon(
                      onPressed: () => createPlanFlow(context, ref),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Create your first plan'),
                    ),
                  ),
                if (active.isNotEmpty) ...[
                  _SectionHeader('Active plans (${active.length})'),
                  for (final p in active) _PlanCard(plan: p),
                ],
                if (inactive.isNotEmpty) ...[
                  AppSpacing.gapMd,
                  _SectionHeader('Inactive plans (${inactive.length})'),
                  for (final p in inactive) _PlanCard(plan: p),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
    child: Text(title, style: context.text.titleMedium),
  );
}

class _HistoryCard extends ConsumerWidget {
  const _HistoryCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref
        .watch(historyProvider)
        .value
        ?.where((h) => h.workout.status == WorkoutStatus.completed)
        .length;
    return Card(
      child: ListTile(
        onTap: () => context.push(Routes.history),
        leading: const Icon(Icons.history_rounded),
        title: const Text('History'),
        subtitle: Text(
          count == null || count == 0
              ? 'Your finished workouts'
              : '$count workout${count == 1 ? '' : 's'} logged · view, edit or delete',
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}

class _LibraryCard extends ConsumerWidget {
  const _LibraryCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(exerciseLibraryProvider).value?.length;
    return Card(
      child: ListTile(
        onTap: () => context.push(Routes.exercises),
        leading: Icon(Icons.menu_book_outlined, color: context.colors.primary),
        title: const Text('Exercise library'),
        subtitle: Text(
          count == null
              ? 'Browse, search and add your own exercises'
              : '$count exercises · browse, search and add your own',
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan});

  final WorkoutPlan plan;

  @override
  Widget build(BuildContext context) {
    final count = plan.exerciseCount;
    final description = plan.description;
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: AppSpacing.md, right: AppSpacing.xxs),
        onTap: () => context.push(Routes.plan(plan.id)),
        title: Row(
          children: [
            Flexible(child: Text(plan.name, overflow: TextOverflow.ellipsis)),
            if (!plan.isActive) ...[AppSpacing.gapXs, const TagChip(label: 'Inactive')],
          ],
        ),
        subtitle: Text(
          [
            if (plan.dayCount > 0) '${plan.dayCount} day${plan.dayCount == 1 ? '' : 's'}',
            count == 0 ? 'No exercises yet' : '$count exercise${count == 1 ? '' : 's'}',
            ?description,
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: PlanMenuButton(plan: plan),
      ),
    );
  }
}
