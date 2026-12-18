-- Multi-board support for Mini Whiteboard.
-- Run this ONCE in the Supabase SQL Editor, BEFORE deploying the matching index.html.
-- The existing row (id = 1) becomes the default board named "main".

-- 1. Board name column
alter table public.board add column if not exists name text;
update public.board set name = 'main' where id = 1 and name is null;
create unique index if not exists board_name_key on public.board (name);

-- 2. Remove the old single-board functions
drop function if exists public.post_board(text, text, text, text, text, text);
drop function if exists public.update_board(text, text, text);
drop function if exists public.beep_board(text);
drop function if exists public.cast_vote(timestamptz, text);

-- 3. Create a board row the first time a new name is used
create or replace function public.ensure_board(board_name text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := lower(trim(board_name));
begin
  if v_name = '' then
    raise exception 'empty board name';
  end if;
  if not exists (select 1 from public.board where name = v_name) then
    insert into public.board (id, name, type, content, color, updated_at)
    values ((select coalesce(max(id), 0) + 1 from public.board), v_name, 'text', 'Whiteboard ready!', 'black', now());
  end if;
end;
$$;

-- 4. Post to a board (PIN checked on the server)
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
  v_name text := lower(trim(board_name));
begin
  if not public.board_pin_ok(pin_input) then
    return false;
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

-- 5. Beep a board (PIN checked on the server)
create or replace function public.beep_board(pin_input text, board_name text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.board_pin_ok(pin_input) then
    return false;
  end if;
  update public.board
     set beep_at = now()
   where name = lower(trim(board_name));
  return found;
end;
$$;

-- 6. Feedback vote on the current post of a board
create or replace function public.cast_vote(p_board text, p_post_at timestamptz, p_choice text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_choice is null or length(trim(p_choice)) = 0 or length(p_choice) > 40 then
    return false;
  end if;
  if not exists (
    select 1 from public.board
     where name = lower(trim(p_board))
       and updated_at = p_post_at
  ) then
    return false;
  end if;
  insert into public.board_votes (post_at, choice)
  values (p_post_at, trim(p_choice));
  return true;
end;
$$;

-- 7. Permissions for the app (anon key)
grant execute on function public.post_board(text, text, text, text, text, text, text) to anon, authenticated;
grant execute on function public.beep_board(text, text) to anon, authenticated;
grant execute on function public.cast_vote(text, timestamptz, text) to anon, authenticated;

-- 8. Quick check: should list "main" and any boards you create
select id, name, updated_at from public.board order by id;
