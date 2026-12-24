import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/theme_extensions.dart';

/// A small labelled number, e.g. "Duration 45:10".
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.width = 150});

  final String label;
  final String value;
  final double? width;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    padding: const EdgeInsets.all(AppSpacing.sm),
    decoration: BoxDecoration(
      color: context.colors.surfaceContainerHigh,
      borderRadius: AppRadii.mdAll,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: context.text.labelMedium?.copyWith(color: context.tokens.mutedText),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        AppSpacing.gapXxs,
        Text(
          value,
          style: context.text.headlineSmall,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );
}
