import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../logging/app_logger.dart';

/// Alerts the user when the rest timer ends while the phone is locked or the
/// app is in the background (open question 6).
abstract interface class RestNotifier {
  /// Asks for permission to show notifications (Android 13+, iOS). Returns
  /// whether notifications can be shown.
  Future<bool> requestPermission();

  /// Replaces any scheduled alert with one at [at].
  Future<void> schedule(DateTime at, {required String title, required String body});

  Future<void> cancel();
}

/// [RestNotifier] backed by `flutter_local_notifications`.
///
/// Uses an exact alarm when Android allows it and falls back to an inexact
/// one (which Android may delay slightly) when it does not. Failures are
/// logged and never break the workout screen.
class LocalRestNotifier implements RestNotifier {
  LocalRestNotifier(this._logger);

  final AppLogger _logger;
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<bool>? _initialised;

  static const _id = 4201;
  static const _channel = AndroidNotificationDetails(
    'rest_timer',
    'Rest timer',
    channelDescription: 'Tells you when your rest between sets is over.',
    importance: Importance.high,
    priority: Priority.high,
    category: AndroidNotificationCategory.alarm,
  );
  static const _details = NotificationDetails(
    android: _channel,
    iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
  );

  Future<bool> _init() => _initialised ??= () async {
    try {
      final ok = await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      );
      return ok ?? false;
    } catch (e, st) {
      _logger.warning('Notifications unavailable', e, st);
      return false;
    }
  }();

  @override
  Future<bool> requestPermission() async {
    if (!await _init()) return false;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        return await android?.requestNotificationsPermission() ?? false;
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ios = _plugin
            .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
        return await ios?.requestPermissions(alert: true, sound: true) ?? false;
      }
    } catch (e, st) {
      _logger.warning('Notification permission request failed', e, st);
    }
    return false;
  }

  @override
  Future<void> schedule(DateTime at, {required String title, required String body}) async {
    if (!await _init()) return;
    try {
      await _plugin.cancel(id: _id);
      var mode = AndroidScheduleMode.inexactAllowWhileIdle;
      if (defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        if (await android?.canScheduleExactNotifications() ?? false) {
          mode = AndroidScheduleMode.exactAllowWhileIdle;
        }
      }
      await _plugin.zonedSchedule(
        id: _id,
        scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
        notificationDetails: _details,
        androidScheduleMode: mode,
        title: title,
        body: body,
      );
    } catch (e, st) {
      _logger.warning('Scheduling the rest notification failed', e, st);
    }
  }

  @override
  Future<void> cancel() async {
    if (!await _init()) return;
    try {
      await _plugin.cancel(id: _id);
    } catch (e, st) {
      _logger.warning('Cancelling the rest notification failed', e, st);
    }
  }
}
