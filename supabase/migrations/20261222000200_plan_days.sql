-- =============================================================================
-- Plan days: a layer between a workout plan and its exercises.
--
--   workout_plans  ->  plan_days ("Day 1 - Push", "Day 2 - Pull", ...)
--                  ->  plan_exercises  ->  plan_exercise_sets
--
-- Days are named and kept in order (position); they are not tied to weekdays.
-- A day can be marked as a rest day.
-- A workout is started from one day. Existing plan exercises are moved into a
-- new "Day 1" of their plan, so no data is lost.
-- =============================================================================

create table public.plan_days (
  id                uuid primary key default gen_random_uuid(),
  user_id           uuid not null references auth.users (id) on delete cascade,
  plan_id           uuid not null,
  name              text not null check (char_length(btrim(name)) between 1 and 100),
  position          integer not null check (position >= 0),
  -- A rest day holds no exercises and cannot be started (enforced in the app).
  is_rest_day       boolean not null default false,
  notes             text check (notes is null or char_length(notes) <= 2000),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  deleted_at        timestamptz,
  server_updated_at timestamptz not null default now(),
  constraint plan_days_id_user_key unique (id, user_id),
  -- Lets plan_exercises check that its day belongs to the same plan.
  constraint plan_days_id_plan_user_key unique (id, plan_id, user_id),
  constraint plan_days_plan_fk foreign key (plan_id, user_id)
    references public.workout_plans (id, user_id) on delete cascade
);

create index plan_days_plan_idx on public.plan_days (plan_id, position);
create index plan_days_user_sync_idx on public.plan_days (user_id, server_updated_at);

create trigger plan_days_sync_guard before insert or update on public.plan_days
  for each row execute function public.sync_guard();

alter table public.plan_days enable row level security;

-- Parent ownership is enforced by the composite foreign key, as for the
-- other plan tables.
create policy "plan_days: owner all" on public.plan_days
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- -----------------------------------------------------------------------------
-- plan_exercises.plan_day_id
-- -----------------------------------------------------------------------------

alter table public.plan_exercises add column plan_day_id uuid;

-- One "Day 1" per existing plan that has exercises (deleted ones included, so
-- their tombstones stay consistent).
insert into public.plan_days (user_id, plan_id, name, position, created_at, updated_at, deleted_at)
select p.user_id, p.id, 'Day 1', 0, p.created_at, p.updated_at, p.deleted_at
from public.workout_plans p
where exists (select 1 from public.plan_exercises pe where pe.plan_id = p.id);

update public.plan_exercises pe
set plan_day_id = d.id
from public.plan_days d
where d.plan_id = pe.plan_id
  and pe.plan_day_id is null;

alter table public.plan_exercises
  alter column plan_day_id set not null,
  add constraint plan_exercises_day_fk foreign key (plan_day_id, plan_id, user_id)
    references public.plan_days (id, plan_id, user_id) on delete cascade;

create index plan_exercises_day_idx on public.plan_exercises (plan_day_id, position);

-- -----------------------------------------------------------------------------
-- workouts.plan_day_id: which day a workout was started from (provenance only)
-- -----------------------------------------------------------------------------

alter table public.workouts
  add column plan_day_id uuid,
  add constraint workouts_plan_day_fk foreign key (plan_day_id, user_id)
    references public.plan_days (id, user_id) on delete set null (plan_day_id);

create index workouts_plan_day_idx on public.workouts (plan_day_id);
