import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/error_mapper.dart';
import '../../../core/providers.dart';
import '../../../core/utils/action_result.dart';
import '../../authentication/presentation/auth_providers.dart';
import '../../progress/domain/training_stats.dart';
import '../data/drift_workout_repository.dart';
import '../domain/rest_timer.dart';
import '../domain/workout.dart';
import '../domain/workout_repository.dart';

final workoutRepositoryProvider = Provider<WorkoutRepository>(
  (ref) => DriftWorkoutRepository(
    db: ref.watch(appDatabaseProvider),
    outbox: ref.watch(outboxProvider),
    clock: ref.watch(clockProvider),
    ids: ref.watch(idGeneratorProvider),
    logger: ref.watch(appLoggerProvider),
  ),
);

/// The signed-in user's in-progress workout, or null. Drives the resume bar.
final activeWorkoutProvider = StreamProvider<Workout?>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(null);
  return ref.watch(workoutRepositoryProvider).watchActive(user.id);
});

final workoutDetailProvider = StreamProvider.autoDispose.family<WorkoutDetail?, String>((
  ref,
  workoutId,
) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(null);
  return ref.watch(workoutRepositoryProvider).watchWorkout(user.id, workoutId);
});

/// Previous performance for every exercise in a workout, keyed by exercise id.
final previousPerformanceProvider = StreamProvider.autoDispose
    .family<Map<String, PreviousPerformance>, ({String workoutId, String exerciseIds})>((ref, key) {
      final user = ref.watch(currentUserProvider);
      if (user == null || key.exerciseIds.isEmpty) return Stream.value(const {});
      return ref
          .watch(workoutRepositoryProvider)
          .watchPreviousPerformance(
            user.id,
            key.exerciseIds.split(',').toSet(),
            excludeWorkoutId: key.workoutId,
          );
    });

/// Finished workouts (completed and abandoned), newest first.
final historyProvider = StreamProvider.autoDispose<List<HistoryWorkout>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(const []);
  return ref.watch(workoutRepositoryProvider).watchHistory(user.id);
});

/// Every set of every completed workout, for statistics and progress.
final setRecordsProvider = StreamProvider.autoDispose<List<SetRecord>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(const []);
  return ref.watch(workoutRepositoryProvider).watchSetRecords(user.id);
});

/// Workout changes for the signed-in user. Errors come back as messages.
class WorkoutActions {
  WorkoutActions(this._ref);

  final Ref _ref;

  Future<ActionResult<T>> _run<T>(
    Future<T> Function(WorkoutRepository repo, String userId) action,
  ) async {
    final user = _ref.read(currentUserProvider);
    if (user == null) return const ActionError('You are not signed in.');
    try {
      return ActionSuccess(await action(_ref.read(workoutRepositoryProvider), user.id));
    } on WorkoutInProgressException catch (e) {
      return ActionError('"${e.active.name}" is still in progress. Finish or discard it first.');
    } catch (e) {
      return ActionError(mapError(e).userMessage);
    }
  }

  /// Like [_run] but returns the in-progress workout instead of an error, so
  /// the UI can offer to resume it.
  Future<({String? startedId, Workout? alreadyActive, String? error})> _start(
    Future<String> Function(WorkoutRepository repo, String userId) action,
  ) async {
    final user = _ref.read(currentUserProvider);
    if (user == null) {
      return (startedId: null, alreadyActive: null, error: 'You are not signed in.');
    }
    try {
      final id = await action(_ref.read(workoutRepositoryProvider), user.id);
      return (startedId: id, alreadyActive: null, error: null);
    } on WorkoutInProgressException catch (e) {
      return (startedId: null, alreadyActive: e.active, error: null);
    } catch (e) {
      return (startedId: null, alreadyActive: null, error: mapError(e).userMessage);
    }
  }

  Future<({String? startedId, Workout? alreadyActive, String? error})> startFromDay(String dayId) =>
      _start((repo, id) => repo.startFromDay(id, dayId));

  Future<({String? startedId, Workout? alreadyActive, String? error})> startEmpty() =>
      _start((repo, id) => repo.startEmpty(id));

  Future<ActionResult<String>> addExercise(
    String workoutId,
    String exerciseId, {
    required int restSeconds,
  }) => _run((repo, id) => repo.addExercise(id, workoutId, exerciseId, restSeconds: restSeconds));

  Future<ActionResult<void>> removeExercise(String itemId) =>
      _run((repo, id) => repo.removeExercise(id, itemId));

  Future<ActionResult<void>> setSkipped(String itemId, {required bool skipped}) =>
      _run((repo, id) => repo.setSkipped(id, itemId, skipped: skipped));

  Future<ActionResult<void>> moveExercise(String itemId, int offset) =>
      _run((repo, id) => repo.moveExercise(id, itemId, offset));

  Future<ActionResult<void>> updateExerciseNotes(String itemId, String? notes) =>
      _run((repo, id) => repo.updateExerciseNotes(id, itemId, notes));

  Future<ActionResult<String>> addSet(String itemId) => _run((repo, id) => repo.addSet(id, itemId));

  Future<ActionResult<void>> removeSet(String setId) =>
      _run((repo, id) => repo.removeSet(id, setId));

  Future<ActionResult<void>> toggleSetType(String setId) =>
      _run((repo, id) => repo.toggleSetType(id, setId));

  Future<ActionResult<void>> updateSetValues(String setId, {double? weightKg, int? reps}) =>
      _run((repo, id) => repo.updateSetValues(id, setId, weightKg: weightKg, reps: reps));

  Future<ActionResult<void>> completeSet(String setId, {double? weightKg, required int reps}) =>
      _run((repo, id) => repo.completeSet(id, setId, weightKg: weightKg, reps: reps));

  Future<ActionResult<void>> uncompleteSet(String setId) =>
      _run((repo, id) => repo.uncompleteSet(id, setId));

  Future<ActionResult<void>> updateWorkoutNotes(String workoutId, String? notes) =>
      _run((repo, id) => repo.updateWorkoutNotes(id, workoutId, notes));

  Future<ActionResult<void>> updateDetails(
    String workoutId, {
    required String name,
    required DateTime startedAt,
    required DateTime endedAt,
  }) => _run(
    (repo, id) => repo.updateWorkoutDetails(
      id,
      workoutId,
      name: name,
      startedAt: startedAt,
      endedAt: endedAt,
    ),
  );

  Future<ActionResult<void>> delete(String workoutId) =>
      _run((repo, id) => repo.deleteWorkout(id, workoutId));

  Future<ActionResult<void>> finish(String workoutId) async {
    final result = await _run((repo, id) => repo.finish(id, workoutId));
    if (result.isSuccess) await _ref.read(restTimerProvider.notifier).skip();
    return result;
  }

  Future<ActionResult<void>> abandon(String workoutId) async {
    final result = await _run((repo, id) => repo.abandon(id, workoutId));
    if (result.isSuccess) await _ref.read(restTimerProvider.notifier).skip();
    return result;
  }
}

final workoutActionsProvider = Provider<WorkoutActions>(WorkoutActions.new);

// -----------------------------------------------------------------------------
// Rest timer
// -----------------------------------------------------------------------------

/// Device setting: alert with a notification when rest ends. On by default.
const restNotificationsSettingKey = 'rest_timer_notifications';

final restNotificationsEnabledProvider = StreamProvider<bool>(
  (ref) => ref
      .watch(appSettingsRepositoryProvider)
      .watchValue(restNotificationsSettingKey)
      .map((v) => v != 'off'),
);

/// The running (or paused) rest timer, persisted on the device so it
/// survives the app being closed. Null when no timer is shown.
class RestTimerController extends Notifier<RestTimer?> {
  String? get _key {
    final user = ref.read(currentUserProvider);
    return user == null ? null : 'rest_timer:${user.id}';
  }

  @override
  RestTimer? build() {
    ref.watch(currentUserProvider);
    unawaited(_restore());
    return null;
  }

  Future<void> _restore() async {
    final key = _key;
    if (key == null) return;
    try {
      final raw = await ref.read(appSettingsRepositoryProvider).getValue(key);
      if (raw == null) return;
      final timer = RestTimer.fromJson(jsonDecode(raw) as Map<String, Object?>);
      state = timer;
    } catch (e, st) {
      ref.read(appLoggerProvider).warning('Rest timer could not be restored', e, st);
    }
  }

  DateTime get _now => ref.read(clockProvider).nowUtc();

  /// Device setting: whether we already asked for notification permission.
  static const _askedKey = 'rest_timer_notifications_asked';

  Future<void> start(int seconds, {String? label}) async {
    if (seconds <= 0) return _set(null);
    final settings = ref.read(appSettingsRepositoryProvider);
    try {
      final enabled = (await settings.getValue(restNotificationsSettingKey)) != 'off';
      if (enabled && await settings.getValue(_askedKey) == null) {
        await settings.setValue(_askedKey, 'yes');
        await ref.read(restNotifierProvider).requestPermission();
      }
    } catch (e, st) {
      ref.read(appLoggerProvider).warning('Notification permission check failed', e, st);
    }
    await _set(RestTimer.start(seconds, _now, label: label));
  }

  /// Turns rest notifications on or off for this device.
  Future<void> setNotificationsEnabled({required bool enabled}) async {
    final settings = ref.read(appSettingsRepositoryProvider);
    await settings.setValue(restNotificationsSettingKey, enabled ? 'on' : 'off');
    if (enabled) {
      await settings.setValue(_askedKey, 'yes');
      await ref.read(restNotifierProvider).requestPermission();
    }
    await _set(state); // reschedule or cancel
  }

  Future<void> pause() async => state == null ? null : _set(state!.pause(_now));

  Future<void> resume() async => state == null ? null : _set(state!.resume(_now));

  Future<void> adjust(int seconds) async =>
      state == null ? null : _set(state!.adjust(seconds, _now));

  /// Stops and hides the timer.
  Future<void> skip() => _set(null);

  Future<void> _set(RestTimer? timer) async {
    state = timer;
    final key = _key;
    final settings = ref.read(appSettingsRepositoryProvider);
    final notifier = ref.read(restNotifierProvider);
    try {
      if (key != null) {
        await settings.setValue(key, timer == null ? null : jsonEncode(timer.toJson()));
      }
    } catch (e, st) {
      ref.read(appLoggerProvider).warning('Rest timer could not be saved', e, st);
    }

    final endsAt = timer?.endsAt;
    final enabled = (await settings.getValue(restNotificationsSettingKey)) != 'off';
    if (endsAt == null || !enabled || timer!.isFinished(_now)) {
      await notifier.cancel();
      return;
    }
    await notifier.schedule(
      endsAt,
      title: 'Rest is over',
      body: timer.label == null ? 'Time for your next set.' : 'Next: ${timer.label}',
    );
  }
}

final restTimerProvider = NotifierProvider<RestTimerController, RestTimer?>(
  RestTimerController.new,
);
