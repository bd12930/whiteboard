-- Tablet registration and keep-alive for Mini Whiteboard.
-- Run this ONCE in the Supabase SQL Editor.
-- Each display tablet registers itself (heartbeat) every 30 seconds.
-- A tablet counts as "active" if it was seen in the last 90 seconds.

-- 1. Table of tablets
create table if not exists public.devices (
  device_id text primary key,
  board_name text not null default 'main',
  last_seen timestamptz not null default now()
);

alter table public.devices enable row level security;

drop policy if exists "devices public read" on public.devices;
create policy "devices public read" on public.devices
  for select to anon, authenticated using (true);

grant select on public.devices to anon, authenticated;

-- 2. Heartbeat: register or refresh this tablet
create or replace function public.device_heartbeat(p_device text, p_board text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_device is null or length(trim(p_device)) = 0 or length(p_device) > 64 then
    return false;
  end if;
  insert into public.devices (device_id, board_name, last_seen)
  values (trim(p_device), lower(trim(coalesce(p_board, 'main'))), now())
  on conflict (device_id)
  do update set board_name = excluded.board_name, last_seen = now();
  return true;
end;
$$;

grant execute on function public.device_heartbeat(text, text) to anon, authenticated;

-- 3. Status view for the phone: who is active and how long ago they were seen
create or replace view public.device_status with (security_invoker = true) as
select
  device_id,
  board_name,
  extract(epoch from (now() - last_seen))::int as seconds_ago,
  (last_seen > now() - interval '90 seconds') as active
from public.devices;

grant select on public.device_status to anon, authenticated;

-- 4. Quick check: lists tablets that have connected
select device_id, board_name, seconds_ago, active from public.device_status order by board_name;
