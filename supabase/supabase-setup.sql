-- =====================================================================
-- LiftLog – Datenbank einrichten (Supabase → SQL Editor)
-- VORHER: unter Authentication → Users die Benutzer brian, mo und dino anlegen
--         (E-Mail brian@liftlog.app, mo@liftlog.app, dino@liftlog.app, „Auto Confirm User“ an).
-- Dann dieses ganze Skript einfügen und auf „Run“ drücken.
-- Man kann es gefahrlos mehrmals ausführen.
-- =====================================================================

-- 1) Trainingspläne. Ändern oder Löschen geht absichtlich NICHT – Pläne bleiben für immer.
create table if not exists public.plans (
  id         text primary key,
  name       text not null,
  weeks      int  not null default 4 check (weeks between 1 and 52),
  added      date not null default current_date,
  days       jsonb not null,
  created_by uuid default auth.uid() references auth.users on delete set null,
  created_at timestamptz not null default now()
);

-- 2) Profile: Name, Admin ja/nein, aktiver Plan. Angelegt werden sie nur vom Admin.
create table if not exists public.profiles (
  id          uuid primary key references auth.users on delete cascade,
  name        text not null,
  is_admin    boolean not null default false,
  active_plan text references public.plans
);
alter table public.profiles add column if not exists avatar text check (length(avatar) < 150000);  -- Profilbild (klein) oder Emoji

-- 3) Wer welchen Plan bekommen hat („gepusht“ vom Admin)
create table if not exists public.plan_access (
  plan_id   text not null references public.plans on delete cascade,
  user_id   uuid not null references auth.users on delete cascade,
  pushed_at timestamptz not null default now(),
  primary key (plan_id, user_id)
);

-- 4) Trainings: jeder sieht und ändert NUR seine eigenen.
create table if not exists public.sessions (
  id         text primary key,
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  nr         int  not null,
  date       date,
  plan_id    text references public.plans,
  week       int,
  day        int,
  done       boolean not null default false,
  ex         jsonb not null default '{}',
  updated_at timestamptz not null default now()
);
create index if not exists sessions_user_idx on public.sessions (user_id, nr);

-- 4b) Körpergewicht: ein Eintrag pro Person und Tag
create table if not exists public.weights (
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  date       date not null,
  kg         numeric(5,1) not null check (kg between 25 and 350),
  updated_at timestamptz not null default now(),
  primary key (user_id, date)
);

-- 4c) Persönliche Angaben (Größe, Geburtsdatum, Ziel) – sieht NUR die Person selbst, auch nicht der Admin
create table if not exists public.user_details (
  user_id    uuid primary key default auth.uid() references auth.users on delete cascade,
  height_cm  int  check (height_cm between 100 and 250),
  birthdate  date,
  goal       text check (goal in ('aufbau', 'abnehmen', 'halten')),
  target_kg  numeric(5,1) check (target_kg between 25 and 350),
  updated_at timestamptz not null default now()
);

-- 5) Hilfsfunktion: Ist der eingeloggte Nutzer Admin?
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select is_admin from public.profiles where id = auth.uid()), false)
$$;
revoke execute on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;

-- 6) Sicherheitsregeln (Row Level Security)
alter table public.plans       enable row level security;
alter table public.profiles    enable row level security;
alter table public.plan_access enable row level security;
alter table public.sessions    enable row level security;
alter table public.weights     enable row level security;
alter table public.user_details enable row level security;

drop policy if exists "Pläne lesen" on public.plans;
create policy "Pläne lesen" on public.plans for select to authenticated
  using (public.is_admin() or exists (select 1 from public.plan_access a where a.plan_id = plans.id and a.user_id = auth.uid()));
drop policy if exists "Pläne hinzufügen" on public.plans;
create policy "Pläne hinzufügen" on public.plans for insert to authenticated
  with check (public.is_admin() and created_by = auth.uid());

drop policy if exists "Profile lesen" on public.profiles;
create policy "Profile lesen" on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_admin());
drop policy if exists "Eigenes Profil ändern" on public.profiles;
create policy "Eigenes Profil ändern" on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "Zugriff lesen" on public.plan_access;
create policy "Zugriff lesen" on public.plan_access for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
drop policy if exists "Plan verteilen" on public.plan_access;
create policy "Plan verteilen" on public.plan_access for insert to authenticated
  with check (public.is_admin());

drop policy if exists "Eigenes Gewicht" on public.weights;
create policy "Eigenes Gewicht" on public.weights for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "Eigene Angaben" on public.user_details;
create policy "Eigene Angaben" on public.user_details for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "Eigene Trainings" on public.sessions;
create policy "Eigene Trainings" on public.sessions for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- 7) Rechte: Nicht Eingeloggte bekommen nichts. Am Profil darf man nur aktiven Plan und Profilbild ändern
--    (niemand kann sich selbst zum Admin machen).
revoke all on public.plans, public.profiles, public.plan_access, public.sessions, public.weights, public.user_details from anon, authenticated;
grant select, insert on public.plans to authenticated;
grant select on public.profiles to authenticated;
grant update (active_plan, avatar) on public.profiles to authenticated;
grant select, insert on public.plan_access to authenticated;
grant select, insert, update, delete on public.sessions to authenticated;
grant select, insert, update, delete on public.weights, public.user_details to authenticated;

-- 8) Profile für Brian (Admin), Mo und Dino
insert into public.profiles (id, name, is_admin)
select id, case email when 'brian@liftlog.app' then 'Brian' when 'mo@liftlog.app' then 'Mo' else 'Dino' end, email = 'brian@liftlog.app'
from auth.users where email in ('brian@liftlog.app', 'mo@liftlog.app', 'dino@liftlog.app')
on conflict (id) do update set name = excluded.name, is_admin = excluded.is_admin;

-- 9) Startplan „Daily Arm Training“ (4 Wochen, ab 11.12.2026)
insert into public.plans (id, name, weeks, added, days, created_by)
values ('p1', 'Daily Arm Training', 4, '2026-12-11', '{"1": {"t": "Arme + Oberkörper", "ex": [["DB Preacher Curl", {"a": 2, "b": 4}, "8–10"], ["Skullcrusher", {"a": 2, "b": 4}, "8–10"], ["Lat Pullover", 3, "10–15"], ["T-Bar Kelso Shrug", 3, "10–15"], ["Lateral Raise", 3, "10–15"], ["Pec Deck", 4, "10–15"], ["Shrug", 2, "10–15"]]}, "2": {"t": "Arme", "ex": [["Bayesian Curl", {"a": 2, "b": 4}, "10–12"], ["Triceps Pressdown", {"a": 2, "b": 4}, "10–12"]]}, "3": {"t": "Arme + Beine", "ex": [["Chin-Ups", {"a": 2, "b": 4}, "10–20"], ["Close-Grip Pushups", {"a": 2, "b": 4}, "10–20"], ["Standing Calf Raise", 4, "10–15"], ["Belt Squat", 2, "5–10"], ["Lying Leg Curl", 2, "10–15"], ["Hip Abduction", 2, "10–15"]]}, "4": {"t": "Arme + Bauch", "ex": [["Incline DB Curl", {"a": 2, "b": 4}, "8–10"], ["Cable Triceps Kickback", {"a": 2, "b": 4}, "8–10"], ["Cable Crunch", 4, "10–15"]]}, "5": {"t": "Arme + Oberkörper", "ex": [["Hammer Curl", {"a": 2, "b": 4}, "10–12"], ["Overhead Cable Extension", {"a": 2, "b": 4}, "10–12"], ["Frontal Pulldown (No elbow flexion)", 3, "10–15"], ["Low-To-High Cable Flye", 4, "10–15"], ["Prime Row Kelso Shrug", 3, "10–15"], ["Lateral Raise", 4, "10–15"], ["Rear Delt Flye", 4, "10–15"]]}, "6": {"t": "Arme", "ex": [["High Cable Curl", {"a": 2, "b": 4}, "15–20"], ["Cable Triceps Kickback", {"a": 2, "b": 4}, "15–20"]]}, "7": {"t": "Arme + Beine", "ex": [["Strict Curl", {"a": 2, "b": 4}, "6–8"], ["Close-Grip Bench", {"a": 2, "b": 4}, "6–8"], ["Standing Calf Raise", 4, "10–15"], ["Lunge", 1, "10–15"], ["RDL (Light/rehab)", 2, "10–15"], ["Leg Extension", 3, "10–15"]]}}'::jsonb, null)
on conflict (id) do nothing;

-- 10) Brians bisherige Trainings #001 und #002
insert into public.sessions (id, user_id, nr, date, plan_id, week, day, done, ex)
select v.id, u.id, v.nr, v.date::date, v.plan_id, v.week, v.day, v.done, v.ex
from auth.users u, (values
  ('s-brian-001', 1, '2026-12-11', 'p1', 1, 1, true, '{"DB Preacher Curl": [{"w": 12.5, "r": 8}, {"w": 12.5, "r": 8}], "Skullcrusher": [{"w": 20, "r": 8}, {"w": 20, "r": 8}], "Lat Pullover": [{"w": 60, "r": 14}, {"w": 60, "r": 10}, {"w": 60, "r": 10}], "T-Bar Kelso Shrug": [{"w": 35, "r": 10}, {"w": 35, "r": 8}, {"w": 35, "r": 8}], "Lateral Raise": [{"w": 12.5, "r": 14}, {"w": 12.5, "r": 12}, {"w": 12.5, "r": 12}], "Pec Deck": [{"w": 51.8, "r": 15}, {"w": 51.8, "r": 10}, {"w": 51.8, "r": 8}, {"w": 51.8, "r": 8}], "Shrug": [{"w": 32.5, "r": 12}, {"w": 32.5, "r": 10}]}'::jsonb),
  ('s-brian-002', 2, '2026-12-12', 'p1', 1, 2, true, '{"Bayesian Curl": [{"w": 24.8, "r": 10}, {"w": 24.8, "r": 7}], "Triceps Pressdown": [{"w": 31.5, "r": 12}, {"w": 31.5, "r": 15}]}'::jsonb)
) as v(id, nr, date, plan_id, week, day, done, ex)
where u.email = 'brian@liftlog.app'
on conflict (id) do nothing;

-- 11) Startplan an Brian und Mo verteilen
insert into public.plan_access (plan_id, user_id)
select 'p1', id from auth.users where email in ('brian@liftlog.app', 'mo@liftlog.app')
on conflict do nothing;

-- Kontrolle: sollte 1 Plan, 3 Profile, 2 Verteilungen und 2 Trainings zeigen
-- (Dino bekommt seinen Plan danach von Brian in der App unter „Pläne“)
select (select count(*) from public.plans) as plaene, (select count(*) from public.profiles) as profile,
       (select count(*) from public.plan_access) as verteilt, (select count(*) from public.sessions) as trainings;
