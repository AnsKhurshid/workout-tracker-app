import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/action_result.dart';
import '../../../../core/widgets/app_buttons.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../models/exercise_enums.dart';
import '../../domain/exercise.dart';
import '../../domain/exercise_validators.dart';
import '../exercise_providers.dart';

/// Create a custom exercise, or edit one ([exerciseId] set). On create the
/// new exercise's id is returned to the caller.
class ExerciseFormScreen extends ConsumerWidget {
  const ExerciseFormScreen({super.key, this.exerciseId, this.initialName});

  final String? exerciseId;
  final String? initialName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = exerciseId;
    if (id == null) return _ExerciseForm(initialName: initialName);
    final exercise = ref.watch(exerciseProvider(id));
    return exercise.when(
      loading: () => const Scaffold(body: LoadingView()),
      error: (_, _) => const _Missing(),
      data: (e) =>
          e == null || !e.isCustom || e.isDeleted ? const _Missing() : _ExerciseForm(existing: e),
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: const Center(
      child: EmptyState(
        icon: Icons.search_off_rounded,
        title: "This exercise can't be edited",
        message: 'It may have been deleted, or it is a built-in exercise.',
      ),
    ),
  );
}

class _ExerciseForm extends ConsumerStatefulWidget {
  const _ExerciseForm({this.existing, this.initialName});

  final Exercise? existing;
  final String? initialName;

  @override
  ConsumerState<_ExerciseForm> createState() => _ExerciseFormState();
}

class _ExerciseFormState extends ConsumerState<_ExerciseForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _description;
  ExerciseCategory? _category;
  MuscleGroup? _primary;
  late Set<MuscleGroup> _secondary;
  EquipmentType? _equipment;
  late bool _usesWeight;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? widget.initialName ?? '');
    _description = TextEditingController(text: e?.description ?? '');
    _category = e?.category;
    _primary = e?.primaryMuscle;
    _secondary = {...?e?.secondaryMuscles};
    _equipment = e?.equipment;
    _usesWeight = e?.usesExternalWeight ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final actions = ref.read(exerciseActionsProvider);
    final draft = ExerciseDraft(
      name: _name.text,
      category: _category!,
      primaryMuscle: _primary,
      secondaryMuscles: [
        for (final m in MuscleGroup.values)
          if (_secondary.contains(m) && m != _primary) m,
      ],
      equipment: _equipment,
      description: _description.text,
      usesExternalWeight: _usesWeight,
    );

    final duplicate = await actions.findDuplicate(draft.name, excludeId: widget.existing?.id);
    if (!mounted) return;
    if (duplicate != null) {
      final proceed = await showConfirmDialog(
        context,
        title: 'Name already used',
        message:
            '"${duplicate.name}" is already in your library'
            '${duplicate.isSystem ? ' as a built-in exercise' : ''}. Save anyway?',
        confirmLabel: 'Save anyway',
      );
      if (!proceed || !mounted) return;
    }

    setState(() => _saving = true);

    final existing = widget.existing;
    String? newId;
    final ActionResult<Object?> result;
    if (existing == null) {
      final created = await actions.create(draft);
      if (created case ActionSuccess(:final value)) newId = value;
      result = created;
    } else {
      result = await actions.update(existing.id, draft);
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (result.error case final error?) {
      setState(() => _error = error);
      return;
    }
    showAppSnackBar(context, existing == null ? 'Exercise created' : 'Exercise saved');
    context.pop(newId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit exercise' : 'New exercise')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: AppSpacing.screenPadding,
            children: [
              if (_error != null) ...[FormMessageBanner(message: _error!), AppSpacing.gapMd],
              AppTextField(
                controller: _name,
                label: 'Name',
                hint: 'e.g. Sled Push',
                maxLength: AppConstants.nameMaxLength,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                validator: ExerciseValidators.name,
                autofocus: !_isEdit && _name.text.isEmpty,
              ),
              AppSpacing.gapMd,
              DropdownButtonFormField<ExerciseCategory>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final c in ExerciseCategory.values)
                    DropdownMenuItem(value: c, child: Text(c.label)),
                ],
                validator: (v) => v == null ? 'Choose a category.' : null,
                onChanged: (v) => setState(() => _category = v),
              ),
              AppSpacing.gapMd,
              DropdownButtonFormField<MuscleGroup?>(
                initialValue: _primary,
                decoration: const InputDecoration(labelText: 'Primary muscle (optional)'),
                items: [
                  const DropdownMenuItem(child: Text('Not set')),
                  for (final m in MuscleGroup.values)
                    DropdownMenuItem(value: m, child: Text(m.label)),
                ],
                onChanged: (v) => setState(() {
                  _primary = v;
                  _secondary.remove(v);
                }),
              ),
              AppSpacing.gapMd,
              Text('Secondary muscles (optional)', style: context.text.titleSmall),
              AppSpacing.gapXs,
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final m in MuscleGroup.values)
                    if (m != _primary)
                      FilterChip(
                        label: Text(m.label),
                        selected: _secondary.contains(m),
                        onSelected: (on) =>
                            setState(() => on ? _secondary.add(m) : _secondary.remove(m)),
                      ),
                ],
              ),
              AppSpacing.gapMd,
              DropdownButtonFormField<EquipmentType?>(
                initialValue: _equipment,
                decoration: const InputDecoration(labelText: 'Equipment (optional)'),
                items: [
                  const DropdownMenuItem(child: Text('Not set')),
                  for (final e in EquipmentType.values)
                    DropdownMenuItem(value: e, child: Text(e.label)),
                ],
                onChanged: (v) => setState(() {
                  _equipment = v;
                  if (v == EquipmentType.bodyweight) _usesWeight = false;
                }),
              ),
              AppSpacing.gapSm,
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Uses added weight'),
                subtitle: const Text('Turn off for bodyweight exercises such as push-ups.'),
                value: _usesWeight,
                onChanged: (v) => setState(() => _usesWeight = v),
              ),
              AppSpacing.gapSm,
              TextFormField(
                controller: _description,
                maxLines: 4,
                minLines: 2,
                maxLength: AppConstants.longTextMaxLength,
                validator: ExerciseValidators.description,
                decoration: const InputDecoration(
                  labelText: 'Instructions (optional)',
                  alignLabelWithHint: true,
                ),
              ),
              AppSpacing.gapLg,
              AppPrimaryButton(
                label: _isEdit ? 'Save changes' : 'Create exercise',
                isLoading: _saving,
                onPressed: _save,
              ),
              AppSpacing.gapXl,
            ],
          ),
        ),
      ),
    );
  }
}
