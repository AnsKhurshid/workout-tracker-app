import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/action_result.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../routing/routes.dart';
import '../../domain/plan_validators.dart';
import '../../domain/workout_plan.dart';
import '../plan_providers.dart';

/// Name and description entered in the plan details dialog.
typedef PlanDetailsInput = ({String name, String? description});

/// Asks for a plan's name and description. Null if cancelled.
Future<PlanDetailsInput?> showPlanDetailsDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String? name,
  String? description,
}) => showDialog<PlanDetailsInput>(
  context: context,
  builder: (_) => _PlanDetailsDialog(
    title: title,
    confirmLabel: confirmLabel,
    name: name,
    description: description,
  ),
);

class _PlanDetailsDialog extends StatefulWidget {
  const _PlanDetailsDialog({
    required this.title,
    required this.confirmLabel,
    this.name,
    this.description,
  });

  final String title;
  final String confirmLabel;
  final String? name;
  final String? description;

  @override
  State<_PlanDetailsDialog> createState() => _PlanDetailsDialogState();
}

class _PlanDetailsDialogState extends State<_PlanDetailsDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);
  late final _description = TextEditingController(text: widget.description);

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop((name: _name.text, description: _description.text));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                maxLength: AppConstants.nameMaxLength,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Plan name',
                  hintText: 'e.g. Push Day',
                ),
                validator: PlanValidators.name,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _description,
                minLines: 1,
                maxLines: 3,
                maxLength: AppConstants.longTextMaxLength,
                decoration: const InputDecoration(labelText: 'Description (optional)'),
                validator: PlanValidators.longText,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}

/// What the day dialog returns.
typedef PlanDayInput = ({String name, String? notes, bool isRestDay});

/// Asks for a day's name, notes and whether it is a rest day. Null if
/// cancelled.
Future<PlanDayInput?> showPlanDayDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  required String name,
  String? notes,
  bool isRestDay = false,
}) => showDialog<PlanDayInput>(
  context: context,
  builder: (_) => _PlanDayDialog(
    title: title,
    confirmLabel: confirmLabel,
    name: name,
    notes: notes,
    isRestDay: isRestDay,
  ),
);

class _PlanDayDialog extends StatefulWidget {
  const _PlanDayDialog({
    required this.title,
    required this.confirmLabel,
    required this.name,
    this.notes,
    required this.isRestDay,
  });

  final String title;
  final String confirmLabel;
  final String name;
  final String? notes;
  final bool isRestDay;

  @override
  State<_PlanDayDialog> createState() => _PlanDayDialogState();
}

class _PlanDayDialogState extends State<_PlanDayDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);
  late final _notes = TextEditingController(text: widget.notes);
  late bool _rest = widget.isRestDay;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop((name: _name.text, notes: _notes.text, isRestDay: _rest));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                maxLength: AppConstants.nameMaxLength,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Day name',
                  hintText: 'e.g. Push, Legs, Upper body',
                ),
                validator: PlanValidators.dayName,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _notes,
                minLines: 1,
                maxLines: 3,
                maxLength: AppConstants.longTextMaxLength,
                decoration: const InputDecoration(labelText: 'Notes (optional)'),
                validator: PlanValidators.longText,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Rest day'),
                subtitle: const Text('No exercises on this day'),
                value: _rest,
                onChanged: (v) => setState(() => _rest = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}

/// Creates a plan via the details dialog and opens it.
Future<void> createPlanFlow(BuildContext context, WidgetRef ref) async {
  final input = await showPlanDetailsDialog(context, title: 'New plan', confirmLabel: 'Create');
  if (input == null || !context.mounted) return;
  final result = await ref
      .read(planActionsProvider)
      .create(name: input.name, description: input.description);
  if (!context.mounted) return;
  switch (result) {
    case ActionSuccess(:final value):
      await context.push(Routes.plan(value));
    case _:
      showAppSnackBar(context, result.error ?? 'Something went wrong.', isError: true);
  }
}

/// The actions every plan offers, in the list and on its own screen.
enum PlanMenuAction { editDetails, duplicate, toggleActive, delete }

/// Popup menu with [PlanMenuAction]s. [onDeleted] runs after a delete
/// (e.g. to leave the plan's screen).
class PlanMenuButton extends ConsumerWidget {
  const PlanMenuButton({super.key, required this.plan, this.onDeleted});

  final WorkoutPlan plan;
  final VoidCallback? onDeleted;

  Future<void> _handle(BuildContext context, WidgetRef ref, PlanMenuAction action) async {
    final actions = ref.read(planActionsProvider);
    switch (action) {
      case PlanMenuAction.editDetails:
        final input = await showPlanDetailsDialog(
          context,
          title: 'Edit plan',
          confirmLabel: 'Save',
          name: plan.name,
          description: plan.description,
        );
        if (input == null) return;
        final result = await actions.updateDetails(
          plan.id,
          name: input.name,
          description: input.description,
        );
        if (context.mounted && result.error != null) {
          showAppSnackBar(context, result.error!, isError: true);
        }
      case PlanMenuAction.duplicate:
        final result = await actions.duplicate(plan.id);
        if (!context.mounted) return;
        switch (result) {
          case ActionSuccess(:final value):
            showAppSnackBar(context, 'Plan duplicated');
            await context.push(Routes.plan(value));
          case _:
            showAppSnackBar(context, result.error ?? 'Something went wrong.', isError: true);
        }
      case PlanMenuAction.toggleActive:
        final result = await actions.setActive(plan.id, active: !plan.isActive);
        if (!context.mounted) return;
        showAppSnackBar(
          context,
          result.error ?? (plan.isActive ? 'Plan deactivated' : 'Plan activated'),
          isError: result.error != null,
        );
      case PlanMenuAction.delete:
        final confirmed = await showConfirmDialog(
          context,
          title: 'Delete ${plan.name}?',
          message:
              'The plan and its exercise settings will be deleted. Workouts you already '
              'logged are not affected.',
          confirmLabel: 'Delete',
          destructive: true,
        );
        if (!confirmed) return;
        final result = await actions.delete(plan.id);
        if (!context.mounted) return;
        if (result.error != null) {
          showAppSnackBar(context, result.error!, isError: true);
        } else {
          showAppSnackBar(context, 'Plan deleted');
          onDeleted?.call();
        }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<PlanMenuAction>(
      tooltip: 'Plan options',
      onSelected: (action) => _handle(context, ref, action),
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: PlanMenuAction.editDetails,
          child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Edit name')),
        ),
        const PopupMenuItem(
          value: PlanMenuAction.duplicate,
          child: ListTile(leading: Icon(Icons.copy_rounded), title: Text('Duplicate')),
        ),
        PopupMenuItem(
          value: PlanMenuAction.toggleActive,
          child: ListTile(
            leading: Icon(
              plan.isActive
                  ? Icons.pause_circle_outline_rounded
                  : Icons.play_circle_outline_rounded,
            ),
            title: Text(plan.isActive ? 'Deactivate' : 'Activate'),
          ),
        ),
        const PopupMenuItem(
          value: PlanMenuAction.delete,
          child: ListTile(leading: Icon(Icons.delete_outline_rounded), title: Text('Delete')),
        ),
      ],
    );
  }
}
