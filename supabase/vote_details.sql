-- Track which whiteboard and message a response belongs to,
-- and enforce a 7-minute cooldown before changing or sending another response.
-- Run this ONCE in the Supabase SQL Editor, BEFORE deploying the matching index.html.
-- Needs multi_board.sql to have been run first.

-- 1. Columns on board_votes for whiteboard name and a snapshot of the post
alter table public.board_votes add column if not exists board_name text;
alter table public.board_votes add column if not exists post_type text;
alter table public.board_votes add column if not exists post_content text;

-- 2. Index for cooldown checks and display/phone queries
create index if not exists board_votes_board_post_created_idx
  on public.board_votes (board_name, post_at, created_at desc);

-- 3. Update cast_vote to store whiteboard/post details and enforce a 7-minute cooldown
create or replace function public.cast_vote(p_board text, p_post_at timestamptz, p_choice text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_board text := lower(trim(coalesce(p_board, '')));
  v_choice text := trim(coalesce(p_choice, ''));
  v_type text;
  v_content text;
begin
  if v_board = '' or v_choice = '' or length(v_choice) > 40 or p_post_at is null then
    return false;
  end if;

  -- Serialize concurrent taps for the same whiteboard and post
  perform pg_advisory_xact_lock(hashtext(v_board || '|' || p_post_at::text));

  select b.type, b.content
    into v_type, v_content
    from public.board b
   where b.name = v_board
     and b.updated_at = p_post_at;

  if not found then
    return false;
  end if;

  -- User can change or send another response 7 minutes after their previous response
  if exists (
    select 1
      from public.board_votes v
     where v.board_name = v_board
       and v.post_at = p_post_at
       and v.created_at > now() - interval '7 minutes'
  ) then
    return false;
  end if;

  insert into public.board_votes (post_at, choice, board_name, post_type, post_content)
  values (p_post_at, v_choice, v_board, v_type, v_content);
  return true;
end;
$$;

grant execute on function public.cast_vote(text, timestamptz, text) to anon, authenticated;

-- 4. Quick check: lists the most recent responses
select id, board_name, choice, created_at, post_at, post_type, post_content
  from public.board_votes
 order by created_at desc
 limit 20;
