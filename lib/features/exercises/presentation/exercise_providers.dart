import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/error_mapper.dart';
import '../../../core/providers.dart';
import '../../../core/utils/action_result.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../data/drift_exercise_repository.dart';
import '../domain/exercise.dart';
import '../domain/exercise_repository.dart';

final exerciseRepositoryProvider = Provider<ExerciseRepository>(
  (ref) => DriftExerciseRepository(
    db: ref.watch(appDatabaseProvider),
    outbox: ref.watch(outboxProvider),
    clock: ref.watch(clockProvider),
    ids: ref.watch(idGeneratorProvider),
    logger: ref.watch(appLoggerProvider),
  ),
);

/// System exercises plus the signed-in user's own, sorted by name.
final exerciseLibraryProvider = StreamProvider.autoDispose<List<Exercise>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(const []);
  return ref.watch(exerciseRepositoryProvider).watchLibrary(user.id);
});

final exerciseProvider = StreamProvider.autoDispose.family<Exercise?, String>((ref, id) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(null);
  return ref.watch(exerciseRepositoryProvider).watchExercise(user.id, id);
});

/// How many plans use an exercise (shown before deleting it).
final exercisePlanUsageProvider = StreamProvider.autoDispose.family<int, String>((ref, id) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(0);
  return ref.watch(exerciseRepositoryProvider).watchPlanUsageCount(user.id, id);
});

/// Exercise changes for the signed-in user. Errors come back as messages.
class ExerciseActions {
  ExerciseActions(this._ref);

  final Ref _ref;

  Future<ActionResult<T>> _run<T>(
    Future<T> Function(ExerciseRepository repo, String userId) action,
  ) async {
    final user = _ref.read(currentUserProvider);
    if (user == null) return const ActionError('You are not signed in.');
    try {
      return ActionSuccess(await action(_ref.read(exerciseRepositoryProvider), user.id));
    } catch (e) {
      return ActionError(mapError(e).userMessage);
    }
  }

  /// Another exercise with this name, for the duplicate warning.
  Future<Exercise?> findDuplicate(String name, {String? excludeId}) async {
    final result = await _run((repo, id) => repo.findByName(id, name, excludeId: excludeId));
    return result is ActionSuccess<Exercise?> ? result.value : null;
  }

  Future<ActionResult<String>> create(ExerciseDraft draft) =>
      _run((repo, id) => repo.createCustom(id, draft));

  Future<ActionResult<void>> update(String exerciseId, ExerciseDraft draft) =>
      _run((repo, id) => repo.updateCustom(id, exerciseId, draft));

  Future<ActionResult<void>> delete(String exerciseId) =>
      _run((repo, id) => repo.deleteCustom(id, exerciseId));
}

final exerciseActionsProvider = Provider<ExerciseActions>(ExerciseActions.new);
