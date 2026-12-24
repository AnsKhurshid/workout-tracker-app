import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/error_mapper.dart';
import '../../../core/providers.dart';
import '../../../core/utils/action_result.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../data/drift_plan_repository.dart';
import '../domain/plan_repository.dart';
import '../domain/workout_plan.dart';

final planRepositoryProvider = Provider<PlanRepository>(
  (ref) => DriftPlanRepository(
    db: ref.watch(appDatabaseProvider),
    outbox: ref.watch(outboxProvider),
    clock: ref.watch(clockProvider),
    ids: ref.watch(idGeneratorProvider),
    logger: ref.watch(appLoggerProvider),
  ),
);

/// The signed-in user's plans: active first, then by name.
final plansProvider = StreamProvider.autoDispose<List<WorkoutPlan>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(const []);
  return ref.watch(planRepositoryProvider).watchPlans(user.id);
});

final planDetailProvider = StreamProvider.autoDispose.family<PlanDetail?, String>((ref, planId) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(null);
  return ref.watch(planRepositoryProvider).watchPlan(user.id, planId);
});

/// Active plans with their days (for "Today's workout" on Home).
final activePlanDetailsProvider = StreamProvider.autoDispose<List<PlanDetail>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(const []);
  return ref.watch(planRepositoryProvider).watchActivePlanDetails(user.id);
});

/// Plan changes for the signed-in user. Errors come back as messages.
class PlanActions {
  PlanActions(this._ref);

  final Ref _ref;

  Future<ActionResult<T>> _run<T>(
    Future<T> Function(PlanRepository repo, String userId) action,
  ) async {
    final user = _ref.read(currentUserProvider);
    if (user == null) return const ActionError('You are not signed in.');
    try {
      return ActionSuccess(await action(_ref.read(planRepositoryProvider), user.id));
    } catch (e) {
      return ActionError(mapError(e).userMessage);
    }
  }

  Future<ActionResult<String>> create({required String name, String? description}) =>
      _run((repo, id) => repo.createPlan(id, name: name, description: description));

  Future<ActionResult<void>> updateDetails(
    String planId, {
    required String name,
    String? description,
  }) =>
      _run((repo, id) => repo.updatePlanDetails(id, planId, name: name, description: description));

  Future<ActionResult<void>> setActive(String planId, {required bool active}) =>
      _run((repo, id) => repo.setActive(id, planId, active: active));

  Future<ActionResult<void>> delete(String planId) =>
      _run((repo, id) => repo.deletePlan(id, planId));

  Future<ActionResult<String>> duplicate(String planId) =>
      _run((repo, id) => repo.duplicatePlan(id, planId));

  Future<ActionResult<String>> addDay(String planId, {String? name, bool isRestDay = false}) =>
      _run((repo, id) => repo.addDay(id, planId, name: name, isRestDay: isRestDay));

  Future<ActionResult<void>> updateDay(
    String dayId, {
    required String name,
    String? notes,
    required bool isRestDay,
  }) =>
      _run((repo, id) => repo.updateDay(id, dayId, name: name, notes: notes, isRestDay: isRestDay));

  Future<ActionResult<void>> deleteDay(String dayId) =>
      _run((repo, id) => repo.deleteDay(id, dayId));

  Future<ActionResult<String>> duplicateDay(String dayId) =>
      _run((repo, id) => repo.duplicateDay(id, dayId));

  Future<ActionResult<void>> reorderDays(String planId, List<String> orderedIds) =>
      _run((repo, id) => repo.reorderDays(id, planId, orderedIds));

  Future<ActionResult<String>> addExercise(
    String dayId,
    String exerciseId, {
    required int restSeconds,
  }) => _run((repo, id) => repo.addExercise(id, dayId, exerciseId, restSeconds: restSeconds));

  Future<ActionResult<void>> removeExercise(String planExerciseId) =>
      _run((repo, id) => repo.removeExercise(id, planExerciseId));

  Future<ActionResult<void>> reorder(String dayId, List<String> orderedIds) =>
      _run((repo, id) => repo.reorderExercises(id, dayId, orderedIds));

  Future<ActionResult<void>> savePlanExercise(
    String planExerciseId, {
    required int restSeconds,
    String? notes,
    required List<PlanSetTemplate> sets,
  }) => _run(
    (repo, id) => repo.updatePlanExercise(
      id,
      planExerciseId,
      restSeconds: restSeconds,
      notes: notes,
      sets: sets,
    ),
  );
}

final planActionsProvider = Provider<PlanActions>(PlanActions.new);
