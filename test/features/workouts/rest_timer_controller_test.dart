import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/providers.dart';
import 'package:gym_tracker/core/services/clock.dart';
import 'package:gym_tracker/features/authentication/presentation/auth_providers.dart';
import 'package:gym_tracker/features/workouts/presentation/workout_providers.dart';

import '../../helpers/fakes.dart';
import '../../helpers/test_database.dart';

void main() {
  test('timer is persisted, restored after a restart, and drives the notification', () async {
    final db = newTestDatabase();
    addTearDown(db.close);
    final clock = FixedClock(DateTime.utc(2026, 12, 22, 10));
    final notifier = FakeRestNotifier();

    ProviderContainer app() {
      final c = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(clock),
          restNotifierProvider.overrideWithValue(notifier),
          currentUserProvider.overrideWithValue(testUser),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    final first = app();
    first.read(restTimerProvider);
    await first.read(restTimerProvider.notifier).start(120, label: 'Squat');
    expect(notifier.permissionRequests, 1, reason: 'asked once, on first use');
    expect(notifier.pending, clock.current.add(const Duration(seconds: 120)));
    first.dispose();

    // "Restart" 50 s later: a new container reads the stored timer.
    clock.advance(const Duration(seconds: 50));
    final second = app();
    second.read(restTimerProvider);
    await pumpEventQueue();
    final restored = second.read(restTimerProvider)!;
    expect(restored.remaining(clock.nowUtc()), const Duration(seconds: 70));
    expect(restored.label, 'Squat');

    // Pausing cancels the alert; resuming reschedules it.
    await second.read(restTimerProvider.notifier).pause();
    expect(notifier.pending, isNull);
    clock.advance(const Duration(minutes: 5));
    await second.read(restTimerProvider.notifier).resume();
    expect(notifier.pending, clock.current.add(const Duration(seconds: 70)));

    // Turning notifications off cancels; skip clears the stored timer.
    await second.read(restTimerProvider.notifier).setNotificationsEnabled(enabled: false);
    expect(notifier.pending, isNull);
    await second.read(restTimerProvider.notifier).skip();
    expect(second.read(restTimerProvider), isNull);
    expect(
      await db.select(db.appSettings).get(),
      isNot(contains(predicate((r) => '$r'.contains('rest_timer:')))),
    );
  });
}
