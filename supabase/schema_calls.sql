-- «Моя семья» v0.3.0: голосовые звонки и голосовые сообщения.
-- ДОБАВОЧНЫЙ скрипт: безопасно запускать повторно. Сначала должен быть применён schema.sql.
-- Ничего из существующих данных не удаляет.

-- 1) Тип сообщения «voice» (голосовое сообщение)
do $$
begin
  if exists (select 1 from pg_constraint where conname = 'messages_kind_check' and conrelid = 'public.messages'::regclass) then
    alter table public.messages drop constraint messages_kind_check;
  end if;
  alter table public.messages
    add constraint messages_kind_check check (kind in ('text','status','sos','geofence','voice'));
end $$;

-- 2) Голосовые сообщения: короткие записи хранятся прямо в таблице (base64, до 30 минут)
create table if not exists public.voice_clips (
  id uuid primary key,
  family_id uuid not null references public.families(id) on delete cascade,
  user_id uuid not null default auth.uid(),
  duration_ms int not null check (duration_ms between 0 and 1900000),
  data text not null check (char_length(data) between 1 and 12000000),
  created_at timestamptz not null default now()
);
create index if not exists voice_clips_family_idx on public.voice_clips(family_id, created_at);
alter table public.voice_clips enable row level security;

drop policy if exists voice_clips_select on public.voice_clips;
create policy voice_clips_select on public.voice_clips
  for select to authenticated using (public.is_family_member(family_id));

drop policy if exists voice_clips_insert on public.voice_clips;
create policy voice_clips_insert on public.voice_clips
  for insert to authenticated
  with check (user_id = auth.uid() and public.is_family_member(family_id));

grant select, insert on public.voice_clips to authenticated;

-- 2b) Длинные голосовые (до 30 минут): расширяем ограничения (безопасно запускать повторно)
alter table public.voice_clips drop constraint if exists voice_clips_duration_ms_check;
alter table public.voice_clips add constraint voice_clips_duration_ms_check check (duration_ms between 0 and 1900000);
alter table public.voice_clips drop constraint if exists voice_clips_data_check;
alter table public.voice_clips add constraint voice_clips_data_check check (char_length(data) between 1 and 12000000);

-- 3) Сигналы звонков (WebRTC): offer / answer / candidate / hangup / decline / busy
create or replace function public.is_family_user(fid uuid, uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.family_members
    where family_id = fid and user_id = uid
  );
$$;
revoke all on function public.is_family_user(uuid, uuid) from public, anon;
grant execute on function public.is_family_user(uuid, uuid) to authenticated;

create table if not exists public.call_signals (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families(id) on delete cascade,
  call_id uuid not null,
  from_user uuid not null default auth.uid(),
  to_user uuid not null,
  type text not null check (type in ('offer','answer','candidate','hangup','decline','busy')),
  payload text not null default '' check (char_length(payload) <= 20000),
  created_at timestamptz not null default now()
);
create index if not exists call_signals_to_idx on public.call_signals(to_user, created_at);
create index if not exists call_signals_time_idx on public.call_signals(created_at);
alter table public.call_signals enable row level security;

drop policy if exists call_signals_select on public.call_signals;
create policy call_signals_select on public.call_signals
  for select to authenticated
  using ((to_user = auth.uid() or from_user = auth.uid()) and public.is_family_member(family_id));

drop policy if exists call_signals_insert on public.call_signals;
create policy call_signals_insert on public.call_signals
  for insert to authenticated
  with check (
    from_user = auth.uid()
    and to_user <> auth.uid()
    and public.is_family_member(family_id)
    and public.is_family_user(family_id, to_user)
  );

grant select, insert on public.call_signals to authenticated;

-- 4) Очистка старых сигналов: при каждой новой записи удаляются сигналы старше 10 минут
create or replace function public.cleanup_call_signals()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.call_signals where created_at < now() - interval '10 minutes';
  return null;
end;
$$;
drop trigger if exists call_signals_cleanup on public.call_signals;
create trigger call_signals_cleanup
  after insert on public.call_signals
  for each statement execute function public.cleanup_call_signals();

-- Время сервера (чтобы телефоны не зависели от своих часов)
create or replace function public.server_time()
returns timestamptz
language sql
stable
as $$ select now(); $$;
revoke all on function public.server_time() from public, anon;
grant execute on function public.server_time() to authenticated;

-- 5) Realtime (необязательно, приложение работает и без него)
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin alter publication supabase_realtime add table public.call_signals;
    exception when duplicate_object then null; end;
  end if;
end $$;

-- 6) Обновить кэш API Supabase, чтобы новые таблицы стали видны сразу
notify pgrst, 'reload schema';
