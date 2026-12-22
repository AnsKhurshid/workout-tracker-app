# Phase 4 report: logging workouts

Date: 2026-12-22. Branch `claude/project-thread-svcjr1` (PR #2, which now
holds Phases 3 and 4).

## Summary

You can now start a workout from a plan or from Quick start, log every set on
one screen, see what you did last time, use a rest timer, and finish or
discard the workout. Everything is saved on the phone the moment it changes,
so closing the app (or the phone killing it) loses nothing: open the app
again and the workout is still there, with a resume bar on every tab.

Workouts are saved on the device and queued for upload. Uploading them to
Supabase is Phase 6, the same as plans.

## 1. Decisions applied

| Open question | What was built |
|---|---|
| 4. Abandoned workouts | "Discard workout" asks first, then keeps the workout with status `abandoned`. Abandoned workouts are never used for "Last time" or the summary. Showing or deleting them is part of history (Phase 5). |
| 5. Pre-filling set values | Each set shows a suggestion: the same set from your last finished workout of that exercise, else the plan target, else nothing. Suggestions are grey hints. Ticking a set with an empty field uses the hint; nothing is saved for a set you never tick. |
| 6. Rest timer notification | Included. When rest ends, the phone shows "Rest over" even if locked. Android asks for permission the first time. Can be turned off in Profile. |

## 2. Features

* **Start a workout** from a plan (button on the plan, or the plan's menu) or
  with Quick start on Home. Starting from a plan copies exercises, sets,
  targets, rest and notes into the workout, so editing the plan later never
  changes a past or running workout. Only one workout can be running; if you
  try to start another you can Resume it, or Discard it and start the new one.
* **Active workout screen**: name and running time; per exercise, a
  "Last time" line and a PREVIOUS column per set; weight and reps fields; a
  tick button to complete a set (tap again to undo). Bodyweight exercises
  have no weight field.
* **Change the workout as you go**: add or delete sets, switch a set between
  warm-up (W) and working, add an exercise from the library (or create a new
  one), skip, move up or down, or remove an exercise, and add notes to an
  exercise or the whole workout.
* **Rest timer**: starts by itself when you tick a set (can be switched off in
  Profile), uses the exercise's rest time, and offers −15 s, +15 s, pause,
  resume and skip. It runs on the real clock, so time in the background
  counts, and it is restored after the app is reopened.
* **Finish**: asks first, and says how many sets are not ticked (those are
  not counted). Then a summary shows duration, exercises, sets done, and
  volume (weight × reps of ticked working sets) and a per-exercise list.
* **Profile → Workouts**: default rest time, auto-start rest timer, rest
  timer notifications.

## 3. Data

* Local database version 3 adds `workouts`, `workout_exercises` and
  `workout_sets`, with the same columns as the Supabase tables created in
  Phase 1. The upgrade from version 2 keeps your plans and exercises (tested).
* Every change is written together with its outbox entry in one transaction.
* No new Supabase migration in this phase.

## 4. What you need to do

1. If you have not yet run the Phase 3 migration
   (`supabase/migrations/20261222000100_exercise_category_and_muscles.sql`) in
   the Supabase SQL Editor, it is still needed before Phase 6.
2. Install the new APK from the GitHub Actions run for this branch and try
   the checklist below. Installing over the previous version keeps your
   plans.

## 5. How to test on your phone

* Open a plan with exercises and tap **Start workout**. Tick set 1 without
  typing: it saves the plan target and the rest timer starts.
* Type different reps on set 2 and tick it. Try −15 s, +15 s, pause, skip.
* Lock the phone during a rest: a "Rest over" notification appears when it
  ends (allow notifications when asked).
* Add a set, make one a warm-up (tap its number), add an exercise, skip one,
  move one, add a note.
* Close the app fully (swipe it away) and open it again: the workout and the
  timer are still there. Go to another tab: the resume bar is shown.
* Finish with one set unticked: the dialog warns you; check the summary.
* Start the same plan again: "Last time" and the PREVIOUS column show what
  you just did, and the hints use it.
* Quick start → add an exercise → Discard workout.
* Try a workout in airplane mode: everything works.

## 6. Tests

152 tests pass; `flutter analyze` is clean.

| Area | Tests |
|---|---|
| Start from plan (snapshot), quick start, one running workout | `workout_repository_test.dart` |
| Snapshot not changed by later plan edits | `workout_repository_test.dart` |
| Set logging, validation, bodyweight, add/remove/reorder/skip | `workout_repository_test.dart` |
| Previous performance (ignores abandoned and the current workout) | `workout_repository_test.dart` |
| Finish and abandon; restore after reopening the database | `workout_repository_test.dart` |
| Suggestions, summary/volume, timer maths across simulated time | `workout_domain_test.dart` |
| Rest timer saved, restored after restart, notification scheduled/cancelled | `rest_timer_controller_test.dart` |
| Database upgrade v2 → v3 and v1 → v3 | `migration_test.dart` |
| Screens: plan → start → tick → rest → finish → summary; quick start → add → resume bar → discard | `workout_screens_test.dart` |

## 7. Known limitations

* Workouts are not uploaded to Supabase until Phase 6.
* No history list or charts yet (Phase 5). Finished workouts are stored and
  used for "Last time".
* If Android does not allow exact alarms for the app, the rest notification
  can be a few seconds late. The timer on screen is always exact.
* The notification was built and tested with a fake in automated tests; it
  needs a check on a real phone (checklist above).
* Exercises are reordered with Move up / Move down, not drag.
* Password reset is still untested on a device (Supabase email not set up).

## 8. Next: Phase 5 (history and analytics)

Workout history with details, editing and deleting past workouts, the
Progress tab (charts, personal records, streak) and Home statistics. Open
questions 2 (Today's workout) and 3 (streak definition) affect Phase 5.
