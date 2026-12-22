import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/action_result.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../routing/routes.dart';
import '../../domain/workout_plan.dart';
import '../plan_providers.dart';
import 'plan_dialogs.dart';

/// Adds a day to [planId] via the day dialog ("Day N" suggested).
Future<void> addPlanDayFlow(BuildContext context, WidgetRef ref, PlanDetail plan) async {
  final input = await showPlanDayDialog(
    context,
    title: 'Add day',
    confirmLabel: 'Add',
    name: 'Day ${plan.days.length + 1}',
  );
  if (input == null || !context.mounted) return;
  final actions = ref.read(planActionsProvider);
  final result = await actions.addDay(plan.plan.id, name: input.name, isRestDay: input.isRestDay);
  if (result case ActionSuccess(:final value)) {
    final notes = input.notes?.trim() ?? '';
    if (notes.isNotEmpty) {
      await actions.updateDay(value, name: input.name, notes: notes, isRestDay: input.isRestDay);
    }
  }
  if (!context.mounted) return;
  if (result.error != null) showAppSnackBar(context, result.error!, isError: true);
}

enum _DayAction { edit, duplicate, delete }

/// Edit, duplicate or delete one day. [onDeleted] runs after a delete.
class PlanDayMenuButton extends ConsumerWidget {
  const PlanDayMenuButton({super.key, required this.day, this.onDeleted});

  final PlanDay day;
  final VoidCallback? onDeleted;

  Future<void> _handle(BuildContext context, WidgetRef ref, _DayAction action) async {
    final actions = ref.read(planActionsProvider);
    switch (action) {
      case _DayAction.edit:
        final input = await showPlanDayDialog(
          context,
          title: 'Edit day',
          confirmLabel: 'Save',
          name: day.name,
          notes: day.notes,
          isRestDay: day.isRestDay,
        );
        if (input == null || !context.mounted) return;
        final count = day.exercises.length;
        if (input.isRestDay && !day.isRestDay && count > 0) {
          final confirmed = await showConfirmDialog(
            context,
            title: 'Make ${day.label} a rest day?',
            message:
                'Its $count exercise${count == 1 ? '' : 's'} will be removed from this day. '
                'Workouts you already logged are not affected.',
            confirmLabel: 'Make rest day',
            destructive: true,
          );
          if (!confirmed || !context.mounted) return;
        }
        final result = await actions.updateDay(
          day.id,
          name: input.name,
          notes: input.notes,
          isRestDay: input.isRestDay,
        );
        if (context.mounted && result.error != null) {
          showAppSnackBar(context, result.error!, isError: true);
        }
      case _DayAction.duplicate:
        final result = await actions.duplicateDay(day.id);
        if (!context.mounted) return;
        switch (result) {
          case ActionSuccess(:final value):
            showAppSnackBar(context, 'Day duplicated');
            await context.push(Routes.planDay(day.planId, value));
          case _:
            showAppSnackBar(context, result.error ?? 'Something went wrong.', isError: true);
        }
      case _DayAction.delete:
        final confirmed = await showConfirmDialog(
          context,
          title: 'Delete ${day.label}?',
          message:
              'The day and its exercise settings will be deleted, and later days move up. '
              'Workouts you already logged are not affected.',
          confirmLabel: 'Delete',
          destructive: true,
        );
        if (!confirmed || !context.mounted) return;
        final result = await actions.deleteDay(day.id);
        if (!context.mounted) return;
        if (result.error != null) {
          showAppSnackBar(context, result.error!, isError: true);
        } else {
          showAppSnackBar(context, 'Day deleted');
          onDeleted?.call();
        }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<_DayAction>(
      tooltip: 'Day options',
      onSelected: (action) => _handle(context, ref, action),
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: _DayAction.edit,
          child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Edit day')),
        ),
        PopupMenuItem(
          value: _DayAction.duplicate,
          child: ListTile(leading: Icon(Icons.copy_rounded), title: Text('Duplicate')),
        ),
        PopupMenuItem(
          value: _DayAction.delete,
          child: ListTile(leading: Icon(Icons.delete_outline_rounded), title: Text('Delete')),
        ),
      ],
    );
  }
}
