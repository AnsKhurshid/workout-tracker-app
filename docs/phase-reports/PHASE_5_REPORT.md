# Phase 5 report: history and progress

Date: 2026-12-24. Branch `claude/project-thread-svcjr1`.

## Summary

Every finished workout (from a plan day or a quick start) now has a history
entry you can open, edit or delete. The Progress tab shows each exercise you
have done with its personal records and charts. Home shows what to do today,
this week's numbers, your streak and your latest workouts. Everything is
calculated on the phone from what you logged; nothing is sample data.

## 1. Decisions applied

| Question | What was built |
|---|---|
| 2. Today's workout | The active plan you did least recently (a plan never done comes first), and in it the day after the last one you did, wrapping back to Day 1. **Rest days:** they are passed over, and the card says so ("Day 3 · Rest is a rest day in your plan. Take it first if you need it."). "Choose another day" opens the plan. |
| 3. Streak | Weeks in a row (Monday to Sunday, your phone's time) with at least one completed workout. This week counts once you train; until then the streak still shows last week's count, so it only breaks after a whole week off. |
| 4. Discarded workouts | Hidden in history unless "Show discarded" is on; never counted in records, charts, week stats or streak. Read-only. |
| Quick workouts | In history (marked "Quick"), records, charts and stats, the same as plan workouts. |

## 2. Features

* **History** (Workouts tab → History): newest first, grouped by month. Each
  card shows the date, duration, exercises, sets and volume. Filter: all, quick
  workouts, or one plan.
* **Workout detail:** date and times, notes, stat tiles, and the sets of each
  exercise.
* **Edit a past workout:** name, date, start and end time, notes, and every
  exercise and set (tick/untick, change weight or reps, add or delete sets,
  add or remove exercises). No rest timer. Changes save as you make them.
* **Delete a workout** (asks first): it disappears from history, records and
  charts.
* **Progress tab:** each exercise you have done, with estimated 1RM, heaviest
  weight × reps (or most reps for bodyweight), number of sessions and last date.
* **Exercise progress:** record tiles; a chart of Est. 1RM, Top weight, Volume
  or Best reps (bodyweight: Best reps, Total reps); touch a point for its value;
  and a list of every session (tap to open that workout).
* **Home:** Today's workout with a Start button, Quick start, This week
  (workouts, sets done, volume, streak) and the last 3 workouts.

## 3. Calculations

* Only **ticked working sets** of **completed** workouts count (warm-ups are
  excluded from volume and records; "Sets done" on Home includes warm-ups).
* **Estimated 1RM** (Epley): weight × (1 + reps ÷ 30), best set per session; a
  single rep counts as the weight itself.
* **Volume:** sum of weight × reps. Bodyweight exercises show reps instead.

## 4. What you need to do

1. Install the new APK from the GitHub Actions run for this branch and try the
   checklist below. No new Supabase step in this phase.
2. Still to do before Phase 6, if not done yet: run
   `20261222000100_exercise_category_and_muscles.sql` and then
   `20261222000200_plan_days.sql` in the Supabase SQL Editor.

## 5. How to test on your phone

* Home: Today's workout shows a day of one of your plans. Start it, tick a few
  sets, finish. Home now suggests the next day and "This week" shows 1 workout.
* Do a quick workout too, and discard another.
* Workouts → History: both finished workouts are listed; the discarded one
  appears only with "Show discarded". Try the filter.
* Open a workout → Edit: change a weight, untick a set, change the end time,
  add a note, tap Done. The detail updates.
* Progress: your exercises are listed. Open one and switch between the chart
  measures. After a few workouts the chart shows a line.
* Delete a workout and check it is gone from History and Progress.
* Switch Profile to LBS: history, charts and records show lbs.

## 6. Tests

188 tests pass; `flutter analyze` is clean.

| Area | Tests |
|---|---|
| Epley, sessions, volume rules, records, performed exercises | `training_stats_test.dart` |
| Week stats and streak, including Sunday night vs Monday in Karachi time vs UTC | `training_stats_test.dart` |
| Today's suggestion: never-done plan first, next day, rest days, wrap, deleted day | `today_suggestion_test.dart` |
| History list, stats exclude discarded, edit, time validation, read-only discarded, delete, previous performance for past workouts | `workout_repository_test.dart` |
| Screens: Home after a workout, history open/edit/delete, Progress records and chart | `history_screens_test.dart` |

## 7. Known limitations

* Workouts and plans are still only on the phone until Phase 6 (sync).
* Charts space sessions evenly (one point per session), not by calendar gaps.
* History has no date-range filter yet; it is grouped by month.
* Password reset is still untested on a device (Supabase email not set up).

## 8. Next: Phase 6 (offline synchronisation)

Upload plans, days, exercises and workouts to Supabase and download them on
another device, with conflict handling. Needs both pending SQL steps run in
Supabase first.
