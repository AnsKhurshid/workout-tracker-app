import 'package:flutter/foundation.dart';

import '../../workout_plans/domain/workout_plan.dart';

/// A finished workout started from a plan, for choosing what comes next.
typedef PlanWorkout = ({String planId, String? planDayId, DateTime endedAt});

/// "Today's workout" on Home: the next day of the plan done least recently.
@immutable
class TodaySuggestion {
  const TodaySuggestion({
    required this.plan,
    required this.day,
    this.lastDone,
    this.skippedRestDays = const [],
  });

  final WorkoutPlan plan;
  final PlanDay day;

  /// When this plan was last finished (null if never).
  final DateTime? lastDone;

  /// Rest days that come between the last day done and [day].
  final List<PlanDay> skippedRestDays;

  /// Plans have no schedule (open question 2), so this picks:
  ///
  /// 1. among active plans that have a day that can be started, the one done
  ///    least recently (never done first, then by name);
  /// 2. in that plan, the day after the last one done (wrapping round), or
  ///    the first day if none was done yet. Rest days in between are passed
  ///    over and reported in [skippedRestDays], so Home can mention them.
  static TodaySuggestion? choose(List<PlanDetail> plans, List<PlanWorkout> history) {
    final candidates = [
      for (final p in plans)
        if (p.plan.isActive && p.days.any((d) => d.canStart)) p,
    ];
    if (candidates.isEmpty) return null;

    PlanWorkout? lastOf(String planId) {
      PlanWorkout? last;
      for (final w in history) {
        if (w.planId != planId) continue;
        if (last == null || w.endedAt.isAfter(last.endedAt)) last = w;
      }
      return last;
    }

    final withLast = [for (final p in candidates) (plan: p, last: lastOf(p.plan.id))]
      ..sort((a, b) {
        final la = a.last?.endedAt;
        final lb = b.last?.endedAt;
        if (la == null && lb != null) return -1;
        if (lb == null && la != null) return 1;
        if (la != null && lb != null && la != lb) return la.compareTo(lb);
        return a.plan.plan.name.toLowerCase().compareTo(b.plan.plan.name.toLowerCase());
      });
    final chosen = withLast.first;
    final days = chosen.plan.days;

    final lastIndex = chosen.last?.planDayId == null
        ? -1
        : days.indexWhere((d) => d.id == chosen.last!.planDayId);
    final skipped = <PlanDay>[];
    for (var step = 1; step <= days.length; step++) {
      final day = days[(lastIndex + step) % days.length];
      if (day.canStart) {
        return TodaySuggestion(
          plan: chosen.plan.plan,
          day: day,
          lastDone: chosen.last?.endedAt,
          skippedRestDays: chosen.last == null ? const [] : skipped,
        );
      }
      if (day.isRestDay) skipped.add(day);
    }
    return null; // Unreachable: the plan has a day that can be started.
  }
}
