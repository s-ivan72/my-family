-- «Моя семья»: схема Supabase для v0.2.0
-- Вставьте ВЕСЬ файл в Supabase -> SQL Editor -> New query -> Run.
-- Можно запускать повторно: ничего не сломается и данные не удалятся.
-- Перед этим включите Authentication -> Sign In / Providers -> «Allow anonymous sign-ins».

-- ===== Таблицы =====
create table if not exists public.families (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  invite_code text not null unique,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);

create table if not exists public.family_members (
  family_id uuid not null references public.families(id) on delete cascade,
  user_id uuid not null,
  display_name text not null,
  joined_at timestamptz not null default now(),
  primary key (family_id, user_id)
);
create index if not exists family_members_user_idx on public.family_members(user_id);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families(id) on delete cascade,
  user_id uuid not null default auth.uid(),
  sender_name text not null,
  body text not null check (char_length(body) between 1 and 2000),
  kind text not null default 'text' check (kind in ('text','status','sos','geofence')),
  created_at timestamptz not null default now()
);
create index if not exists messages_family_time_idx on public.messages(family_id, created_at);

create table if not exists public.locations (
  family_id uuid not null references public.families(id) on delete cascade,
  user_id uuid not null,
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  battery int check (battery between 0 and 100),
  updated_at timestamptz not null default now(),
  primary key (family_id, user_id)
);

-- ===== Вспомогательная функция: «я состою в этой семье?» =====
create or replace function public.is_family_member(fid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.family_members
    where family_id = fid and user_id = auth.uid()
  );
$$;

-- ===== Защита строк (RLS) =====
alter table public.families enable row level security;
alter table public.family_members enable row level security;
alter table public.messages enable row level security;
alter table public.locations enable row level security;

drop policy if exists families_select on public.families;
create policy families_select on public.families
  for select to authenticated using (public.is_family_member(id));

drop policy if exists members_select on public.family_members;
create policy members_select on public.family_members
  for select to authenticated using (public.is_family_member(family_id));

drop policy if exists messages_select on public.messages;
create policy messages_select on public.messages
  for select to authenticated using (public.is_family_member(family_id));

drop policy if exists messages_insert on public.messages;
create policy messages_insert on public.messages
  for insert to authenticated
  with check (user_id = auth.uid() and public.is_family_member(family_id));

drop policy if exists locations_select on public.locations;
create policy locations_select on public.locations
  for select to authenticated using (public.is_family_member(family_id));

drop policy if exists locations_insert on public.locations;
create policy locations_insert on public.locations
  for insert to authenticated
  with check (user_id = auth.uid() and public.is_family_member(family_id));

drop policy if exists locations_update on public.locations;
create policy locations_update on public.locations
  for update to authenticated
  using (user_id = auth.uid() and public.is_family_member(family_id))
  with check (user_id = auth.uid() and public.is_family_member(family_id));

-- Прямые изменения families / family_members запрещены (политик на insert/update/delete нет):
-- создание и вход идут только через функции ниже.

-- ===== Функции (RPC) =====
create or replace function public.create_family(p_family_name text, p_user_name text)
returns json
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  fid uuid;
  code text;
  chars constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  tries int := 0;
begin
  if uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if coalesce(btrim(p_user_name), '') = '' then
    raise exception 'name_required' using errcode = '22023';
  end if;
  loop
    code := '';
    for i in 1..6 loop
      code := code || substr(chars, 1 + floor(random() * length(chars))::int, 1);
    end loop;
    begin
      insert into public.families(name, invite_code, created_by)
      values (coalesce(nullif(btrim(p_family_name), ''), 'Наша семья'), code, uid)
      returning id into fid;
      exit;
    exception when unique_violation then
      tries := tries + 1;
      if tries > 20 then raise; end if;
    end;
  end loop;
  insert into public.family_members(family_id, user_id, display_name)
  values (fid, uid, left(btrim(p_user_name), 40));
  return json_build_object('family_id', fid, 'name',
    (select name from public.families where id = fid), 'invite_code', code);
end;
$$;

create or replace function public.join_family(p_code text, p_user_name text)
returns json
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  f public.families%rowtype;
begin
  if uid is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if coalesce(btrim(p_user_name), '') = '' then
    raise exception 'name_required' using errcode = '22023';
  end if;
  select * into f from public.families
   where invite_code = upper(btrim(p_code));
  if not found then
    raise exception 'family_not_found' using errcode = 'P0002';
  end if;
  insert into public.family_members(family_id, user_id, display_name)
  values (f.id, uid, left(btrim(p_user_name), 40))
  on conflict (family_id, user_id) do update set display_name = excluded.display_name;
  return json_build_object('family_id', f.id, 'name', f.name, 'invite_code', f.invite_code);
end;
$$;

create or replace function public.leave_family(p_family_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.family_members
   where family_id = p_family_id and user_id = auth.uid();
  delete from public.locations
   where family_id = p_family_id and user_id = auth.uid();
end;
$$;

-- Права на вызов: только вошедшие пользователи (анонимный вход тоже считается)
revoke all on function public.create_family(text, text) from public, anon;
revoke all on function public.join_family(text, text) from public, anon;
revoke all on function public.leave_family(uuid) from public, anon;
revoke all on function public.is_family_member(uuid) from public, anon;
grant execute on function public.create_family(text, text) to authenticated;
grant execute on function public.join_family(text, text) to authenticated;
grant execute on function public.leave_family(uuid) to authenticated;
grant execute on function public.is_family_member(uuid) to authenticated;

grant select on public.families, public.family_members to authenticated;
grant select, insert on public.messages to authenticated;
grant select, insert, update on public.locations to authenticated;

-- ===== Realtime (необязательно: приложение и так опрашивает сервер каждые 4 секунды) =====
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin alter publication supabase_realtime add table public.messages;
    exception when duplicate_object then null; end;
    begin alter publication supabase_realtime add table public.locations;
    exception when duplicate_object then null; end;
  end if;
end $$;
