-- NeonLift cloud data: one row per app record, owned by the signed-in user.
-- Ids come from the app (UUIDs), so the phone and the database agree on every record.
-- Sync is "last write wins" by updated_at; deletes are kept as deleted = true so other devices see them.
-- No foreign keys between these tables, so rows can arrive in any order.

create table public.exercise_groups (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  updated_at timestamptz not null default now(),
  deleted boolean not null default false,
  name text not null default '',
  color_hex text not null default '#4de3ff',
  kind text not null default 'lifts' check (kind in ('lifts', 'hyrox')),
  sort_order integer not null default 0,
  days integer[] not null default '{}'
);

create table public.exercises (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  updated_at timestamptz not null default now(),
  deleted boolean not null default false,
  name text not null default '',
  color_hex text not null default '#4de3ff',
  tracking text not null default 'weightReps' check (tracking in ('weightReps', 'timeDistance', 'timeReps')),
  target double precision not null default 0,
  load_kg double precision not null default 0,
  sort_order integer not null default 0,
  on_today boolean not null default false,
  group_id uuid
);

create table public.entries (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  updated_at timestamptz not null default now(),
  deleted boolean not null default false,
  date timestamptz not null,
  weight_kg double precision not null default 0,
  reps integer not null default 0,
  sets integer not null default 0,
  seconds double precision not null default 0,
  exercise_id uuid,
  workout_id uuid
);

create table public.workout_sessions (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  updated_at timestamptz not null default now(),
  deleted boolean not null default false,
  started_at timestamptz not null,
  ended_at timestamptz,
  group_id uuid,
  group_name text not null default ''
);

create table public.bodyweight (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  updated_at timestamptz not null default now(),
  deleted boolean not null default false,
  date timestamptz not null,
  kg double precision not null,
  source text not null default 'manual'
);

create table public.cardio_sessions (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  updated_at timestamptz not null default now(),
  deleted boolean not null default false,
  date timestamptz not null,
  type text not null default 'run',
  metres double precision not null default 0,
  seconds double precision not null default 0,
  avg_heart_rate double precision,
  max_heart_rate double precision,
  zone_seconds double precision[],
  energy_kcal double precision,
  climb_metres double precision,
  source text not null default 'manual',
  source_name text,
  health_id text
);

-- Every table: only you can see or change your rows; updated_at moves on every change.
create or replace function public.touch_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['exercise_groups', 'exercises', 'entries', 'workout_sessions', 'bodyweight', 'cardio_sessions'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy "own rows: read" on public.%I for select to authenticated using (user_id = (select auth.uid()))', t);
    execute format('create policy "own rows: add" on public.%I for insert to authenticated with check (user_id = (select auth.uid()))', t);
    execute format('create policy "own rows: change" on public.%I for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))', t);
    execute format('create policy "own rows: remove" on public.%I for delete to authenticated using (user_id = (select auth.uid()))', t);
    execute format('create index %I on public.%I (user_id, updated_at)', t || '_user_updated', t);
    execute format('create trigger touch_updated_at before update on public.%I for each row execute function public.touch_updated_at()', t);
  end loop;
end $$;

-- Settings → Delete account: removes the user and, through the cascades, all their rows.
create or replace function public.delete_my_account() returns void
language sql security definer set search_path = '' as $$
  delete from auth.users where id = (select auth.uid());
$$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
