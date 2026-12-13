-- LiftLog Update 3: Profile immer automatisch anlegen
-- 1) Neues Login-Konto → Profil wird sofort automatisch erstellt (Name = Benutzername mit großem Anfangsbuchstaben)
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, name) values (new.id, initcap(split_part(new.email, '@', 1)));
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- 2) Doppelte Profile verhindern: gibt es das Profil schon, wird nur der Name aktualisiert
create or replace function public.profiles_merge() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.profiles where id = new.id) then
    update public.profiles set name = new.name where id = new.id;
    return null;
  end if;
  return new;
end $$;
drop trigger if exists profiles_merge on public.profiles;
create trigger profiles_merge before insert on public.profiles
  for each row execute function public.profiles_merge();

-- 3) Fehlende Profile nachtragen (z. B. Domi)
insert into public.profiles (id, name)
select u.id, initcap(split_part(u.email, '@', 1)) from auth.users u
where not exists (select 1 from public.profiles p where p.id = u.id);

select name, is_admin from public.profiles order by is_admin desc, name;
