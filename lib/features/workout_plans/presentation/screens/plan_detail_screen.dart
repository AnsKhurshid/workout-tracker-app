import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/error_mapper.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../routing/routes.dart';
import '../../../workouts/presentation/start_workout.dart';
import '../../domain/workout_plan.dart';
import '../plan_providers.dart';
import '../widgets/plan_day_menu.dart';
import '../widgets/plan_dialogs.dart';

/// One plan: its days in order (Day 1, Day 2...), each with its exercises.
/// Days can be added, reordered by drag, edited, duplicated, deleted, marked
/// as rest days, and started.
class PlanDetailScreen extends ConsumerStatefulWidget {
  const PlanDetailScreen({super.key, required this.planId});

  final String planId;

  @override
  ConsumerState<PlanDetailScreen> createState() => _PlanDetailScreenState();
}

class _PlanDetailScreenState extends ConsumerState<PlanDetailScreen> {
  /// Order shown right after a drag, until the database reports it back.
  List<PlanDay>? _optimistic;
  bool _deleted = false;

  /// [newIndex] is the moved item's final index (`onReorderItem` semantics).
  Future<void> _reorder(List<PlanDay> days, int oldIndex, int newIndex) async {
    if (oldIndex == newIndex) return;
    final reordered = [...days];
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);
    setState(() => _optimistic = reordered);
    final result = await ref.read(planActionsProvider).reorderDays(widget.planId, [
      for (final d in reordered) d.id,
    ]);
    if (!mounted) return;
    if (result.error != null) {
      setState(() => _optimistic = null);
      showAppSnackBar(context, result.error!, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(planDetailProvider(widget.planId));
    ref.listen(planDetailProvider(widget.planId), (_, next) {
      final fresh = next.value?.days.map((d) => d.id).toList();
      final shown = _optimistic?.map((d) => d.id).toList();
      if (shown != null && fresh != null && _sameOrder(fresh, shown)) {
        setState(() => _optimistic = null);
      }
    });
    final d = detail.value;
    final plan = d?.plan;

    return Scaffold(
      appBar: AppBar(
        title: Text(plan?.name ?? 'Plan'),
        actions: [
          if (plan != null)
            PlanMenuButton(
              plan: plan,
              onDeleted: () {
                setState(() => _deleted = true);
                context.pop();
              },
            ),
        ],
      ),
      floatingActionButton: d == null
          ? null
          : FloatingActionButton.extended(
              heroTag: null,
              onPressed: () => addPlanDayFlow(context, ref, d),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add day'),
            ),
      body: SafeArea(
        child: detail.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(
            title: "Couldn't load this plan",
            message: mapError(e).userMessage,
            onRetry: () => ref.invalidate(planDetailProvider(widget.planId)),
          ),
          data: (d) {
            if (d == null) {
              return _deleted
                  ? const SizedBox.shrink()
                  : const Center(
                      child: EmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'Plan not found',
                        message: 'It may have been deleted.',
                      ),
                    );
            }
            // Positions follow the shown order, so "Day N" updates at once.
            final days = [
              for (final (i, day) in (_optimistic ?? d.days).indexed)
                PlanDay(
                  id: day.id,
                  planId: day.planId,
                  name: day.name,
                  position: i,
                  isRestDay: day.isRestDay,
                  notes: day.notes,
                  exercises: day.exercises,
                ),
            ];
            return _PlanBody(detail: d, days: days, onReorder: _reorder);
          },
        ),
      ),
    );
  }

  static bool _sameOrder(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _PlanBody extends ConsumerWidget {
  const _PlanBody({required this.detail, required this.days, required this.onReorder});

  final PlanDetail detail;
  final List<PlanDay> days;
  final void Function(List<PlanDay> days, int oldIndex, int newIndex) onReorder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = detail.plan;
    final rest = days.where((d) => d.isRestDay).length;

    final header = Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!plan.isActive) ...[
            const FormMessageBanner(
              message: 'This plan is inactive. Activate it from the menu to use it again.',
              isError: false,
            ),
            AppSpacing.gapSm,
          ],
          if (plan.description != null) ...[
            Text(plan.description!, style: context.text.bodyLarge),
            AppSpacing.gapSm,
          ],
          if (days.isNotEmpty)
            Text(
              '${days.length} day${days.length == 1 ? '' : 's'}'
              '${rest == 0 ? '' : ' ($rest rest)'}'
              '${days.length > 1 ? ' · drag the handle to reorder' : ''}',
              style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
            ),
        ],
      ),
    );

    if (days.isEmpty) {
      return ListView(
        padding: AppSpacing.screenPadding,
        children: [
          header,
          EmptyState(
            icon: Icons.calendar_view_day_outlined,
            title: 'No days yet',
            message: 'Add days like "Push", "Pull" and "Legs", then add exercises to each day.',
            action: FilledButton.icon(
              onPressed: () => addPlanDayFlow(context, ref, detail),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add day'),
            ),
          ),
        ],
      );
    }

    return ReorderableListView.builder(
      padding: AppSpacing.screenPadding.copyWith(bottom: 96),
      header: header,
      buildDefaultDragHandles: false,
      itemCount: days.length,
      onReorderItem: (oldIndex, newIndex) => onReorder(days, oldIndex, newIndex),
      itemBuilder: (context, i) {
        final day = days[i];
        return _DayCard(key: ValueKey(day.id), day: day, index: i, planId: plan.id);
      },
    );
  }
}

class _DayCard extends ConsumerWidget {
  const _DayCard({super.key, required this.day, required this.index, required this.planId});

  final PlanDay day;
  final int index;
  final String planId;

  String get _summary {
    if (day.isRestDay) return 'Rest day';
    final count = day.exercises.length;
    if (count == 0) return 'No exercises yet';
    final names = day.exercises.map((e) => e.exercise.name).join(', ');
    return '$count exercise${count == 1 ? '' : 's'} · $names';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: AppSpacing.xs, right: AppSpacing.xxs),
        onTap: () => context.push(Routes.planDay(planId, day.id)),
        leading: ReorderableDragStartListener(
          index: index,
          child: Semantics(
            label: 'Reorder ${day.label}',
            child: const Padding(
              padding: EdgeInsets.all(AppSpacing.xs),
              child: Icon(Icons.drag_indicator_rounded),
            ),
          ),
        ),
        title: Row(
          children: [
            Flexible(child: Text(day.label, overflow: TextOverflow.ellipsis)),
            if (day.isRestDay) ...[
              AppSpacing.gapXs,
              Icon(Icons.bedtime_outlined, size: 18, color: context.tokens.mutedText),
            ],
          ],
        ),
        subtitle: Text(_summary, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (day.canStart)
              IconButton(
                tooltip: 'Start ${day.label}',
                icon: const Icon(Icons.play_circle_fill_rounded),
                color: context.colors.primary,
                onPressed: () => startWorkoutFlow(context, ref, dayId: day.id),
              ),
            PlanDayMenuButton(day: day),
          ],
        ),
      ),
    );
  }
}
