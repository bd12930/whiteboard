-- Require the secret PIN to create a new whiteboard, and prevent tablets from
-- registering unknown board names into the phone's whiteboard list.
-- Run this ONCE in the Supabase SQL Editor, BEFORE deploying the matching index.html.
-- Needs multi_board.sql and devices.sql to have been run first.

-- 1. Lock down ensure_board so only PIN-checked functions can create boards
revoke execute on function public.ensure_board(text) from public, anon, authenticated;

-- 2. Create a new whiteboard (PIN checked on the server)
create or replace function public.create_board(pin_input text, board_name text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := lower(trim(coalesce(board_name, '')));
begin
  if v_name = '' or not public.board_pin_ok(pin_input) then
    return false;
  end if;
  perform public.ensure_board(v_name);
  return true;
end;
$$;

grant execute on function public.create_board(text, text) to anon, authenticated;

-- 3. Heartbeat: only register/refresh tablets for whiteboards that already exist
create or replace function public.device_heartbeat(p_device text, p_board text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_board text := lower(trim(coalesce(p_board, 'main')));
begin
  if p_device is null or length(trim(p_device)) = 0 or length(p_device) > 64 then
    return false;
  end if;
  if v_board = '' or not exists (select 1 from public.board where name = v_board) then
    return false;
  end if;
  insert into public.devices (device_id, board_name, last_seen)
  values (trim(p_device), v_board, now())
  on conflict (device_id)
  do update set board_name = excluded.board_name, last_seen = now();
  return true;
end;
$$;

grant execute on function public.device_heartbeat(text, text) to anon, authenticated;

-- 4. Quick check: current whiteboards (main first, then alphabetical)
select id, name, updated_at
  from public.board
 order by case when name = 'main' then 0 else 1 end, name asc;
