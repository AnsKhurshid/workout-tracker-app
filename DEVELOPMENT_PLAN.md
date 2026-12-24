# Gym Tracker v1.0 — Development Plan

Work proceeds in seven phases. Each phase ends with a pull request, a summary
(what was built, files changed, test results, outstanding items) and **explicit
approval before the next phase starts**.

Status legend: ✅ done · 🟡 in review · ⬜ not started

| Phase | Scope | Status |
|---|---|---|
| 1 | Analysis and planning | ✅ |
| 2 | Foundation and authentication | 🟡 |
| 3 | Workout management | ⬜ |
| 4 | Workout execution | ⬜ |
| 5 | History and analytics | ⬜ |
| 6 | Offline synchronisation | ⬜ |
| 7 | Testing and polishing | ⬜ |

---

## Phase 1 — Analysis and planning ✅

**Findings from inspection (2026-11-02)**

* The GitHub repository `AnsKhurshid/workout-tracker-app` was empty (no
  commits).
* The local folder `C:\Users\Kavtech\Desktop\gym-tracker` could not be inspected
  because the computer was not reachable at the time. If it contains existing
  work, it should be compared with this repository before Phase 2.

**Delivered**

* Flutter project initialised: `flutter create --org com.anskhurshid
  --project-name gym_tracker --platforms android,ios` (Flutter 3.47.9 stable,
  Dart 3.13.7). The default counter app is left untouched; it is replaced in
  Phase 2.
* `ARCHITECTURE.md`, `DATABASE_SCHEMA.md`, this plan, `README.md`.
* Draft Supabase migrations in `supabase/migrations/` and a smoke test in
  `supabase/tests/`, verified on PostgreSQL 16.
* Environment-file template and `.gitignore` rules (replaced by `.env.example` in Phase 2).

---

## Phase 2 — Foundation and authentication 🟡

Full report: [docs/phase-reports/PHASE_2_REPORT.md](docs/phase-reports/PHASE_2_REPORT.md).

**Delivered**

1. App setup: name "Gym Tracker", id `com.anskhurshid.gymtracker`, Android
   `minSdk 24`, iOS 15.0, auth deep link on both platforms, Inter font.
2. Configuration: `.env.example`, `EnvConfig` with validation, and a
   "Configuration required" screen.
3. Design system: palette, `AppTokens`, spacing/radii/sizes, typography, and
   dark and light Material 3 themes with every component themed. Dark is the
   default and the theme can be changed in Profile.
4. Shared widgets: buttons with loading state, text and password fields, empty,
   error, loading and skeleton states, section card, confirm dialog, snackbar
   helper, planned-feature placeholder.
5. Startup: splash, then config check, database open and Supabase init, with a
   retryable error screen.
6. Error handling: `AppFailure` hierarchy, `mapError`, redacting `AppLogger`,
   global error handlers.
7. Drift database v1: `profiles`, `app_settings`, `sync_outbox`,
   `sync_cursors`, plus schema snapshot. `Outbox` helper with
   coalescing and backoff.
8. Supabase: `SupabaseService` (single client access point, PKCE).
9. Auth: welcome, register (with email-confirmation handling), login, forgot
   password, reset password via deep link, logout. `AuthRepository` interface
   with a Supabase implementation. Session-expiry handling.
10. Navigation: GoRouter with four-tab `StatefulShellRoute`, pure
    `authRedirect` guard, refresh on auth changes.
11. Profile: name, email, KG/LBS (persisted locally, queued and uploaded),
    theme, logout, pending-sync indicator.
12. Home: greeting with real name and honest empty states. Workouts and
    Progress are placeholders that clearly say they are in development.
13. Tests: 87 passing (unit, repository, controller, router and widget tests).
    `flutter analyze` reports no issues.

**Not verified yet:** registration, login, password reset and profile upload
against a real Supabase project (no credentials were available), and builds
on a real Android or iOS device (no SDKs in the build environment).

## Phase 3 — Workout management ✅

Delivered (see [docs/phase-reports/PHASE_3_REPORT.md](docs/phase-reports/PHASE_3_REPORT.md)):

1. Category vs muscle group (open question 1, decided): new Supabase migration
   making `category` required and `primary_muscle_group` optional, with a
   finer muscle list. Smoke test in `supabase/tests/`.
2. Drift database v2: `exercises`, `workout_plans`, `plan_exercises`,
   `plan_exercise_sets`. The 58 system exercises are bundled and seeded on the
   device, so the library works offline from the first launch.
3. Exercise library: search (name, muscles, equipment), category filter and
   "My exercises", details, create/edit/delete custom exercises (system ones
   read-only), duplicate-name warning. Deleting a custom exercise also
   removes it from plans, after a confirmation that says how many.
4. Workout plans: list (active first, inactive section), create, rename,
   delete (soft, confirmed), duplicate (deep copy with new IDs),
   activate/deactivate.
5. Plan editor: add exercises from the library, remove, drag to reorder; per
   exercise: set template (warm-up or working, reps, weight in the user's
   unit), Quick fill "N × reps @ weight", rest time, notes.
6. Every change is written locally with its outbox entry in one transaction.
7. Tests: 123 passing, including plan CRUD, duplication independence,
   exercise assignment, reordering, system-exercise protection, validation,
   the v1 → v2 database migration and screen flows.

**Exit criteria met:** plans are fully manageable offline and every change is
queued in the outbox. Uploading the queue is Phase 6 (sync engine).

## Phase 4 — Workout execution ✅

Delivered (see [docs/phase-reports/PHASE_4_REPORT.md](docs/phase-reports/PHASE_4_REPORT.md)):

1. Drift database v3: `workouts`, `workout_exercises`, `workout_sets`, same
   columns as Postgres. Migration v2 → v3 tested.
2. Start from a plan (one transaction copies names, rest, notes and set
   targets, so later plan edits never change a workout) or Quick start
   (empty). Only one workout can be in progress; starting another offers
   Resume or Discard and start.
3. Active workout screen: elapsed time, "Last time" line and PREVIOUS column
   per set, weight/reps fields with suggestions shown as hints, one-tap tick,
   add/delete sets, warm-up vs working, bodyweight exercises (no weight
   column), skip, add exercise mid-workout, move up/down, remove, exercise
   and workout notes.
4. Every change is saved at once (typing is saved after a short pause), so a
   killed app reopens with the workout intact. A resume bar shows on every tab.
5. Rest timer: auto-starts on tick (Profile setting), start/pause/resume/
   skip/±15 s, based on the wall clock and saved on the device, so it survives
   a restart. Optional notification when rest ends (toggle in Profile).
6. Finish (confirms when sets are not ticked) shows a summary: duration,
   exercises, sets, volume. Discard (confirmed) keeps the workout as
   `abandoned`.
7. Tests: 152 passing, including snapshot independence, set logging and
   validation, previous performance, finish/abandon, restore after reopening
   the database, timer maths across simulated time, and screen flows.

Decisions used: open question 4 (keep abandoned workouts, excluded from
previous performance), 5 (suggest from the previous same-position set, then
the plan target, then empty) and 6 (include the notification, with a toggle).

**Exit criteria met:** a full workout can be logged offline and survives app
kill. Uploading workouts is Phase 6.

## Phase 5 — History and analytics ✅

Delivered (see [docs/phase-reports/PHASE_5_REPORT.md](docs/phase-reports/PHASE_5_REPORT.md)):

1. History (Workouts tab → History): finished workouts newest first, by
   month, with date, duration, exercises, sets and volume. Filter by plan or
   quick workouts; discarded workouts hidden unless "Show discarded" is on.
   Detail view; edit (sets, exercises, notes, name, date and times); delete
   with confirmation (soft delete).
2. Home: today's workout (open question 2: next day of the active plan done
   least recently, rest days passed over and mentioned), quick start, this
   week's workouts, sets and volume, week streak (open question 3), recent
   activity.
3. Progress tab: every exercise performed with its records (estimated 1RM,
   heaviest, most reps); per exercise a chart of estimated 1RM, top weight,
   volume or reps, its records and every session.
4. Tests: 188 passing, including Epley, volume rules, per-session aggregation,
   records, weekly stats and streak across the local/UTC date line, today's
   suggestion, history edit/delete and screen flows.

## Phase 6 — Offline synchronisation ⬜

1. Supabase remote data source per table (batched upsert, paginated pull).
2. Sync engine: dependency-ordered push, pull with cursors and overlap, merge
   rules, single-flight lock, triggers (write, start, resume, connectivity,
   manual), exponential backoff, failure isolation.
3. First sign-in full pull with progress; sign-out wipe with unsynced-data guard.
4. Sync status UI (last synced, pending count, failed rows with retry).
5. Tests with a fake remote: idempotent retries, no duplicates, older edit
   cannot overwrite newer, tombstones, partial failure, recovery after restart;
   against local Supabase: end-to-end push/pull between two simulated devices.

## Phase 7 — Testing and polishing ⬜

1. pgTAP RLS and constraint tests (`supabase test db`).
2. Widget tests for the active workout and plan editor; integration test of the
   main flow.
3. Error-state and empty-state review across all screens; accessibility
   (text scaling, contrast, tap targets); performance pass (long histories).
4. Final documentation update; "Definition of Done" checklist walk-through.

---

## Risks and mitigations

| Risk | Mitigation |
|---|---|
| Device clock wrong → LWW picks the wrong edit | Server clamps future timestamps; per-row granularity keeps conflicts rare; single user. |
| Schema drift between Drift and Postgres | One mapping per table in the sync registry with a round-trip test per table. |
| Password-reset deep link misconfigured | Configured for Android and iOS in Phase 2 and documented in ENVIRONMENT_SETUP.md. Still needs a manual test on a device against a real project. |
| Package churn (Riverpod 3, go_router 18) | Pin versions; upgrade only between phases. |
| Large local history slowing charts | Indexed queries, per-session aggregation in SQL, measured in Phase 7. |

---

## Open questions for approval

These affect behaviour or architecture. Each has a recommendation that will be
used unless you decide otherwise.

1. **Category vs primary muscle group.** *Decided:* keep them as separate
   fields. Category is required; primary muscle group is optional. Done in
   Phase 3.
2. **"Today's workout" on Home.** *Decided (Phase 5): next day of the active plan done least recently; rest days are passed over and mentioned.* v1 has no plan scheduling. *Recommendation:*
   suggest the active plan done least recently ("Up next"), clearly labelled as
   a suggestion; no scheduling table in v1.
3. **Workout streak definition.** *Decided (Phase 5): weeks in a row.* *Recommendation:* consecutive calendar weeks
   (Mon–Sun, device time zone) with at least one completed workout. Daily
   streaks punish rest days.
4. **Abandoned workouts.** *Used in Phase 4 (history part in Phase 5).* *Recommendation:* keep them with status `abandoned`
   (never silently delete data), hide them from history by default with a
   filter to show them, exclude them from stats and previous performance, and
   allow deleting them.
5. **Pre-filling set values.** *Used in Phase 4.* *Recommendation:* pre-fill each set's weight and
   reps from the previous performance for the same set position, falling back to
   the plan target, falling back to empty. Values are editable suggestions and
   a set only counts once ticked.
6. **Rest timer notification.** *Used in Phase 4.* Alerting while the phone is locked needs
   `flutter_local_notifications` and a notification permission prompt.
   *Recommendation:* include it, with a toggle in Profile.
7. **Platforms.** The project was created for Android and iOS only.
   *Recommendation:* keep it mobile-only for v1. Say if web or desktop matters.
8. **Account deletion.** Not in the spec, but the Apple App Store requires
   in-app account deletion for apps with sign-up. *Recommendation:* if App
   Store release is planned, add a small Supabase Edge Function in Phase 2/7;
   otherwise defer.
9. **Email confirmation on sign-up.** *Recommendation:* enable it in Supabase
   (safer), and show a "check your inbox" screen after registration.
10. **Supabase project.** *(Still open after Phase 2.)* Verifying auth needs a Supabase project URL and publishable key in a
    local `env/dev.json` (never committed) and the password-reset redirect URL
    configured. Do you already have a project, or should the setup steps be
    written for you to create one?
