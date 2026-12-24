import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/providers.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/duration_format.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../routing/routes.dart';
import '../../../workout_plans/presentation/plan_display.dart';
import '../../domain/workout.dart';
import '../workout_providers.dart';
import 'active_workout_screen.dart';

/// Edits a finished workout: name, date and times, notes, and every exercise
/// and set (same controls as the active workout, without the rest timer).
/// Changes are saved as they are made.
class EditWorkoutScreen extends ConsumerWidget {
  const EditWorkoutScreen({super.key, required this.workoutId});

  final String workoutId;

  Future<void> _addExercise(BuildContext context, WidgetRef ref) async {
    final exerciseId = await context.push<String>(Routes.editWorkoutAddExercise(workoutId));
    if (exerciseId == null || !context.mounted) return;
    final result = await ref
        .read(workoutActionsProvider)
        .addExercise(workoutId, exerciseId, restSeconds: ref.read(defaultRestSecondsProvider));
    if (context.mounted && result.error != null) {
      showAppSnackBar(context, result.error!, isError: true);
    }
  }

  Future<void> _editNotes(BuildContext context, WidgetRef ref, Workout w) async {
    final notes = await showNotesDialog(context, title: 'Workout notes', initial: w.notes);
    if (notes == null || !context.mounted) return;
    final result = await ref.read(workoutActionsProvider).updateWorkoutNotes(w.id, notes);
    if (context.mounted && result.error != null) {
      showAppSnackBar(context, result.error!, isError: true);
    }
  }

  Future<void> _editDetails(BuildContext context, WidgetRef ref, Workout w) async {
    final input = await showDialog<_Details>(
      context: context,
      builder: (_) => _DetailsDialog(workout: w),
    );
    if (input == null || !context.mounted) return;
    final result = await ref
        .read(workoutActionsProvider)
        .updateDetails(w.id, name: input.name, startedAt: input.start, endedAt: input.end);
    if (context.mounted && result.error != null) {
      showAppSnackBar(context, result.error!, isError: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(workoutDetailProvider(workoutId));
    final now = ref.watch(clockProvider).nowUtc();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit workout'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
              onPressed: () => context.pop(),
              child: const Text('Done'),
            ),
          ),
        ],
      ),
      body: detail.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(message: mapError(e).userMessage),
        data: (d) {
          if (d == null) {
            return const Center(
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Workout not found',
                message: 'It may have been deleted.',
              ),
            );
          }
          final w = d.workout;
          if (w.status != WorkoutStatus.completed) {
            return const Center(
              child: EmptyState(
                icon: Icons.lock_outline_rounded,
                title: "This workout can't be edited",
                message: 'Only finished workouts can be edited here.',
              ),
            );
          }
          final ended = w.endedAt ?? w.startedAt;
          return WorkoutEditor(
            detail: d,
            liveSession: false,
            onAddExercise: () => _addExercise(context, ref),
            header: [
              Card(
                margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.event_outlined),
                      title: Text(w.name),
                      subtitle: Text(
                        '${AppDates.smartDay(w.startedAt, now)} · '
                        '${AppDates.time(w.startedAt)}–${AppDates.time(ended)} · '
                        '${formatDurationShort(w.elapsed(now))}',
                      ),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => _editDetails(context, ref, w),
                    ),
                    ListTile(
                      leading: const Icon(Icons.notes_rounded),
                      title: Text(w.notes == null ? 'Add workout notes' : 'Workout notes'),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => _editNotes(context, ref, w),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

typedef _Details = ({String name, DateTime start, DateTime end});

class _DetailsDialog extends StatefulWidget {
  const _DetailsDialog({required this.workout});

  final Workout workout;

  @override
  State<_DetailsDialog> createState() => _DetailsDialogState();
}

class _DetailsDialogState extends State<_DetailsDialog> {
  late final _name = TextEditingController(text: widget.workout.name);
  late DateTime _day = widget.workout.startedAt.toLocal();
  late TimeOfDay _start = TimeOfDay.fromDateTime(widget.workout.startedAt.toLocal());
  late TimeOfDay _end = TimeOfDay.fromDateTime(
    (widget.workout.endedAt ?? widget.workout.startedAt).toLocal(),
  );
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  DateTime _at(TimeOfDay t) => DateTime(_day.year, _day.month, _day.day, t.hour, t.minute);

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a workout name.');
      return;
    }
    final start = _at(_start);
    var end = _at(_end);
    // Ending after midnight: the end time is on the next day.
    if (end.isBefore(start)) end = end.add(const Duration(days: 1));
    Navigator.of(context).pop((name: name, start: start.toUtc(), end: end.toUtc()));
  }

  @override
  Widget build(BuildContext context) {
    final loc = MaterialLocalizations.of(context);
    return AlertDialog(
      title: const Text('Workout details'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              maxLength: AppConstants.nameMaxLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: 'Name', errorText: _error),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_today_outlined),
              title: const Text('Date'),
              trailing: Text(loc.formatMediumDate(_day)),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _day,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _day = picked);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.play_arrow_outlined),
              title: const Text('Started'),
              trailing: Text(loc.formatTimeOfDay(_start, alwaysUse24HourFormat: true)),
              onTap: () async {
                final picked = await showTimePicker(context: context, initialTime: _start);
                if (picked != null) setState(() => _start = picked);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.stop_outlined),
              title: const Text('Ended'),
              trailing: Text(loc.formatTimeOfDay(_end, alwaysUse24HourFormat: true)),
              onTap: () async {
                final picked = await showTimePicker(context: context, initialTime: _end);
                if (picked != null) setState(() => _end = picked);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
