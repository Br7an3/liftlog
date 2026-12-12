-- LiftLog Update 2: Essen, Wasser und Tagesziele
create table if not exists public.nutrition (
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  date       date not null,
  meals      jsonb not null default '{}',
  water      numeric(4,2) not null default 0 check (water between 0 and 20),
  updated_at timestamptz not null default now(),
  primary key (user_id, date)
);
alter table public.nutrition enable row level security;
drop policy if exists "Eigenes Essen" on public.nutrition;
create policy "Eigenes Essen" on public.nutrition for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
revoke all on public.nutrition from anon, authenticated;
grant select, insert, update, delete on public.nutrition to authenticated;

alter table public.user_details add column if not exists kcal_goal int check (kcal_goal between 800 and 8000);
alter table public.user_details add column if not exists protein_goal int check (protein_goal between 20 and 500);
alter table public.user_details add column if not exists water_goal numeric(3,1) check (water_goal between 0.5 and 8);

select 'Update 2 fertig' as status;
