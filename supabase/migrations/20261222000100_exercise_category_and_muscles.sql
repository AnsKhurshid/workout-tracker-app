-- Gym Tracker v1.0, Phase 3: exercise category and muscle groups are separate.
--
-- Decision (open question 1, answered by the product owner): keep "category"
-- and "primary muscle group" as two fields. Category is required and drives the
-- library filter (Chest, Back, ..., Cardio, Other). Primary muscle group is
-- optional and uses a finer list of muscles (e.g. Lats, Front delts), so the
-- two fields carry different information.
--
-- Existing rows keep their old value as the category, so nothing is lost. The
-- old coarse muscle value is mapped to the closest fine muscle (e.g. back ->
-- upper back); cardio/other have no muscle and become null. System exercises
-- then receive their curated values below.

-- 1. Category type (the old muscle_group values).
create type public.exercise_category as enum (
  'chest', 'back', 'shoulders', 'biceps', 'triceps', 'legs', 'core', 'cardio', 'other'
);

-- 2. Replace muscle_group with the finer muscle list.
alter type public.muscle_group rename to muscle_group_v1;

create type public.muscle_group as enum (
  'chest',
  'lats', 'upper_back', 'traps', 'lower_back',
  'front_delts', 'side_delts', 'rear_delts',
  'biceps', 'triceps', 'forearms',
  'abs', 'obliques', 'hip_flexors',
  'glutes', 'quads', 'hamstrings', 'adductors', 'calves'
);

-- Temporary helpers: ALTER COLUMN ... USING cannot contain subqueries.
create function public.tmp_phase3_map_muscle(m public.muscle_group_v1)
returns public.muscle_group
language sql immutable
set search_path = ''
as $$
  select (case m::text
    when 'chest' then 'chest'
    when 'back' then 'upper_back'
    when 'shoulders' then 'front_delts'
    when 'biceps' then 'biceps'
    when 'triceps' then 'triceps'
    when 'legs' then 'quads'
    when 'core' then 'abs'
    else null
  end)::public.muscle_group
$$;

create function public.tmp_phase3_map_muscles(ms public.muscle_group_v1[])
returns public.muscle_group[]
language sql immutable
set search_path = ''
as $$
  select coalesce(array_agg(distinct x order by x), '{}')
  from (select public.tmp_phase3_map_muscle(m) as x from unnest(ms) as m) s
  where x is not null
$$;

alter table public.exercises drop constraint exercises_secondary_excludes_primary;

-- 3. Add the category, filled from the old value.
alter table public.exercises add column category public.exercise_category;
update public.exercises set category = primary_muscle_group::text::public.exercise_category;
alter table public.exercises alter column category set not null;

-- 4. Convert the muscle columns; primary becomes optional.
alter table public.exercises alter column primary_muscle_group drop not null;
alter table public.exercises
  alter column primary_muscle_group type public.muscle_group
  using public.tmp_phase3_map_muscle(primary_muscle_group);

alter table public.exercises alter column secondary_muscle_groups drop default;
alter table public.exercises
  alter column secondary_muscle_groups type public.muscle_group[]
  using public.tmp_phase3_map_muscles(secondary_muscle_groups);
alter table public.exercises alter column secondary_muscle_groups set default '{}';

-- Defensive: the mapping is one-to-one, so a secondary should never equal the
-- primary, but never let the constraint below fail the migration.
update public.exercises
set secondary_muscle_groups = array_remove(secondary_muscle_groups, primary_muscle_group)
where primary_muscle_group = any (secondary_muscle_groups);

alter table public.exercises add constraint exercises_secondary_excludes_primary
  check (primary_muscle_group is null or not (primary_muscle_group = any (secondary_muscle_groups)));

drop function public.tmp_phase3_map_muscles(public.muscle_group_v1[]);
drop function public.tmp_phase3_map_muscle(public.muscle_group_v1);
drop type public.muscle_group_v1;

create index exercises_category_idx on public.exercises (category);

-- 5. Curated values for the system exercises (same IDs as the seed). Must
-- match lib/core/database/seed/system_exercises.dart. updated_at moves
-- forward so devices pick up the change.
update public.exercises as e
set category = v.category::public.exercise_category,
    primary_muscle_group = v.primary_muscle::public.muscle_group,
    secondary_muscle_groups = v.secondary_muscles::public.muscle_group[],
    updated_at = now()
from (values
  ('c8bee7ea-99c2-5dfc-99a5-845ff24957cd'::uuid, 'chest', 'chest', '{triceps,front_delts}'),
  ('c7350ae4-5c08-5490-a54d-9eda9e7a839e'::uuid, 'chest', 'chest', '{front_delts,triceps}'),
  ('7cfd945e-d8af-5bd5-8e65-72c30f4d16a8'::uuid, 'chest', 'chest', '{triceps,front_delts}'),
  ('41443a4d-4a2a-5f7e-aada-9a61e8008265'::uuid, 'chest', 'chest', '{front_delts,triceps}'),
  ('47afbffd-f487-5b63-a09e-391b662efadb'::uuid, 'chest', 'chest', '{}'),
  ('002b0fd6-0118-5cf4-ad94-87fb4da5d301'::uuid, 'chest', 'chest', '{front_delts}'),
  ('5fd8a04a-a881-5370-89f7-fe8b88945ec6'::uuid, 'chest', 'chest', '{triceps}'),
  ('2d5eeb8f-0ace-5a53-9c27-e2c2b7e6265a'::uuid, 'chest', 'chest', '{triceps,front_delts,abs}'),
  ('a53e478b-62f8-5b46-acca-7c06a8e00d67'::uuid, 'chest', 'chest', '{triceps,front_delts}'),
  ('a29adf6b-78b9-57fa-ad59-8c205c58d812'::uuid, 'back', 'lower_back', '{glutes,hamstrings,traps,forearms}'),
  ('a3b67c17-7c88-5a7e-8851-35357ab773ba'::uuid, 'back', 'lats', '{biceps,upper_back}'),
  ('f5c14b67-0faf-5058-9c49-26d4b502bde7'::uuid, 'back', 'lats', '{biceps}'),
  ('c8472bf4-4167-58b1-9398-a3aee77d6738'::uuid, 'back', 'lats', '{biceps,upper_back}'),
  ('9a4a2cdb-54ab-51c3-8665-7e815549ad4b'::uuid, 'back', 'upper_back', '{lats,biceps,rear_delts}'),
  ('576e4310-1942-5887-9dcb-9ecfd7b03d99'::uuid, 'back', 'lats', '{upper_back,biceps}'),
  ('f82f69e3-015f-5291-8f61-c9986a5ba1fa'::uuid, 'back', 'upper_back', '{lats,biceps}'),
  ('2cab2092-7099-5e14-bb05-9d73490db346'::uuid, 'back', 'upper_back', '{lats,biceps}'),
  ('31d17691-f703-5c09-b404-41e4628a4820'::uuid, 'back', 'lower_back', '{glutes,hamstrings}'),
  ('ede1d27c-4ad6-5564-9cea-3b1218f72dba'::uuid, 'shoulders', 'front_delts', '{triceps,side_delts}'),
  ('916f5ae5-66ac-57be-859d-be27b2e8ad2b'::uuid, 'shoulders', 'front_delts', '{triceps,side_delts}'),
  ('302c5900-f9f4-5fd9-b092-d1a9dbd0f7e6'::uuid, 'shoulders', 'side_delts', '{}'),
  ('a62ded68-145f-52ed-9560-048e8da279bd'::uuid, 'shoulders', 'side_delts', '{}'),
  ('39eedb1f-5f2a-5f1b-a939-e7ff4204b67c'::uuid, 'shoulders', 'front_delts', '{}'),
  ('39bb815e-6f64-518d-a1f7-64c85555d462'::uuid, 'shoulders', 'rear_delts', '{upper_back}'),
  ('f6047057-eecb-5be4-8aa9-23f5809449b9'::uuid, 'shoulders', 'rear_delts', '{upper_back}'),
  ('c7f8e9a9-46e4-54e3-bae8-3483a4a297c6'::uuid, 'back', 'traps', '{forearms}'),
  ('65d3a8d3-c1e4-5162-9d6d-ba039d0596d7'::uuid, 'biceps', 'biceps', '{forearms}'),
  ('4e379454-f56f-5c29-943e-5935e24f300a'::uuid, 'biceps', 'biceps', '{forearms}'),
  ('ebd34f64-da5a-5136-ac7b-3871db0b28b1'::uuid, 'biceps', 'biceps', '{forearms}'),
  ('d7f5d9aa-9295-516e-a3b2-b4f997deec96'::uuid, 'biceps', 'biceps', '{}'),
  ('847439ce-af3e-54dc-ace1-df69d2dd37f0'::uuid, 'biceps', 'biceps', '{}'),
  ('d5a3b008-803d-5531-b687-9acda0b06572'::uuid, 'triceps', 'triceps', '{}'),
  ('ca60792d-78d0-5b8b-9dc5-ff7c001b38ee'::uuid, 'triceps', 'triceps', '{}'),
  ('ebbde210-78b7-525b-b8dc-3734d1749087'::uuid, 'triceps', 'triceps', '{}'),
  ('d2581136-3221-5f4e-8d0a-8dfbede16c32'::uuid, 'triceps', 'triceps', '{chest,front_delts}'),
  ('6172cc7c-0548-5704-a431-33c41b17d1e2'::uuid, 'triceps', 'triceps', '{chest}'),
  ('80bde4bd-dc08-5b47-9f99-5cffeffb7523'::uuid, 'legs', 'quads', '{glutes,adductors,lower_back}'),
  ('1a0cb998-03c7-5951-b0b2-9be4dfb7c4db'::uuid, 'legs', 'quads', '{glutes,abs}'),
  ('9ca8bab3-3944-5236-8376-c64fe86f46d0'::uuid, 'legs', 'quads', '{glutes}'),
  ('b076ef29-fdb4-5b8c-9819-69efb47b1976'::uuid, 'legs', 'hamstrings', '{glutes,lower_back}'),
  ('56338e0e-c9a2-5d2a-a3e2-51bda509c0a0'::uuid, 'legs', 'quads', '{glutes}'),
  ('511f4560-f71f-5d9b-bbe4-28fdb3b4a190'::uuid, 'legs', 'quads', '{glutes}'),
  ('f5364502-633b-59fe-9828-ff0968e6b30f'::uuid, 'legs', 'quads', '{}'),
  ('f93c98dc-d2fa-569d-8ff7-a2f2cdc39411'::uuid, 'legs', 'hamstrings', '{}'),
  ('75aa111e-a9e5-5b85-8fbd-6786833dd6d1'::uuid, 'legs', 'glutes', '{hamstrings}'),
  ('4a2fe152-4997-5238-85ad-d1bd27457c33'::uuid, 'legs', 'calves', '{}'),
  ('0c35eb8b-cbdf-5c1a-8e51-005ee97165f9'::uuid, 'legs', 'quads', '{glutes,abs}'),
  ('adf9b811-89e8-5cba-97f2-bca95b887fd4'::uuid, 'core', 'abs', '{obliques,front_delts}'),
  ('4b19c24c-dfed-52e7-80b7-ca74ae1beffd'::uuid, 'core', 'abs', '{}'),
  ('0434944d-943f-5b27-b2c4-87c5ba7ad637'::uuid, 'core', 'abs', '{hip_flexors}'),
  ('1923be20-19fc-5d2b-920f-cbf640413e78'::uuid, 'core', 'abs', '{}'),
  ('192b6b1e-c7e6-5a33-9e27-fc16bce81f77'::uuid, 'core', 'obliques', '{abs}'),
  ('ef4ab2ba-3b42-5826-9440-53a4b41807fa'::uuid, 'core', 'abs', '{lats}'),
  ('8988cbfb-e667-560f-ba6a-1135a62caca2'::uuid, 'cardio', null, '{quads,calves}'),
  ('ee4cd478-2226-5169-80b7-1cf819f95c6d'::uuid, 'cardio', null, '{quads}'),
  ('9958fcf0-62e7-553b-b166-a3fcd4968fef'::uuid, 'cardio', null, '{upper_back,quads}'),
  ('746540c8-3912-5111-bba6-0f582dfa0612'::uuid, 'cardio', null, '{calves}'),
  ('7c104e88-d5b8-58e5-bbf4-a6f9f53123ef'::uuid, 'other', 'forearms', '{traps,abs}')
) as v (id, category, primary_muscle, secondary_muscles)
where e.id = v.id and e.owner_id is null;
