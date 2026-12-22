-- Plan days smoke test. Run on a scratch database after the Phase 1 and
-- Phase 3 migrations: this file's PRE step, then the plan days migration,
-- then the POST step:
--   psql -d scratch -v ON_ERROR_STOP=1 -v step=pre -f supabase/tests/plan_days_smoke.sql
--   psql -d scratch -v ON_ERROR_STOP=1 -f supabase/migrations/20261222000200_plan_days.sql
--   psql -d scratch -v ON_ERROR_STOP=1 -v step=post -f supabase/tests/plan_days_smoke.sql
-- Every check raises an exception if it does not hold.

\if :{?step}
\else
  \set step post
\endif

select :'step' = 'pre' as is_pre \gset

\if :is_pre
-- A plan with two exercises and an empty plan, created before days existed.
insert into auth.users (id) values ('aaaaaaaa-0000-0000-0000-000000000001') on conflict do nothing;
insert into public.workout_plans (id, user_id, name)
values ('22222222-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'Old plan'),
       ('22222222-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001', 'Empty plan');
insert into public.plan_exercises (id, user_id, plan_id, exercise_id, position)
select gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-000000000001',
       '22222222-0000-0000-0000-000000000001', e.id, row_number() over (order by e.name) - 1
from (select id, name from public.exercises where owner_id is null order by name limit 2) e;
\else
do $$
declare
  day_id uuid;
  other_plan uuid := '22222222-0000-0000-0000-000000000003';
  other_day uuid;
  u uuid := 'aaaaaaaa-0000-0000-0000-000000000001';
begin
  -- Existing exercises moved into "Day 1"; the empty plan got no day.
  select id into strict day_id from public.plan_days
   where plan_id = '22222222-0000-0000-0000-000000000001' and name = 'Day 1' and position = 0;
  assert (select count(*) from public.plan_exercises where plan_day_id = day_id) = 2,
    'both exercises in Day 1';
  assert not exists (select 1 from public.plan_days
                      where plan_id = '22222222-0000-0000-0000-000000000002'), 'no day for empty plan';
  assert not exists (select 1 from public.plan_exercises where plan_day_id is null), 'no orphans';

  -- A day of another plan cannot hold this plan's exercise.
  insert into public.workout_plans (id, user_id, name) values (other_plan, u, 'Other');
  insert into public.plan_days (user_id, plan_id, name, position)
  values (u, other_plan, 'Day 1', 0) returning id into other_day;
  begin
    update public.plan_exercises set plan_day_id = other_day
     where plan_id = '22222222-0000-0000-0000-000000000001';
    raise exception 'day of another plan was accepted';
  exception when foreign_key_violation then null;
  end;

  -- Deleting a day removes its exercises; a workout started from it keeps
  -- its history and only loses the link.
  insert into public.workouts (id, user_id, plan_id, plan_day_id, name, started_at)
  values ('33333333-0000-0000-0000-000000000001', u,
          '22222222-0000-0000-0000-000000000001', day_id, 'Old plan - Day 1', now());
  delete from public.plan_days where id = day_id;
  assert not exists (select 1 from public.plan_exercises
                      where plan_id = '22222222-0000-0000-0000-000000000001'), 'cascade';
  assert (select plan_day_id is null and plan_id is not null from public.workouts
           where id = '33333333-0000-0000-0000-000000000001'), 'workout kept, day link cleared';

  -- Name rules.
  begin
    insert into public.plan_days (user_id, plan_id, name, position) values (u, other_plan, '  ', 1);
    raise exception 'blank day name accepted';
  exception when check_violation then null;
  end;

  -- New days are training days unless marked as rest.
  assert (select not is_rest_day from public.plan_days where id = other_day), 'default not rest';

  -- RLS is on.
  assert (select relrowsecurity from pg_class where oid = 'public.plan_days'::regclass), 'rls';
  raise notice 'plan days smoke test passed';
end $$;
\endif
