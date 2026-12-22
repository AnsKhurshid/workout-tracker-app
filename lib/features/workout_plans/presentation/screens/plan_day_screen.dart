import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/error_mapper.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/duration_format.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../routing/routes.dart';
import '../../../workouts/presentation/start_workout.dart';
import '../../domain/plan_formatting.dart';
import '../../domain/workout_plan.dart';
import '../plan_display.dart';
import '../plan_providers.dart';
import '../widgets/plan_day_menu.dart';

/// One day of a plan: its exercises in order, with add, remove and
/// drag-to-reorder, and Start workout. A rest day shows no exercises.
class PlanDayScreen extends ConsumerStatefulWidget {
  const PlanDayScreen({super.key, required this.planId, required this.dayId});

  final String planId;
  final String dayId;

  @override
  ConsumerState<PlanDayScreen> createState() => _PlanDayScreenState();
}

class _PlanDayScreenState extends ConsumerState<PlanDayScreen> {
  /// Order shown right after a drag, until the database reports it back.
  List<PlanExerciseItem>? _optimistic;
  bool _deleted = false;

  Future<void> _addExercise() async {
    final exerciseId = await context.push<String>(
      Routes.planDayAddExercise(widget.planId, widget.dayId),
    );
    if (exerciseId == null || !mounted) return;
    final result = await ref
        .read(planActionsProvider)
        .addExercise(widget.dayId, exerciseId, restSeconds: ref.read(defaultRestSecondsProvider));
    if (!mounted) return;
    if (result.error != null) showAppSnackBar(context, result.error!, isError: true);
  }

  /// [newIndex] is the moved item's final index (`onReorderItem` semantics).
  Future<void> _reorder(List<PlanExerciseItem> items, int oldIndex, int newIndex) async {
    if (oldIndex == newIndex) return;
    final reordered = [...items];
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);
    setState(() => _optimistic = reordered);
    final result = await ref.read(planActionsProvider).reorder(widget.dayId, [
      for (final i in reordered) i.id,
    ]);
    if (!mounted) return;
    if (result.error != null) {
      setState(() => _optimistic = null);
      showAppSnackBar(context, result.error!, isError: true);
    }
  }

  Future<void> _remove(PlanExerciseItem item) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove ${item.exercise.name}?',
      message:
          'It will be removed from this day with its sets. The exercise stays in your library.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final result = await ref.read(planActionsProvider).removeExercise(item.id);
    if (!mounted) return;
    showAppSnackBar(
      context,
      result.error ?? '${item.exercise.name} removed',
      isError: result.error != null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(planDetailProvider(widget.planId));
    ref.listen(planDetailProvider(widget.planId), (_, next) {
      final fresh = next.value?.day(widget.dayId)?.exercises.map((e) => e.id).toList();
      final shown = _optimistic?.map((e) => e.id).toList();
      if (shown != null && fresh != null && _sameOrder(fresh, shown)) {
        setState(() => _optimistic = null);
      }
    });
    final plan = detail.value?.plan;
    final day = detail.value?.day(widget.dayId);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(day?.label ?? 'Day', overflow: TextOverflow.ellipsis),
            if (plan != null)
              Text(
                plan.name,
                style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        actions: [
          if (day != null)
            PlanDayMenuButton(
              day: day,
              onDeleted: () {
                setState(() => _deleted = true);
                context.pop();
              },
            ),
        ],
      ),
      floatingActionButton: day == null || day.isRestDay
          ? null
          : FloatingActionButton.extended(
              heroTag: null,
              onPressed: _addExercise,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add exercise'),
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
            final day = d?.day(widget.dayId);
            if (d == null || day == null) {
              return _deleted
                  ? const SizedBox.shrink()
                  : const Center(
                      child: EmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'Day not found',
                        message: 'It may have been deleted.',
                      ),
                    );
            }
            return _DayBody(
              detail: d,
              day: day,
              items: _optimistic ?? day.exercises,
              onAdd: _addExercise,
              onReorder: _reorder,
              onRemove: _remove,
            );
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

class _DayBody extends ConsumerWidget {
  const _DayBody({
    required this.detail,
    required this.day,
    required this.items,
    required this.onAdd,
    required this.onReorder,
    required this.onRemove,
  });

  final PlanDetail detail;
  final PlanDay day;
  final List<PlanExerciseItem> items;
  final VoidCallback onAdd;
  final void Function(List<PlanExerciseItem> items, int oldIndex, int newIndex) onReorder;
  final void Function(PlanExerciseItem item) onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unit = ref.watch(displayWeightUnitProvider);
    final plan = detail.plan;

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
          if (day.notes != null) ...[
            Text(day.notes!, style: context.text.bodyLarge),
            AppSpacing.gapSm,
          ],
          if (items.isNotEmpty) ...[
            FilledButton.icon(
              onPressed: () => startWorkoutFlow(context, ref, dayId: day.id),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Start workout'),
            ),
            AppSpacing.gapSm,
          ],
          if (items.isNotEmpty)
            Text(
              '${items.length} exercise${items.length == 1 ? '' : 's'} · '
              'drag the handle to reorder',
              style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
            ),
        ],
      ),
    );

    if (day.isRestDay) {
      return ListView(
        padding: AppSpacing.screenPadding,
        children: [
          header,
          const EmptyState(
            icon: Icons.bedtime_outlined,
            title: 'Rest day',
            message:
                'Recover and come back stronger. To train on this day, open the menu, '
                'choose Edit day and turn off Rest day.',
          ),
        ],
      );
    }

    if (items.isEmpty) {
      return ListView(
        padding: AppSpacing.screenPadding,
        children: [
          header,
          EmptyState(
            icon: Icons.playlist_add_rounded,
            title: 'No exercises yet',
            message: 'Add exercises from the library, then set their sets, reps, weight and rest.',
            action: FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add exercise'),
            ),
          ),
        ],
      );
    }

    return ReorderableListView.builder(
      padding: AppSpacing.screenPadding.copyWith(bottom: 96),
      header: header,
      buildDefaultDragHandles: false,
      itemCount: items.length,
      onReorderItem: (oldIndex, newIndex) => onReorder(items, oldIndex, newIndex),
      itemBuilder: (context, i) {
        final item = items[i];
        return Card(
          key: ValueKey(item.id),
          margin: const EdgeInsets.only(bottom: AppSpacing.xs),
          child: ListTile(
            contentPadding: const EdgeInsets.only(left: AppSpacing.xs, right: AppSpacing.xxs),
            onTap: () => context.push(Routes.planExercise(plan.id, item.id)),
            leading: ReorderableDragStartListener(
              index: i,
              child: Semantics(
                label: 'Reorder ${item.exercise.name}',
                child: const Padding(
                  padding: EdgeInsets.all(AppSpacing.xs),
                  child: Icon(Icons.drag_indicator_rounded),
                ),
              ),
            ),
            title: Text(item.exercise.name),
            subtitle: Text(
              '${describeSets(item.sets, unit, weighted: item.exercise.usesExternalWeight)}'
              ' · Rest ${formatRest(item.restSeconds)}'
              '${item.notes == null ? '' : '\n${item.notes}'}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: PopupMenuButton<String>(
              tooltip: 'Exercise options',
              onSelected: (value) => value == 'edit'
                  ? context.push(Routes.planExercise(plan.id, item.id))
                  : onRemove(item),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'edit',
                  child: ListTile(leading: Icon(Icons.tune_rounded), title: Text('Edit sets')),
                ),
                PopupMenuItem(
                  value: 'remove',
                  child: ListTile(
                    leading: Icon(Icons.remove_circle_outline_rounded),
                    title: Text('Remove from plan'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
