# Phase 3 completion report: exercise library and workout plans

Date: 2026-12-22 · Branch: `claude/project-thread-svcjr1` · Toolchain:
Flutter 3.47.9 / Dart 3.13.7

## Summary

You can now browse a library of 58 built-in exercises, search and filter it,
create your own exercises, and build workout plans: add exercises, drag them
into order, and set each one's sets (warm-up or working, reps, weight), rest
time and notes. Plans can be renamed, duplicated, deactivated and deleted.
Everything works offline and is saved on the phone, and every change is
queued for upload. **123 tests pass** (87 before, 36 new), `flutter analyze`
reports **no issues**, and `dart format` leaves the code unchanged.

**Not yet verified externally:** the new screens on a real phone (an APK is
built by GitHub Actions for you to test), and the new Supabase migration on
your Supabase project (it was tested on a scratch PostgreSQL 16 database).

## 1. Decision applied: category vs primary muscle group

You answered open question 1: keep them separate, with the primary muscle
group optional.

| Field | Values | Required |
|---|---|---|
| Category | Chest, Back, Shoulders, Biceps, Triceps, Legs, Core, Cardio, Other | Yes. Used by the library filter |
| Primary muscle | 19 specific muscles, e.g. Lats, Upper back, Front delts, Quads, Glutes | No |
| Secondary muscles | Same 19 muscles, any number, never the primary | No |

Example: Pull-Up is category **Back**, primary muscle **Lats**, secondary
**Biceps, Upper back**. Treadmill Run is **Cardio** with no primary muscle.

## 2. Features implemented

**Exercise library** (Workouts tab → book icon or the "Exercise library" card)
* 58 built-in exercises, available offline from the first launch.
* Search by name, muscle or equipment (every word must match, case ignored).
* Filter chips: All, My exercises, and each category.
* Details screen: category, muscles, equipment, weight type, instructions,
  and how many plans use it.
* Create, edit and delete your own exercises. Required: name and category.
  A warning appears if the name is already used (you can save anyway).
* Built-in exercises are read-only (no edit or delete).
* Deleting your own exercise asks first, says how many plans use it, and
  removes it from those plans.

**Workout plans** (Workouts tab)
* List with active plans first and an "Inactive plans" section.
* New plan: name and optional description.
* Plan menu: Edit name, Duplicate, Activate/Deactivate, Delete (confirmed).
* Duplicate makes a full copy with new IDs, named "… (copy)". Editing or
  deleting either one never changes the other.

**Plan editor**
* Add exercise: opens the library as a picker; you can also create a new
  exercise from there. New entries get 3 × 10 and your default rest time.
* Drag the handle to reorder; remove from the menu or the exercise screen.
* Exercise screen: per-set rows (tap the set number to switch warm-up "W" and
  working), reps, weight in your KG/LBS unit, add/remove sets, "Quick fill"
  (N sets × reps @ weight, warm-ups kept), rest time in 15-second steps,
  notes. Saved together with one Save; leaving with unsaved changes asks.
* Bodyweight exercises (e.g. Pull-Up, Plank) have no weight column.
* Each exercise shows a summary such as "1 warm-up + 3 × 8 @ 60 kg · Rest 1:45".

**Home**: "Today's workout" now says how many active plans you have and
links to them. Starting a workout is Phase 4, and the card says so.

## 3. Data and sync

* **Supabase migration** `supabase/migrations/20261222000100_exercise_category_and_muscles.sql`
  adds the required `category`, makes `primary_muscle_group` optional, switches
  muscles to the finer list, and gives the system exercises their curated
  values. Existing rows keep their old value as the category, so nothing is
  lost. Tested with `supabase/tests/phase3_exercise_category_smoke.sql`
  (before and after data, constraints).
* **Local database v2** adds `exercises`, `workout_plans`, `plan_exercises`
  and `plan_exercise_sets`, mirroring the server columns. Upgrading from the
  Phase 2 app keeps existing data (tested with Drift's schema verifier).
* **Every change** writes the rows and their outbox entries in one
  transaction. Deletes are soft (tombstones) so they can sync.
* **Not uploaded yet.** Plans and custom exercises stay on the phone until the
  sync engine (Phase 6). If you uninstall the app or switch phones before
  then, plans are lost.

## 4. What you need to do

1. **Run the new migration in Supabase** (recommended now, required before
   Phase 6): Supabase dashboard → SQL Editor → New query → paste the whole of
   `supabase/migrations/20261222000100_exercise_category_and_muscles.sql` →
   Run. Expected result: "Success. No rows returned". The Phase 3 app does
   not depend on it yet, because plans are not uploaded until Phase 6.
2. **Install the new APK** from the GitHub Actions run for this branch and try
   the checklist below.

## 5. How to test on your phone

* Workouts tab → "Exercise library" shows 58 exercises. Search "row", tap
  the Back chip, open Pull-Up: no Edit or Delete buttons.
* New exercise: leave everything empty and tap Create (errors shown). Name it
  "Deadlift" with category Legs: a "Name already used" warning appears.
* Create plan "Push Day", add Barbell Bench Press and Overhead Press.
* Open Bench Press: Quick fill 3 × 8 @ 60, tap "1" to make it a warm-up, add
  rest, Save. The plan shows the new summary.
* Drag Overhead Press above Bench Press; leave and reopen the plan.
* Switch Profile to LBS: weights show in lbs.
* Duplicate the plan, change the copy, check the original is unchanged.
* Deactivate and delete the copy.
* Turn on airplane mode and repeat a few steps: everything still works.

## 6. Tests

| Area | Tests |
|---|---|
| Plan CRUD, list order, privacy, soft delete, validation | `plan_repository_test.dart` |
| Duplication independence (edit/delete copy vs original) | `plan_repository_test.dart` |
| Exercise assignment, reorder, set template save, bodyweight | `plan_repository_test.dart` |
| System exercise protection, seeding, custom CRUD, duplicates, search | `exercise_repository_test.dart` |
| Database upgrade v1 → v2 | `migration_test.dart` |
| Summary text, rest format, validators | `plan_formatting_test.dart` |
| Screens: create plan → add → edit sets; unsaved changes; duplicate/deactivate/delete; library | `plan_screens_test.dart` |

## 7. Known limitations

* Plans and custom exercises are not uploaded to Supabase until Phase 6.
* Starting a workout from a plan is Phase 4.
* Reordering is by drag handle only (no "move up/down" buttons).
* Password reset is still untested on a device (Supabase email not set up).

## 8. Next: Phase 4 (workout execution)

Start a workout from a plan (snapshot) or empty, the active workout screen,
set logging, rest timer, autosave and restore after the app is closed.
Open questions 4 (abandoned workouts), 5 (pre-filling set values) and
6 (rest timer notification) affect Phase 4; the recommendations in
DEVELOPMENT_PLAN.md will be used unless you decide otherwise.
