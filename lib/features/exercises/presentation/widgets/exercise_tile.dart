import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/theme_extensions.dart';
import '../../../../models/exercise_enums.dart';
import '../../domain/exercise.dart';

/// A library row: name, "Category · Muscle · Equipment", and a Custom badge.
class ExerciseTile extends StatelessWidget {
  const ExerciseTile({super.key, required this.exercise, required this.onTap, this.trailing});

  final Exercise exercise;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: CategoryAvatar(category: exercise.category),
      title: Text(exercise.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(exercise.summary, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing ?? (exercise.isCustom ? const TagChip(label: 'Custom') : null),
    );
  }
}

/// Round icon showing the first letter of an exercise category.
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({super.key, required this.category});

  final ExerciseCategory category;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CircleAvatar(
        backgroundColor: context.colors.surfaceContainerHigh,
        foregroundColor: context.colors.primary,
        child: Text(category.label.characters.first, style: context.text.titleMedium),
      ),
    );
  }
}

/// Small rounded label, e.g. "Custom" or "Inactive".
class TagChip extends StatelessWidget {
  const TagChip({super.key, required this.label, this.highlighted = false});

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
      decoration: BoxDecoration(
        color: highlighted ? colors.primaryContainer : colors.surfaceContainerHigh,
        borderRadius: AppRadii.smAll,
      ),
      child: Text(
        label,
        style: context.text.labelSmall?.copyWith(
          color: highlighted ? colors.onPrimaryContainer : colors.onSurfaceVariant,
        ),
      ),
    );
  }
}
