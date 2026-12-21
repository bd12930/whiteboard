-- Delete whiteboards that no tablet has been seen on for 24 hours.
-- Run this ONCE in the Supabase SQL Editor, BEFORE deploying the matching index.html.
-- Needs devices.sql and multi_board.sql to have been run first.
-- A board counts as "active" if a tablet showing it was seen in the last 24 hours.
-- The default board "main" is never deleted.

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

  -- Stale tablet rows for boards that are about to go (otherwise the name still shows in the phone list)
  delete from public.devices d
   where d.board_name <> 'main'
     and d.last_seen < now() - interval '24 hours'
     and not exists (
       select 1 from public.devices a
        where a.board_name = d.board_name
          and a.last_seen > now() - interval '24 hours'
     );

  -- Boards with no tablet seen in the last 24 hours
  delete from public.board b
   where b.name <> 'main'
     and not exists (
       select 1 from public.devices d
        where d.board_name = b.name
          and d.last_seen > now() - interval '24 hours'
     );
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

grant execute on function public.delete_inactive_boards(text) to anon, authenticated;

-- Quick check: remaining boards
select id, name, updated_at from public.board order by id;
