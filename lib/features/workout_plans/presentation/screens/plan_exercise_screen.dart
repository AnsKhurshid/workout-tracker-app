import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/duration_format.dart';
import '../../../../core/utils/weight_converter.dart';
import '../../../../core/widgets/app_buttons.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../core/widgets/section_card.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../models/exercise_enums.dart';
import '../../../../models/weight_unit.dart';
import '../../../../routing/routes.dart';
import '../../domain/plan_validators.dart';
import '../../domain/workout_plan.dart';
import '../plan_display.dart';
import '../plan_providers.dart';

/// Edits one exercise in a plan: its set template (type, reps, weight per
/// set), rest time and notes. Changes are saved together with "Save".
class PlanExerciseScreen extends ConsumerWidget {
  const PlanExerciseScreen({super.key, required this.planId, required this.planExerciseId});

  final String planId;
  final String planExerciseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(planDetailProvider(planId));
    return detail.when(
      loading: () => const Scaffold(body: LoadingView()),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(message: mapError(e).userMessage),
      ),
      data: (d) {
        final item = d?.exercises.where((e) => e.id == planExerciseId).firstOrNull;
        if (item == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Exercise not in this plan',
                message: 'It may have been removed.',
              ),
            ),
          );
        }
        return _PlanExerciseEditor(
          // Rebuild the form only when a different item is shown.
          key: ValueKey(item.id),
          item: item,
          unit: ref.watch(displayWeightUnitProvider),
        );
      },
    );
  }
}

/// Editable state of one set row.
class _SetRow {
  _SetRow({this.id, required this.type, String reps = '', String weight = ''})
    : reps = TextEditingController(text: reps),
      weight = TextEditingController(text: weight);

  final String? id;
  SetType type;
  final TextEditingController reps;
  final TextEditingController weight;
  final key = UniqueKey();

  void dispose() {
    reps.dispose();
    weight.dispose();
  }
}

class _PlanExerciseEditor extends ConsumerStatefulWidget {
  const _PlanExerciseEditor({super.key, required this.item, required this.unit});

  final PlanExerciseItem item;
  final WeightUnit unit;

  @override
  ConsumerState<_PlanExerciseEditor> createState() => _PlanExerciseEditorState();
}

class _PlanExerciseEditorState extends ConsumerState<_PlanExerciseEditor> {
  late final List<_SetRow> _rows;
  late int _rest;
  late final TextEditingController _notes;
  bool _dirty = false;
  bool _saving = false;
  String? _error;

  bool get _weighted => widget.item.exercise.usesExternalWeight;

  @override
  void initState() {
    super.initState();
    _rows = [for (final s in widget.item.sets) _rowFrom(s)];
    _rest = widget.item.restSeconds;
    _notes = TextEditingController(text: widget.item.notes ?? '')..addListener(_markDirty);
  }

  _SetRow _rowFrom(PlanSetTemplate s, {bool keepId = true}) {
    final row = _SetRow(
      id: keepId ? s.id : null,
      type: s.setType,
      reps: s.targetReps?.toString() ?? '',
      weight: s.targetWeightKg == null
          ? ''
          : WeightConverter.format(s.targetWeightKg!, widget.unit),
    );
    row.reps.addListener(_markDirty);
    row.weight.addListener(_markDirty);
    return row;
  }

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    _notes.dispose();
    super.dispose();
  }

  /// Reads the rows into set templates, or returns an error message.
  (List<PlanSetTemplate>?, String?) _collect() {
    final sets = <PlanSetTemplate>[];
    for (final (i, row) in _rows.indexed) {
      final repsText = row.reps.text.trim();
      final reps = repsText.isEmpty ? null : int.tryParse(repsText);
      if (repsText.isNotEmpty && reps == null) {
        return (null, 'Set ${i + 1}: reps must be a number.');
      }
      double? kg;
      final weightText = row.weight.text.trim().replaceAll(',', '.');
      if (_weighted && weightText.isNotEmpty) {
        final value = double.tryParse(weightText);
        if (value == null) return (null, 'Set ${i + 1}: weight must be a number.');
        kg = WeightConverter.toKg(value, widget.unit);
      }
      sets.add(
        PlanSetTemplate(id: row.id, setType: row.type, targetReps: reps, targetWeightKg: kg),
      );
    }
    final error = PlanValidators.sets(sets) ?? PlanValidators.longText(_notes.text);
    return error == null ? (sets, null) : (null, error);
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final (sets, error) = _collect();
    if (sets == null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await ref
        .read(planActionsProvider)
        .savePlanExercise(widget.item.id, restSeconds: _rest, notes: _notes.text, sets: sets);
    if (!mounted) return;
    setState(() => _saving = false);
    if (result.error != null) {
      setState(() => _error = result.error);
      return;
    }
    _dirty = false;
    showAppSnackBar(context, 'Saved');
    context.pop();
  }

  void _addSet() {
    if (_rows.length >= AppConstants.maxSetsPerExercise) {
      showAppSnackBar(context, 'Use at most ${AppConstants.maxSetsPerExercise} sets.');
      return;
    }
    setState(() {
      final last = _rows.lastOrNull;
      final row = last == null
          ? _rowFrom(const PlanSetTemplate(targetReps: AppConstants.defaultPlanReps))
          : (_SetRow(type: SetType.working, reps: last.reps.text, weight: last.weight.text)
              ..reps.addListener(_markDirty)
              ..weight.addListener(_markDirty));
      _rows.add(row);
      _dirty = true;
    });
  }

  void _removeSet(int index) => setState(() {
    _rows.removeAt(index).dispose();
    _dirty = true;
  });

  void _toggleType(int index) => setState(() {
    final row = _rows[index];
    row.type = row.type == SetType.warmup ? SetType.working : SetType.warmup;
    _dirty = true;
  });

  Future<void> _quickFill() async {
    final input = await showDialog<_QuickFill>(
      context: context,
      builder: (_) => _QuickFillDialog(unit: widget.unit, weighted: _weighted),
    );
    if (input == null || !mounted) return;
    setState(() {
      // Keep warm-ups; replace working sets.
      final warmups = _rows.where((r) => r.type == SetType.warmup).toList();
      for (final r in _rows.where((r) => r.type == SetType.working)) {
        r.dispose();
      }
      _rows
        ..clear()
        ..addAll(warmups)
        ..addAll([
          for (var i = 0; i < input.sets; i++)
            _SetRow(type: SetType.working, reps: input.reps, weight: input.weight)
              ..reps.addListener(_markDirty)
              ..weight.addListener(_markDirty),
        ]);
      _dirty = true;
    });
  }

  Future<void> _remove() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove ${widget.item.exercise.name}?',
      message:
          'It will be removed from this plan with its sets. The exercise stays in your library.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final result = await ref.read(planActionsProvider).removeExercise(widget.item.id);
    if (!mounted) return;
    if (result.error != null) {
      showAppSnackBar(context, result.error!, isError: true);
      return;
    }
    _dirty = false;
    context.pop();
  }

  Future<void> _confirmDiscard() async {
    final discard = await showConfirmDialog(
      context,
      title: 'Discard changes?',
      message: "Your changes to this exercise haven't been saved.",
      confirmLabel: 'Discard',
      destructive: true,
    );
    if (discard && mounted) {
      _dirty = false;
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final exercise = widget.item.exercise;
    final warmupCount = _rows.where((r) => r.type == SetType.warmup).length;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(exercise.name),
          actions: [
            IconButton(
              tooltip: 'Exercise details',
              icon: const Icon(Icons.info_outline_rounded),
              onPressed: () => context.push(Routes.exercise(exercise.id)),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: AppSpacing.screenPadding,
            children: [
              if (_error != null) ...[FormMessageBanner(message: _error!), AppSpacing.gapMd],
              SectionCard(
                title: 'Sets',
                icon: Icons.format_list_numbered_rounded,
                trailing: TextButton.icon(
                  onPressed: _quickFill,
                  icon: const Icon(Icons.bolt_rounded, size: AppSizes.iconSm),
                  label: const Text('Quick fill'),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SetHeader(unit: widget.unit, weighted: _weighted),
                    for (final (i, row) in _rows.indexed)
                      _SetRowView(
                        key: row.key,
                        label: row.type == SetType.warmup
                            ? 'W'
                            : '${i + 1 - _rows.take(i).where((r) => r.type == SetType.warmup).length}',
                        row: row,
                        weighted: _weighted,
                        canRemove: _rows.length > 1,
                        onToggleType: () => _toggleType(i),
                        onRemove: () => _removeSet(i),
                      ),
                    AppSpacing.gapXs,
                    OutlinedButton.icon(
                      onPressed: _addSet,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add set'),
                    ),
                    AppSpacing.gapXs,
                    Text(
                      'Tap a set number to switch between warm-up (W) and working. '
                      '${warmupCount == 0 ? '' : '$warmupCount warm-up · '}'
                      'Leave reps or weight empty for no target.',
                      style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
                    ),
                  ],
                ),
              ),
              AppSpacing.gapMd,
              SectionCard(
                title: 'Rest between sets',
                icon: Icons.timer_outlined,
                child: _RestStepper(
                  seconds: _rest,
                  onChanged: (v) => setState(() {
                    _rest = v;
                    _dirty = true;
                  }),
                ),
              ),
              AppSpacing.gapMd,
              SectionCard(
                title: 'Notes',
                icon: Icons.notes_rounded,
                child: TextField(
                  controller: _notes,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: AppConstants.longTextMaxLength,
                  decoration: const InputDecoration(
                    hintText: 'e.g. Pause at the bottom, seat height 4',
                  ),
                ),
              ),
              AppSpacing.gapLg,
              AppPrimaryButton(label: 'Save', isLoading: _saving, onPressed: _dirty ? _save : null),
              AppSpacing.gapSm,
              Center(
                child: TextButton.icon(
                  onPressed: _remove,
                  style: TextButton.styleFrom(foregroundColor: context.colors.error),
                  icon: const Icon(Icons.remove_circle_outline_rounded),
                  label: const Text('Remove from plan'),
                ),
              ),
              AppSpacing.gapXl,
            ],
          ),
        ),
      ),
    );
  }
}

class _SetHeader extends StatelessWidget {
  const _SetHeader({required this.unit, required this.weighted});

  final WeightUnit unit;
  final bool weighted;

  @override
  Widget build(BuildContext context) {
    final style = context.text.labelMedium?.copyWith(color: context.tokens.mutedText);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Text('Set', style: style, textAlign: TextAlign.center),
          ),
          AppSpacing.gapXs,
          Expanded(child: Text('Reps', style: style)),
          if (weighted) ...[
            AppSpacing.gapXs,
            Expanded(child: Text('Weight (${unit.dbValue})', style: style)),
          ],
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

class _SetRowView extends StatelessWidget {
  const _SetRowView({
    super.key,
    required this.label,
    required this.row,
    required this.weighted,
    required this.canRemove,
    required this.onToggleType,
    required this.onRemove,
  });

  final String label;
  final _SetRow row;
  final bool weighted;
  final bool canRemove;
  final VoidCallback onToggleType;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final isWarmup = row.type == SetType.warmup;
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: Tooltip(
              message: isWarmup ? 'Warm-up set (tap for working)' : 'Working set (tap for warm-up)',
              child: InkWell(
                onTap: onToggleType,
                borderRadius: AppRadii.smAll,
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isWarmup ? colors.tertiaryContainer : colors.surfaceContainerHigh,
                    borderRadius: AppRadii.smAll,
                  ),
                  child: Text(
                    label,
                    style: context.text.titleMedium?.copyWith(
                      color: isWarmup ? colors.onTertiaryContainer : colors.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
          AppSpacing.gapXs,
          Expanded(
            child: TextField(
              controller: row.reps,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(3),
              ],
              decoration: const InputDecoration(hintText: '–', isDense: true),
            ),
          ),
          if (weighted) ...[
            AppSpacing.gapXs,
            Expanded(
              child: TextField(
                controller: row.weight,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  LengthLimitingTextInputFormatter(8),
                ],
                decoration: const InputDecoration(hintText: '–', isDense: true),
              ),
            ),
          ],
          SizedBox(
            width: 48,
            child: IconButton(
              tooltip: 'Remove set',
              onPressed: canRemove ? onRemove : null,
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

class _RestStepper extends StatelessWidget {
  const _RestStepper({required this.seconds, required this.onChanged});

  final int seconds;
  final ValueChanged<int> onChanged;

  static const _step = 15;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton.filledTonal(
          tooltip: 'Less rest',
          onPressed: seconds <= 0 ? null : () => onChanged((seconds - _step).clamp(0, 3600)),
          icon: const Icon(Icons.remove_rounded),
        ),
        Expanded(
          child: Text(
            formatRest(seconds),
            textAlign: TextAlign.center,
            style: context.text.headlineSmall,
          ),
        ),
        IconButton.filledTonal(
          tooltip: 'More rest',
          onPressed: seconds >= AppConstants.maxRestSeconds
              ? null
              : () => onChanged((seconds + _step).clamp(0, AppConstants.maxRestSeconds)),
          icon: const Icon(Icons.add_rounded),
        ),
      ],
    );
  }
}

typedef _QuickFill = ({int sets, String reps, String weight});

/// "N sets × reps @ weight" shortcut that replaces the working sets.
class _QuickFillDialog extends StatefulWidget {
  const _QuickFillDialog({required this.unit, required this.weighted});

  final WeightUnit unit;
  final bool weighted;

  @override
  State<_QuickFillDialog> createState() => _QuickFillDialogState();
}

class _QuickFillDialogState extends State<_QuickFillDialog> {
  final _formKey = GlobalKey<FormState>();
  final _sets = TextEditingController(text: '${AppConstants.defaultPlanSets}');
  final _reps = TextEditingController(text: '${AppConstants.defaultPlanReps}');
  final _weight = TextEditingController();

  @override
  void dispose() {
    _sets.dispose();
    _reps.dispose();
    _weight.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop((
      sets: int.parse(_sets.text),
      reps: _reps.text.trim(),
      weight: widget.weighted ? _weight.text.trim() : '',
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Quick fill working sets'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _sets,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Sets'),
              validator: (v) {
                final n = int.tryParse(v ?? '');
                if (n == null || n < 1 || n > AppConstants.maxSetsPerExercise) {
                  return 'Enter 1 to ${AppConstants.maxSetsPerExercise}.';
                }
                return null;
              },
            ),
            TextFormField(
              controller: _reps,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Reps (optional)'),
              validator: (v) => (v ?? '').isEmpty ? null : PlanValidators.reps(int.tryParse(v!)),
            ),
            if (widget.weighted)
              TextFormField(
                controller: _weight,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: InputDecoration(
                  labelText: 'Weight in ${widget.unit.dbValue} (optional)',
                ),
                validator: (v) {
                  final text = (v ?? '').trim().replaceAll(',', '.');
                  if (text.isEmpty) return null;
                  final value = double.tryParse(text);
                  if (value == null) return 'Enter a number.';
                  return PlanValidators.weightKg(WeightConverter.toKg(value, widget.unit));
                },
              ),
            const SizedBox(height: 8),
            Text(
              'Replaces the working sets. Warm-up sets are kept.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Apply')),
      ],
    );
  }
}
