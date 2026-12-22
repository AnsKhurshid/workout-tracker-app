import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/error_mapper.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../core/widgets/section_card.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../routing/routes.dart';
import '../../domain/exercise.dart';
import '../exercise_providers.dart';
import '../widgets/exercise_tile.dart';

class ExerciseDetailScreen extends ConsumerWidget {
  const ExerciseDetailScreen({super.key, required this.exerciseId});

  final String exerciseId;

  Future<void> _delete(BuildContext context, WidgetRef ref, Exercise exercise) async {
    final usage = ref.read(exercisePlanUsageProvider(exerciseId)).value ?? 0;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete ${exercise.name}?',
      message: usage == 0
          ? 'This exercise will be removed from your library.'
          : 'This exercise will be removed from your library and from '
                '$usage plan${usage == 1 ? '' : 's'} that use it, together with its sets there.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final result = await ref.read(exerciseActionsProvider).delete(exerciseId);
    if (!context.mounted) return;
    if (result.error case final error?) {
      showAppSnackBar(context, error, isError: true);
    } else {
      showAppSnackBar(context, '${exercise.name} deleted');
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exercise = ref.watch(exerciseProvider(exerciseId));
    final value = exercise.value;
    final editable = value != null && value.isCustom && !value.isDeleted;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Exercise'),
        actions: [
          if (editable) ...[
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.push(Routes.editExercise(exerciseId)),
            ),
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => _delete(context, ref, value),
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: exercise.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(
            title: "Couldn't load this exercise",
            message: mapError(e).userMessage,
            onRetry: () => ref.invalidate(exerciseProvider(exerciseId)),
          ),
          data: (e) => e == null || e.isDeleted
              ? const Center(
                  child: EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'Exercise not found',
                    message: 'It may have been deleted.',
                  ),
                )
              : _ExerciseDetails(exercise: e),
        ),
      ),
    );
  }
}

class _ExerciseDetails extends ConsumerWidget {
  const _ExerciseDetails({required this.exercise});

  final Exercise exercise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(exercisePlanUsageProvider(exercise.id)).value ?? 0;
    final e = exercise;

    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: context.text.bodyMedium?.copyWith(color: context.tokens.mutedText),
            ),
          ),
          Expanded(child: Text(value, style: context.text.bodyLarge)),
        ],
      ),
    );

    return ListView(
      padding: AppSpacing.screenPadding,
      children: [
        Row(
          children: [
            CategoryAvatar(category: e.category),
            AppSpacing.gapSm,
            Expanded(child: Text(e.name, style: context.text.headlineSmall)),
          ],
        ),
        AppSpacing.gapSm,
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            TagChip(label: e.isCustom ? 'Custom exercise' : 'Built-in exercise'),
            if (usage > 0)
              TagChip(label: 'In $usage plan${usage == 1 ? '' : 's'}', highlighted: true),
          ],
        ),
        AppSpacing.gapLg,
        SectionCard(
          title: 'Details',
          icon: Icons.info_outline_rounded,
          child: Column(
            children: [
              row('Category', e.category.label),
              row('Primary muscle', e.primaryMuscle?.label ?? 'Not set'),
              row(
                'Secondary muscles',
                e.secondaryMuscles.isEmpty
                    ? 'None'
                    : e.secondaryMuscles.map((m) => m.label).join(', '),
              ),
              row('Equipment', e.equipment?.label ?? 'Not set'),
              row('Weight', e.usesExternalWeight ? 'Uses added weight' : 'Bodyweight only'),
            ],
          ),
        ),
        if (e.description != null) ...[
          AppSpacing.gapMd,
          SectionCard(
            title: 'Instructions',
            icon: Icons.notes_rounded,
            child: Text(e.description!, style: context.text.bodyLarge),
          ),
        ],
        if (e.isSystem) ...[
          AppSpacing.gapMd,
          Text(
            "Built-in exercises can't be edited. To change something, create your own "
            'exercise from the library.',
            style: context.text.bodySmall?.copyWith(color: context.tokens.mutedText),
          ),
        ],
        AppSpacing.gapXl,
      ],
    );
  }
}
