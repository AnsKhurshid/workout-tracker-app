# Gym Tracker

A simple, modern, offline-first gym workout tracker built with Flutter and
Supabase. Create workout plans, log sets, reps and weights on a fast active
workout screen, see what you lifted last time, and track progress over time.

> **Status: Phase 5 (history and progress) complete, awaiting approval.**
> Accounts, profile and settings work against Supabase (verified on an
> Android phone). The exercise library, workout plans and logging workouts
> work fully offline on the device. History, records, charts and Home
> statistics work too. Cloud sync for plans and workouts (Phase 6) is not
> built yet. See
> [DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md).

## What works today

| Area | Status |
|---|---|
| Welcome, registration, login, logout | Implemented. Verified on an Android phone against a real Supabase project |
| Forgot/reset password | Implemented. Not verified on a device yet (Supabase email sending not set up) |
| Route protection (signed out / signed in / password recovery / session expired) | Implemented and tested |
| Profile: display name, email, KG/LBS, theme | Implemented. Saved on the device and uploaded to Supabase when reachable |
| Dark and light themes (dark by default) | Implemented |
| Exercise library: 58 built-in exercises, search, category filter, custom exercises | Implemented. Works offline; custom exercises are queued for upload (Phase 6) |
| Workout plans: create, rename, duplicate, activate/deactivate, delete | Implemented. Works offline; changes are queued for upload (Phase 6) |
| Plan days: Day 1, Day 2… inside each plan; add, rename, reorder, duplicate, delete; rest days | Implemented. Existing plans were moved into a "Day 1" |
| Day editor: add/remove/reorder exercises, sets (warm-up/working, reps, weight), rest, notes | Implemented |
| Home dashboard | Greeting and honest empty states. Shows how many active plans you have; no fake statistics |
| Start a workout from a plan day or Quick start; log sets; previous performance; add/skip/reorder exercises; notes | Implemented. Saved on every change and restored after the app is closed; queued for upload (Phase 6) |
| Rest timer with optional notification; finish summary; discard | Implemented. Notification needs permission; toggle in Profile |
| History: list, filter, details, edit and delete past workouts | Implemented. Quick workouts included |
| Progress tab: records, charts of est. 1RM, top weight, volume, reps | Implemented |
| Home: today's workout, this week, streak, recent activity | Implemented, from your own logged data only |

## Documentation

| Document | What it covers |
|---|---|
| [ENVIRONMENT_SETUP.md](ENVIRONMENT_SETUP.md) | Toolchain, Supabase setup, `.env`, running, deep links, troubleshooting |
| [ARCHITECTURE.md](ARCHITECTURE.md) | Layers, structure, local-first data flow, sync design, auth, navigation, UI, decisions |
| [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) | Postgres tables, relationships, RLS, business rules, local SQLite schema |
| [DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md) | Phases, status, risks, open questions |
| [docs/phase-reports/](docs/phase-reports/) | Completion report for each phase |

## Tech stack

Flutter 3.47 / Dart 3.13 · Material 3 · Riverpod 3 · GoRouter 18 · Drift
(SQLite) · Supabase (Auth, Postgres with RLS) · Inter font

## Quick start

```bash
flutter pub get
cp .env.example .env        # then fill in your Supabase URL and publishable key
flutter run --dart-define-from-file=.env
```

You need a Supabase project with the migrations from `supabase/migrations/`
applied and the auth redirect URL configured. See
[ENVIRONMENT_SETUP.md](ENVIRONMENT_SETUP.md) for the full steps.

Without a `.env`, the app opens on a "Configuration required" screen that
lists what is missing.

## How it works (short version)

* **Local first.** Everything the user changes is written to the on-device
  SQLite database first, together with an outbox entry, in one transaction.
  Uploading to Supabase happens afterwards and retries when offline.
* **Authentication.** Supabase email/password with PKCE deep links. The
  router redirects based on one auth status stream: signed out → Welcome,
  signed in → Home, reset link → "Choose a new password".
* **Data isolation.** Supabase Row Level Security on every table. On the
  device, data is keyed by user id and is kept (not deleted) on logout.
* **Configuration.** Supabase URL and publishable key are compiled in from
  `.env` with `--dart-define-from-file`. No secrets live in the repository.

## Testing

```bash
dart format --set-exit-if-changed lib test
flutter analyze
flutter test
```

The Flutter tests use an in-memory database and fakes for Supabase, so they
need no credentials or network.

Database smoke test on a scratch PostgreSQL 15+ database (no Supabase needed):

```bash
psql -d scratch -v ON_ERROR_STOP=1 \
  -f supabase/tests/local_auth_stub.sql \
  -f supabase/migrations/20261102000100_core_schema.sql \
  -f supabase/migrations/20261102000200_row_level_security.sql \
  -f supabase/migrations/20261102000300_seed_system_exercises.sql
psql -d scratch -v ON_ERROR_STOP=1 -v step=pre -f supabase/tests/phase3_exercise_category_smoke.sql
psql -d scratch -v ON_ERROR_STOP=1 -f supabase/migrations/20261222000100_exercise_category_and_muscles.sql
psql -d scratch -v ON_ERROR_STOP=1 -v step=post -f supabase/tests/phase3_exercise_category_smoke.sql
psql -d scratch -v ON_ERROR_STOP=1 -v step=pre -f supabase/tests/plan_days_smoke.sql
psql -d scratch -v ON_ERROR_STOP=1 -f supabase/migrations/20261222000200_plan_days.sql
psql -d scratch -v ON_ERROR_STOP=1 -v step=post -f supabase/tests/plan_days_smoke.sql
```

(`phase1_schema_smoke.sql` targets the Phase 1 schema, so run it before the
Phase 3 migration.)

## Known limitations

* Supabase's built-in email service only sends to project team members and is
  rate-limited; configure SMTP to test sign-up with other addresses.
* The full background sync engine arrives in Phase 6. Until then, only the
  profile uploads its own changes. Plans, custom exercises and workouts are
  saved on the device and queued for upload, but do not reach Supabase yet.
* On some Android phones the rest notification can arrive a few seconds late
  if the app is not allowed to use exact alarms.

## Project structure

```
lib/            Flutter app (feature-oriented; see ARCHITECTURE.md §4)
test/           Unit, repository, controller, router and widget tests
supabase/       SQL migrations and database smoke test
drift_schemas/  Local database schema snapshots
assets/fonts/   Inter font and licence
docs/           Phase reports
```
