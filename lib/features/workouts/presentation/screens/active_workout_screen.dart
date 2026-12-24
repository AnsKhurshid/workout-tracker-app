import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/utils/weight_converter.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../core/widgets/tick_builder.dart';
import '../../../../models/weight_unit.dart';
import '../../../../routing/routes.dart';
import '../../../profile/presentation/profile_providers.dart';
import '../../../workout_plans/presentation/plan_display.dart';
import '../../domain/set_suggestions.dart';
import '../../domain/workout.dart';
import '../../domain/workout_summary.dart';
import '../widgets/rest_timer_bar.dart';
import '../workout_providers.dart';

/// The active workout: every exercise and set on one scrolling page, so a set
/// is logged without navigating. Every change is saved immediately.
class ActiveWorkoutScreen extends ConsumerWidget {
  const ActiveWorkoutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeWorkoutProvider);
    return active.when(
      loading: () => const Scaffold(body: LoadingView()),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(message: mapError(e).userMessage),
      ),
      data: (workout) => workout == null
          ? Scaffold(
              appBar: AppBar(),
              body: Center(
                child: EmptyState(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'No workout in progress',
                  message: 'Start one from a plan, or with Quick Start on Home.',
                  action: FilledButton(
                    onPressed: () => context.go(Routes.home),
                    child: const Text('Go home'),
                  ),
                ),
              ),
            )
          : _ActiveWorkout(workoutId: workout.id),
    );
  }
}

class _ActiveWorkout extends ConsumerWidget {
  const _ActiveWorkout({required this.workoutId});

  final String workoutId;

  Future<void> _finish(BuildContext context, WidgetRef ref, WorkoutDetail detail) async {
    final incomplete = detail.incompleteSetCount;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Finish workout?',
      message: incomplete == 0
          ? 'Great work. Your workout will be saved.'
          : '$incomplete set${incomplete == 1 ? " isn't" : "s aren't"} ticked. '
                "They'll be kept but won't count.",
      confirmLabel: 'Finish',
    );
    if (!confirmed || !context.mounted) return;
    final result = await ref.read(workoutActionsProvider).finish(workoutId);
    if (!context.mounted) return;
    if (result.error != null) {
      showAppSnackBar(context, result.error!, isError: true);
      return;
    }
    context.pushReplacement(Routes.workoutSummary(workoutId));
  }

  Future<void> _discard(BuildContext context, WidgetRef ref) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Discard workout?',
      message:
          "It will be kept as an abandoned workout and won't count in your history or "
          'progress.',
      confirmLabel: 'Discard',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final result = await ref.read(workoutActionsProvider).abandon(workoutId);
    if (!context.mounted) return;
    if (result.error != null) {
      showAppSnackBar(context, result.error!, isError: true);
      return;
    }
    showAppSnackBar(context, 'Workout discarded');
    context.go(Routes.home);
  }

  Future<void> _editNotes(BuildContext context, WidgetRef ref, Workout workout) async {
    final notes = await showNotesDialog(context, title: 'Workout notes', initial: workout.notes);
    if (notes == null || !context.mounted) return;
    final result = await ref.read(workoutActionsProvider).updateWorkoutNotes(workoutId, notes);
    if (context.mounted && result.error != null) {
      showAppSnackBar(context, result.error!, isError: true);
    }
  }

  Future<void> _addExercise(BuildContext context, WidgetRef ref) async {
    final exerciseId = await context.push<String>(Routes.activeWorkoutAddExercise);
    if (exerciseId == null || !context.mounted) return;
    final result = await ref
        .read(workoutActionsProvider)
        .addExercise(workoutId, exerciseId, restSeconds: ref.read(defaultRestSecondsProvider));
    if (context.mounted && result.error != null) {
      showAppSnackBar(context, result.error!, isError: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(workoutDetailProvider(workoutId));
    final timer = ref.watch(restTimerProvider);
    final d = detail.value;

    return Scaffold(
      appBar: AppBar(
        title: d == null
            ? const Text('Workout')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.workout.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  TickBuilder<int>(
                    compute: (now) => d.workout.elapsed(now).inSeconds,
                    builder: (context, seconds) => Text(
                      formatElapsed(Duration(seconds: seconds)),
                      style: context.text.bodySmall?.copyWith(
                        color: context.tokens.mutedText,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
        actions: [
          if (d != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () => _finish(context, ref, d),
                child: const Text('Finish'),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Workout options',
              onSelected: (v) =>
                  v == 'notes' ? _editNotes(context, ref, d.workout) : _discard(context, ref),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'notes',
                  child: ListTile(leading: Icon(Icons.notes_rounded), title: Text('Workout notes')),
                ),
                PopupMenuItem(
                  value: 'discard',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline_rounded),
                    title: Text('Discard workout'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: timer == null ? null : RestTimerBar(timer: timer),
      body: detail.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(
          title: "Couldn't load this workout",
          message: mapError(e).userMessage,
          onRetry: () => ref.invalidate(workoutDetailProvider(workoutId)),
        ),
        data: (d) {
          if (d == null) return const SizedBox.shrink();
          return WorkoutEditor(detail: d, onAddExercise: () => _addExercise(context, ref));
        },
      ),
    );
  }
}

/// Every exercise and set of a workout, editable in place. Used for the
/// active workout and for editing a past one ([liveSession] false: no rest
/// timer, and [header] widgets shown first).
class WorkoutEditor extends ConsumerWidget {
  const WorkoutEditor({
    super.key,
    required this.detail,
    required this.onAddExercise,
    this.liveSession = true,
    this.header = const [],
  });

  final WorkoutDetail detail;
  final VoidCallback onAddExercise;
  final bool liveSession;
  final List<Widget> header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = (detail.exercises.map((e) => e.exerciseId).toSet().toList()..sort()).join(',');
    final previous =
        ref
            .watch(previousPerformanceProvider((workoutId: detail.workout.id, exerciseIds: ids)))
            .value ??
        const {};
    final unit = ref.watch(displayWeightUnitProvider);
    final exercises = detail.exercises;

    return ListView(
      padding: AppSpacing.screenPadding.copyWith(bottom: AppSpacing.xxl),
      children: [
        ...header,
        if (detail.workout.notes != null) ...[
          Text(detail.workout.notes!, style: context.text.bodyMedium),
          AppSpacing.gapSm,
        ],
        if (exercises.isEmpty)
          const EmptyState(
            icon: Icons.playlist_add_rounded,
            title: 'No exercises yet',
            message: 'Add exercises from the library and log your sets as you go.',
          ),
        for (final (i, item) in exercises.indexed)
          _ExerciseCard(
            key: ValueKey(item.id),
            item: item,
            previous: previous[item.exerciseId],
            unit: unit,
            isFirst: i == 0,
            isLast: i == exercises.length - 1,
            nextLabel: _nextLabel(exercises, i),
            liveSession: liveSession,
          ),
        AppSpacing.gapSm,
        OutlinedButton.icon(
          onPressed: onAddExercise,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add exercise'),
        ),
      ],
    );
  }

  /// The next exercise not skipped, for the rest timer and "Next:" preview.
  static String? _nextLabel(List<WorkoutExerciseItem> items, int index) {
    for (final e in items.skip(index + 1)) {
      if (!e.isSkipped) return e.name;
    }
    return null;
  }
}

class _ExerciseCard extends ConsumerWidget {
  const _ExerciseCard({
    super.key,
    required this.item,
    required this.previous,
    required this.unit,
    required this.isFirst,
    required this.isLast,
    required this.nextLabel,
    required this.liveSession,
  });

  final WorkoutExerciseItem item;
  final PreviousPerformance? previous;
  final WeightUnit unit;
  final bool isFirst;
  final bool isLast;
  final String? nextLabel;
  final bool liveSession;

  String _formatSet(double? kg, int? reps) {
    final r = reps?.toString() ?? '–';
    if (!item.usesExternalWeight || kg == null) return r;
    return '${WeightConverter.format(kg, unit)}×$r';
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, String action) async {
    final actions = ref.read(workoutActionsProvider);
    String? error;
    switch (action) {
      case 'notes':
        final notes = await showNotesDialog(
          context,
          title: 'Notes for ${item.name}',
          initial: item.notes,
        );
        if (notes == null) return;
        error = (await actions.updateExerciseNotes(item.id, notes)).error;
      case 'skip':
        error = (await actions.setSkipped(item.id, skipped: !item.isSkipped)).error;
      case 'up':
        error = (await actions.moveExercise(item.id, -1)).error;
      case 'down':
        error = (await actions.moveExercise(item.id, 1)).error;
      case 'remove':
        final done = item.completedCount;
        final confirmed = await showConfirmDialog(
          context,
          title: 'Remove ${item.name}?',
          message: done == 0
              ? 'It will be removed from this workout.'
              : 'It will be removed from this workout, including $done logged '
                    'set${done == 1 ? '' : 's'}.',
          confirmLabel: 'Remove',
          destructive: true,
        );
        if (!confirmed) return;
        error = (await actions.removeExercise(item.id)).error;
    }
    if (error != null && context.mounted) showAppSnackBar(context, error, isError: true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suggestions = suggestSets(item, previous);
    final previousSets = matchPrevious(item, previous);
    final muted = context.tokens.mutedText;
    var working = 0;

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, 0, AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.name,
                    style: context.text.titleMedium?.copyWith(
                      color: item.isSkipped ? muted : null,
                      decoration: item.isSkipped ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
                if (item.isDone)
                  Icon(Icons.check_circle_rounded, color: context.tokens.success, size: 20),
                PopupMenuButton<String>(
                  tooltip: 'Options for ${item.name}',
                  onSelected: (v) => _menu(context, ref, v),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'notes', child: Text('Notes')),
                    PopupMenuItem(value: 'skip', child: Text(item.isSkipped ? 'Unskip' : 'Skip')),
                    if (!isFirst) const PopupMenuItem(value: 'up', child: Text('Move up')),
                    if (!isLast) const PopupMenuItem(value: 'down', child: Text('Move down')),
                    const PopupMenuItem(value: 'remove', child: Text('Remove from workout')),
                  ],
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: Text(
                previous == null
                    ? 'First time doing this exercise'
                    : 'Last time: ${previous!.sets.map((s) => _formatSet(s.weightKg, s.reps)).join(' · ')}',
                style: context.text.bodySmall?.copyWith(color: muted),
              ),
            ),
            if (item.instructions != null || item.notes != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs, right: AppSpacing.sm),
                child: Text(
                  [?item.instructions, ?item.notes].join('\n'),
                  style: context.text.bodySmall,
                ),
              ),
            if (item.isSkipped)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text('Skipped', style: context.text.bodyMedium?.copyWith(color: muted)),
              )
            else ...[
              AppSpacing.gapXs,
              _SetHeader(unit: unit, weighted: item.usesExternalWeight),
              for (final (i, set) in item.sets.indexed)
                _SetRowView(
                  key: ValueKey(set.id),
                  item: item,
                  set: set,
                  label: set.isWarmup ? 'W' : '${++working}',
                  previousText: previousSets[i] == null
                      ? '–'
                      : _formatSet(previousSets[i]!.weightKg, previousSets[i]!.reps),
                  suggestion: suggestions[i],
                  unit: unit,
                  restLabel: i < item.sets.length - 1 ? item.name : nextLabel,
                  startRestTimer: liveSession,
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () async {
                    final error = (await ref.read(workoutActionsProvider).addSet(item.id)).error;
                    if (error != null && context.mounted) {
                      showAppSnackBar(context, error, isError: true);
                    }
                  },
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add set'),
                ),
              ),
            ],
          ],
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
    final style = context.text.labelSmall?.copyWith(color: context.tokens.mutedText);
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm, bottom: AppSpacing.xxs),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text('SET', style: style, textAlign: TextAlign.center),
          ),
          SizedBox(
            width: 72,
            child: Text('PREVIOUS', style: style, textAlign: TextAlign.center),
          ),
          if (weighted)
            Expanded(
              child: Text(unit.label, style: style, textAlign: TextAlign.center),
            ),
          Expanded(
            child: Text('REPS', style: style, textAlign: TextAlign.center),
          ),
          const SizedBox(width: 56),
        ],
      ),
    );
  }
}

/// One set row. Typing is saved after a short pause; the tick saves at once.
class _SetRowView extends ConsumerStatefulWidget {
  const _SetRowView({
    super.key,
    required this.item,
    required this.set,
    required this.label,
    required this.previousText,
    required this.suggestion,
    required this.unit,
    required this.restLabel,
    required this.startRestTimer,
  });

  final WorkoutExerciseItem item;
  final LoggedSet set;
  final String label;
  final String previousText;
  final SetSuggestion suggestion;
  final WeightUnit unit;
  final String? restLabel;
  final bool startRestTimer;

  @override
  ConsumerState<_SetRowView> createState() => _SetRowViewState();
}

class _SetRowViewState extends ConsumerState<_SetRowView> {
  late final TextEditingController _weight;
  late final TextEditingController _reps;
  final _weightFocus = FocusNode();
  final _repsFocus = FocusNode();
  Timer? _debounce;

  LoggedSet get _set => widget.set;
  bool get _weighted => widget.item.usesExternalWeight;

  String _weightText(double? kg) => kg == null ? '' : WeightConverter.format(kg, widget.unit);

  @override
  void initState() {
    super.initState();
    _weight = TextEditingController(text: _weightText(_set.weightKg));
    _reps = TextEditingController(text: _set.reps?.toString() ?? '');
  }

  @override
  void didUpdateWidget(covariant _SetRowView old) {
    super.didUpdateWidget(old);
    // Reflect saved values (e.g. after ticking) unless the user is typing.
    if (!_weightFocus.hasFocus && _parseWeightKg() != _set.weightKg) {
      _weight.text = _weightText(_set.weightKg);
    }
    if (!_repsFocus.hasFocus && int.tryParse(_reps.text) != _set.reps) {
      _reps.text = _set.reps?.toString() ?? '';
    }
  }

  @override
  void dispose() {
    if (_debounce?.isActive ?? false) {
      _debounce!.cancel();
      unawaited(_saveValues());
    }
    _weight.dispose();
    _reps.dispose();
    _weightFocus.dispose();
    _repsFocus.dispose();
    super.dispose();
  }

  double? _parseWeightKg() {
    final text = _weight.text.trim().replaceAll(',', '.');
    final value = double.tryParse(text);
    return value == null ? null : WeightConverter.toKg(value, widget.unit);
  }

  void _onChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _saveValues);
  }

  Future<void> _saveValues() async {
    final result = await ref
        .read(workoutActionsProvider)
        .updateSetValues(
          _set.id,
          weightKg: _weighted ? _parseWeightKg() : null,
          reps: int.tryParse(_reps.text.trim()),
        );
    if (mounted && result.error != null) showAppSnackBar(context, result.error!, isError: true);
  }

  Future<void> _toggleComplete() async {
    _debounce?.cancel();
    final actions = ref.read(workoutActionsProvider);
    if (_set.isCompleted) {
      final r = await actions.uncompleteSet(_set.id);
      if (mounted && r.error != null) showAppSnackBar(context, r.error!, isError: true);
      return;
    }
    final reps = int.tryParse(_reps.text.trim()) ?? widget.suggestion.reps;
    final kg = _weighted ? (_parseWeightKg() ?? widget.suggestion.weightKg) : null;
    if (reps == null) {
      showAppSnackBar(context, 'Enter the reps you did first.');
      _repsFocus.requestFocus();
      return;
    }
    FocusScope.of(context).unfocus();
    unawaited(HapticFeedback.lightImpact());
    final result = await actions.completeSet(_set.id, weightKg: kg, reps: reps);
    if (!mounted) return;
    if (result.error != null) {
      showAppSnackBar(context, result.error!, isError: true);
      return;
    }
    if (!widget.startRestTimer) return;
    final autoStart = ref.read(currentProfileProvider).value?.autoStartRestTimer ?? true;
    if (autoStart && widget.item.restSeconds > 0) {
      await ref
          .read(restTimerProvider.notifier)
          .start(widget.item.restSeconds, label: widget.restLabel);
    }
  }

  Future<void> _setMenu() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.swap_horiz_rounded),
              title: Text(_set.isWarmup ? 'Make it a working set' : 'Make it a warm-up set'),
              onTap: () => Navigator.pop(context, 'type'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('Delete set'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    final actions = ref.read(workoutActionsProvider);
    final result = action == 'type'
        ? await actions.toggleSetType(_set.id)
        : await actions.removeSet(_set.id);
    if (mounted && result.error != null) showAppSnackBar(context, result.error!, isError: true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final done = _set.isCompleted;
    final hintWeight = _weightText(widget.suggestion.weightKg);
    final hintReps = widget.suggestion.reps?.toString() ?? '';

    InputDecoration deco(String hint) => InputDecoration(
      hintText: hint.isEmpty ? '–' : hint,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
    );

    return Container(
      margin: const EdgeInsets.only(right: AppSpacing.xs, bottom: AppSpacing.xxs),
      decoration: BoxDecoration(
        color: done ? context.tokens.success.withValues(alpha: 0.14) : null,
        borderRadius: AppRadii.smAll,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            height: 48,
            child: InkWell(
              onTap: _setMenu,
              borderRadius: AppRadii.smAll,
              child: Center(
                child: Text(
                  widget.label,
                  semanticsLabel: _set.isWarmup ? 'Warm-up set' : 'Set ${widget.label}',
                  style: context.text.titleSmall?.copyWith(
                    color: _set.isWarmup ? colors.tertiary : null,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 72,
            child: Text(
              widget.previousText,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
            ),
          ),
          if (_weighted)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
                child: TextField(
                  controller: _weight,
                  focusNode: _weightFocus,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    LengthLimitingTextInputFormatter(8),
                  ],
                  onChanged: _onChanged,
                  decoration: deco(hintWeight),
                ),
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
              child: TextField(
                controller: _reps,
                focusNode: _repsFocus,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(3),
                ],
                onChanged: _onChanged,
                decoration: deco(hintReps),
              ),
            ),
          ),
          SizedBox(
            width: 56,
            height: 48,
            child: IconButton(
              tooltip: done ? 'Mark set ${widget.label} not done' : 'Complete set ${widget.label}',
              onPressed: _toggleComplete,
              icon: Icon(
                done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                color: done ? context.tokens.success : null,
                size: 28,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for notes. Returns the text (possibly empty), or null if cancelled.
Future<String?> showNotesDialog(BuildContext context, {required String title, String? initial}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _NotesDialog(title: title, initial: initial),
    );

class _NotesDialog extends StatefulWidget {
  const _NotesDialog({required this.title, this.initial});

  final String title;
  final String? initial;

  @override
  State<_NotesDialog> createState() => _NotesDialogState();
}

class _NotesDialogState extends State<_NotesDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      minLines: 2,
      maxLines: 5,
      maxLength: AppConstants.longTextMaxLength,
      decoration: const InputDecoration(hintText: 'How did it feel?'),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text),
        child: const Text('Save'),
      ),
    ],
  );
}
