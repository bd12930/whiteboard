-- Remove the default "main" whiteboard, require every whiteboard to have a name,
-- and empty the working tables.
-- Run this ONCE in the Supabase SQL Editor, BEFORE deploying the matching index.html.
-- Needs multi_board.sql, devices.sql, cleanup_boards.sql, and board_pin_create.sql to have been run first.

-- 1. Empty working tables (schema, policies, functions, and PIN config remain intact)
truncate table public.board_votes, public.devices, public.board restart identity;

-- 2. Enforce non-empty whiteboard names with no "main" default
alter table public.board alter column name set not null;
alter table public.board drop constraint if exists board_name_not_empty;
alter table public.board add constraint board_name_not_empty check (length(trim(name)) > 0);

alter table public.devices alter column board_name drop default;
alter table public.devices alter column board_name set not null;
alter table public.devices drop constraint if exists devices_board_name_not_empty;
alter table public.devices add constraint devices_board_name_not_empty check (length(trim(board_name)) > 0);

-- 3. ensure_board: reject null/empty names and keep it internal-only
create or replace function public.ensure_board(board_name text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := lower(trim(coalesce(board_name, '')));
begin
  if v_name = '' then
    raise exception 'whiteboard name is required';
  end if;
  if not exists (select 1 from public.board where name = v_name) then
    insert into public.board (id, name, type, content, color, updated_at)
    values ((select coalesce(max(id), 0) + 1 from public.board), v_name, 'text', 'Whiteboard ready!', 'black', now());
  end if;
end;
$$;

revoke execute on function public.ensure_board(text) from public, anon, authenticated;

-- 4. post_board: require non-empty whiteboard name (after PIN check)
create or replace function public.post_board(
  pin_input text,
  board_name text,
  new_type text,
  new_content text,
  new_color text,
  new_text_color text,
  new_options text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := lower(trim(coalesce(board_name, '')));
begin
  if not public.board_pin_ok(pin_input) then
    return false;
  end if;
  if v_name = '' then
    raise exception 'whiteboard name is required';
  end if;
  perform public.ensure_board(v_name);
  update public.board
     set type = new_type,
         content = new_content,
         updated_at = now(),
         color = coalesce(new_color, 'black'),
         text_color = new_text_color,
         options = new_options
   where name = v_name;
  return true;
end;
$$;

grant execute on function public.post_board(text, text, text, text, text, text, text) to anon, authenticated;

-- 5. beep_board: require non-empty whiteboard name (after PIN check)
create or replace function public.beep_board(pin_input text, board_name text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := lower(trim(coalesce(board_name, '')));
begin
  if not public.board_pin_ok(pin_input) then
    return false;
  end if;
  if v_name = '' then
    raise exception 'whiteboard name is required';
  end if;
  update public.board
     set beep_at = now()
   where name = v_name;
  return found;
end;
$$;

grant execute on function public.beep_board(text, text) to anon, authenticated;

-- 6. device_heartbeat: no fallback to 'main'; whiteboard must be named and exist
create or replace function public.device_heartbeat(p_device text, p_board text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_board text := lower(trim(coalesce(p_board, '')));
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

-- 7. delete_inactive_boards: no special exemption for 'main'
create or replace function public.delete_inactive_boards(pin_input text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  if not public.board_pin_ok(pin_input) then
    return -1;
  end if;

  delete from public.devices d
   where d.last_seen < now() - interval '24 hours'
     and not exists (
       select 1 from public.devices a
        where a.board_name = d.board_name
          and a.last_seen > now() - interval '24 hours'
     );

  delete from public.board b
   where not exists (
       select 1 from public.devices d
        where d.board_name = b.name
          and d.last_seen > now() - interval '24 hours'
     );
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

grant execute on function public.delete_inactive_boards(text) to anon, authenticated;

-- 8. Quick check: all three working tables should be empty (0)
select
  (select count(*) from public.board) as boards,
  (select count(*) from public.devices) as devices,
  (select count(*) from public.board_votes) as responses;
