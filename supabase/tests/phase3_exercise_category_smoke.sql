-- Phase 3 smoke test: category vs muscle group migration. Run on a scratch
-- database (see phase1_schema_smoke.sql for the setup), applying the Phase 1
-- migrations, then this file's PRE step, then the Phase 3 migration:
--   psql -d scratch -v ON_ERROR_STOP=1 -f supabase/tests/local_auth_stub.sql \
--        -f supabase/migrations/20261102000100_core_schema.sql \
--        -f supabase/migrations/20261102000200_row_level_security.sql \
--        -f supabase/migrations/20261102000300_seed_system_exercises.sql
--   psql -d scratch -v ON_ERROR_STOP=1 -v step=pre -f supabase/tests/phase3_exercise_category_smoke.sql
--   psql -d scratch -v ON_ERROR_STOP=1 -f supabase/migrations/20261222000100_exercise_category_and_muscles.sql
--   psql -d scratch -v ON_ERROR_STOP=1 -v step=post -f supabase/tests/phase3_exercise_category_smoke.sql
-- Every check raises an exception if it does not hold.

\if :{?step}
\else
  \set step post
\endif

select :'step' = 'pre' as is_pre \gset

\if :is_pre
-- A custom exercise created before the migration (old shape).
insert into auth.users (id) values ('aaaaaaaa-0000-0000-0000-000000000001') on conflict do nothing;
insert into public.exercises (id, owner_id, name, primary_muscle_group, secondary_muscle_groups, equipment)
values ('11111111-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001',
        'My Row', 'back', '{biceps,shoulders,cardio}', 'cable')
on conflict (id) do nothing;
\else
insert into auth.users (id) values ('aaaaaaaa-0000-0000-0000-000000000001') on conflict do nothing;
do $$
declare
  r record;
begin
  -- Old custom exercise: category keeps the old value, muscles mapped.
  select * into r from public.exercises where id = '11111111-0000-0000-0000-000000000001';
  if found then
    assert r.category = 'back', 'custom category kept';
    assert r.primary_muscle_group = 'upper_back', 'custom primary mapped';
    assert r.secondary_muscle_groups = '{front_delts,biceps}'::public.muscle_group[]
        or r.secondary_muscle_groups = '{biceps,front_delts}'::public.muscle_group[],
      'custom secondary mapped, cardio dropped: ' || r.secondary_muscle_groups::text;
  end if;

  -- System exercises: all 58 have a category; cardio ones have no muscle.
  assert (select count(*) from public.exercises where owner_id is null) = 58, '58 system exercises';
  assert (select count(*) from public.exercises where owner_id is null and category is null) = 0,
    'every system exercise has a category';
  assert (select primary_muscle_group from public.exercises where name = 'Pull-Up') = 'lats',
    'Pull-Up primary is lats';
  assert (select category from public.exercises where name = 'Pull-Up') = 'back',
    'Pull-Up category is back';
  assert (select primary_muscle_group from public.exercises where name = 'Treadmill Run') is null,
    'cardio has no primary muscle';

  -- A new custom exercise without a primary muscle is allowed.
  insert into public.exercises (owner_id, name, category)
  values ('aaaaaaaa-0000-0000-0000-000000000001', 'Sled Push', 'other');

  -- Category is required.
  begin
    insert into public.exercises (owner_id, name) values ('aaaaaaaa-0000-0000-0000-000000000001', 'x');
    raise exception 'missing category was accepted';
  exception when not_null_violation then null;
  end;

  -- Secondary may not repeat the primary.
  begin
    insert into public.exercises (owner_id, name, category, primary_muscle_group, secondary_muscle_groups)
    values ('aaaaaaaa-0000-0000-0000-000000000001', 'y', 'legs', 'quads', '{quads}');
    raise exception 'secondary equal to primary was accepted';
  exception when check_violation then null;
  end;

  raise notice 'phase 3 exercise checks passed';
end $$;
\endif
