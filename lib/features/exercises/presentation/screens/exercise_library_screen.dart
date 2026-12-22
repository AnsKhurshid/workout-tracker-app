import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/error_mapper.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../../models/exercise_enums.dart';
import '../../../../routing/routes.dart';
import '../../domain/exercise.dart';
import '../exercise_providers.dart';
import '../widgets/exercise_tile.dart';

/// The exercise library with search and category filter.
///
/// In picker mode ([pickMode]) tapping an exercise returns its id to the
/// caller (used by the plan editor's "Add exercise").
class ExerciseLibraryScreen extends ConsumerStatefulWidget {
  const ExerciseLibraryScreen({
    super.key,
    this.pickMode = false,
    this.newExercisePath = Routes.newExercise,
  });

  final bool pickMode;

  /// Where "New exercise" goes (the workout screen uses its own route).
  final String newExercisePath;

  @override
  ConsumerState<ExerciseLibraryScreen> createState() => _ExerciseLibraryScreenState();
}

class _ExerciseLibraryScreenState extends ConsumerState<ExerciseLibraryScreen> {
  final _search = TextEditingController();
  ExerciseCategory? _category;
  bool _customOnly = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _createExercise() async {
    final id = await context.push<String>(
      Uri(
        path: widget.newExercisePath,
        queryParameters: _search.text.trim().isEmpty ? null : {'name': _search.text.trim()},
      ).toString(),
    );
    if (id != null && widget.pickMode && mounted) context.pop(id);
  }

  void _open(Exercise exercise) {
    if (widget.pickMode) {
      context.pop(exercise.id);
    } else {
      context.push(Routes.exercise(exercise.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(exerciseLibraryProvider);

    return Scaffold(
      appBar: AppBar(title: Text(widget.pickMode ? 'Add exercise' : 'Exercise library')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: _createExercise,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New exercise'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenHorizontal,
                AppSpacing.xs,
                AppSpacing.screenHorizontal,
                AppSpacing.xs,
              ),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search exercises',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: _search.clear,
                        ),
                ),
              ),
            ),
            _CategoryFilter(
              selected: _category,
              customOnly: _customOnly,
              onSelected: (category, customOnly) => setState(() {
                _category = category;
                _customOnly = customOnly;
              }),
            ),
            Expanded(
              child: library.when(
                loading: () => const LoadingView(),
                error: (e, _) => ErrorView(
                  title: "Couldn't load exercises",
                  message: mapError(e).userMessage,
                  onRetry: () => ref.invalidate(exerciseLibraryProvider),
                ),
                data: (all) {
                  final results = filterExercises(
                    all,
                    query: _search.text,
                    category: _category,
                    customOnly: _customOnly,
                  );
                  if (results.isEmpty) {
                    return SingleChildScrollView(
                      child: EmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'No exercises found',
                        message: _customOnly && _search.text.isEmpty
                            ? "You haven't created any exercises yet."
                            : 'Try another search or filter, or create your own exercise.',
                        action: FilledButton.icon(
                          onPressed: _createExercise,
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Create exercise'),
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    // Room for the floating button.
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: results.length,
                    itemBuilder: (context, i) => ExerciseTile(
                      key: ValueKey(results[i].id),
                      exercise: results[i],
                      onTap: () => _open(results[i]),
                      trailing: widget.pickMode
                          ? const Icon(Icons.add_circle_outline_rounded)
                          : null,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryFilter extends StatelessWidget {
  const _CategoryFilter({
    required this.selected,
    required this.customOnly,
    required this.onSelected,
  });

  final ExerciseCategory? selected;
  final bool customOnly;
  final void Function(ExerciseCategory? category, bool customOnly) onSelected;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, {required bool isSelected, required VoidCallback onTap}) => Padding(
      padding: const EdgeInsets.only(right: AppSpacing.xs),
      child: ChoiceChip(label: Text(label), selected: isSelected, onSelected: (_) => onTap()),
    );

    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenHorizontal),
        children: [
          chip(
            'All',
            isSelected: selected == null && !customOnly,
            onTap: () => onSelected(null, false),
          ),
          chip('My exercises', isSelected: customOnly, onTap: () => onSelected(null, true)),
          for (final c in ExerciseCategory.values)
            chip(c.label, isSelected: selected == c, onTap: () => onSelected(c, false)),
        ],
      ),
    );
  }
}
