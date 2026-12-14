create extension if not exists pg_cron with schema pg_catalog;
grant usage on schema cron to postgres;
grant all privileges on all tables in schema cron to postgres;

alter table private.hc_members
  add column if not exists left_at timestamptz;

-- A returning player heartbeat cancels a pending leave marker (for reloads or reconnects).
create or replace function private.hc_clear_left_on_heartbeat()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.last_seen_at is distinct from old.last_seen_at then
    new.left_at := null;
  end if;
  return new;
end;
$$;

drop trigger if exists hc_clear_left_on_heartbeat on private.hc_members;
create trigger hc_clear_left_on_heartbeat
before update of last_seen_at on private.hc_members
for each row execute function private.hc_clear_left_on_heartbeat();

-- Keep completed match results for the leaderboard, while the room's live data
-- (members, turns, events and chat) is deleted with the room.
alter table private.hc_results
  drop constraint if exists hc_results_room_id_fkey;

create or replace function private.hc_cleanup_abandoned_rooms()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_deleted integer := 0;
begin
  delete from private.hc_rooms r
  where
    (
      (r.status = 'waiting' and exists (
        select 1 from private.hc_members m
        where m.room_id = r.id and m.role = 'player'
      ))
      or
      (
        exists (
          select 1 from private.hc_members m
          where m.room_id = r.id and m.role = 'player' and m.seat = 1
        )
        and exists (
          select 1 from private.hc_members m
          where m.room_id = r.id and m.role = 'player' and m.seat = 2
        )
      )
    )
    and not exists (
      select 1
      from private.hc_members m
      where m.room_id = r.id
        and m.role = 'player'
        and m.left_at is null
        and m.last_seen_at > pg_catalog.now() - interval '25 seconds'
    );

  get diagnostics v_deleted = row_count;
  return v_deleted;
end;
$$;

revoke all on function private.hc_cleanup_abandoned_rooms() from public, anon, authenticated;
grant execute on function private.hc_cleanup_abandoned_rooms() to postgres;

create or replace function public.hc_leave_room(p_code text, p_token text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_room_id uuid;
  v_member_id uuid;
  v_deleted boolean := false;
begin
  select r.id
  into v_room_id
  from private.hc_rooms r
  where r.code = pg_catalog.upper(pg_catalog.btrim(p_code))
  for update;

  if not found then
    return pg_catalog.jsonb_build_object('left', true, 'room_deleted', true);
  end if;

  select m.id
  into v_member_id
  from private.hc_members m
  where m.room_id = v_room_id and m.token = p_token
  for update;

  if not found then
    return pg_catalog.jsonb_build_object('left', false, 'room_deleted', false);
  end if;

  update private.hc_members
  set left_at = pg_catalog.now()
  where id = v_member_id;

  perform private.hc_cleanup_abandoned_rooms();

  select not exists (
    select 1 from private.hc_rooms r where r.id = v_room_id
  ) into v_deleted;

  return pg_catalog.jsonb_build_object('left', true, 'room_deleted', v_deleted);
end;
$$;

revoke all on function public.hc_leave_room(text, text) from public;
grant execute on function public.hc_leave_room(text, text) to anon, authenticated;

-- Fallback cleanup for browser crashes, lost connections, and devices that
-- cannot send a pagehide request. A room is deleted after both players go stale.
select cron.schedule(
  'hc-room-cleanup',
  '20 seconds',
  'select private.hc_cleanup_abandoned_rooms();'
);
