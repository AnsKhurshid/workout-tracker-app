import 'package:flutter/foundation.dart';

/// The rest timer (ARCHITECTURE.md §12). Pure and immutable.
///
/// Remaining time is always `endsAt − now` (never counted ticks), so it stays
/// right when the app is in the background, killed or restarted.
@immutable
class RestTimer {
  const RestTimer._({required this.totalSeconds, this.endsAt, this.pausedRemaining, this.label});

  /// Starts a timer of [seconds] at [now]. [label] names what follows, e.g.
  /// the exercise.
  factory RestTimer.start(int seconds, DateTime now, {String? label}) => RestTimer._(
    totalSeconds: seconds,
    endsAt: now.toUtc().add(Duration(seconds: seconds)),
    label: label,
  );

  /// Length the timer was started with, plus adjustments.
  final int totalSeconds;

  /// When a running timer ends (UTC). Null while paused.
  final DateTime? endsAt;

  /// Time left when paused. Null while running.
  final Duration? pausedRemaining;
  final String? label;

  bool get isPaused => pausedRemaining != null;

  Duration remaining(DateTime now) {
    final paused = pausedRemaining;
    if (paused != null) return paused;
    final left = endsAt!.difference(now.toUtc());
    return left.isNegative ? Duration.zero : left;
  }

  bool isFinished(DateTime now) => !isPaused && remaining(now) == Duration.zero;

  /// 0 at the start, 1 when finished.
  double progress(DateTime now) {
    if (totalSeconds <= 0) return 1;
    final left = remaining(now).inMilliseconds / (totalSeconds * 1000);
    return (1 - left).clamp(0, 1).toDouble();
  }

  RestTimer pause(DateTime now) => isPaused
      ? this
      : RestTimer._(totalSeconds: totalSeconds, pausedRemaining: remaining(now), label: label);

  RestTimer resume(DateTime now) => !isPaused
      ? this
      : RestTimer._(
          totalSeconds: totalSeconds,
          endsAt: now.toUtc().add(pausedRemaining!),
          label: label,
        );

  /// Adds (or with a negative value removes) [seconds], never below zero.
  RestTimer adjust(int seconds, DateTime now) {
    final left = remaining(now) + Duration(seconds: seconds);
    final clamped = left.isNegative ? Duration.zero : left;
    final total = (totalSeconds + seconds).clamp(0, 24 * 3600);
    return isPaused
        ? RestTimer._(totalSeconds: total, pausedRemaining: clamped, label: label)
        : RestTimer._(totalSeconds: total, endsAt: now.toUtc().add(clamped), label: label);
  }

  Map<String, Object?> toJson() => {
    'total': totalSeconds,
    'endsAt': endsAt?.toIso8601String(),
    'pausedMs': pausedRemaining?.inMilliseconds,
    'label': label,
  };

  /// Null if [json] is not a valid timer (e.g. written by another version).
  static RestTimer? fromJson(Map<String, Object?> json) {
    try {
      final endsAt = json['endsAt'] as String?;
      final pausedMs = json['pausedMs'] as int?;
      if ((endsAt == null) == (pausedMs == null)) return null;
      return RestTimer._(
        totalSeconds: json['total'] as int,
        endsAt: endsAt == null ? null : DateTime.parse(endsAt).toUtc(),
        pausedRemaining: pausedMs == null ? null : Duration(milliseconds: pausedMs),
        label: json['label'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}
