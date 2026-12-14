-- Restore persistent room links: leaving a room must not delete its data.
-- The old cleanup function is retained as a safe no-op so any legacy call cannot
-- remove rooms, and the scheduled cleanup job is removed.

select cron.unschedule('hc-room-cleanup');

create or replace function private.hc_cleanup_abandoned_rooms()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
begin
  return 0;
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
begin
  select r.id
  into v_room_id
  from private.hc_rooms r
  where r.code = pg_catalog.upper(pg_catalog.btrim(p_code))
  for update;

  if not found then
    return pg_catalog.jsonb_build_object('left', true, 'room_deleted', false);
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

  return pg_catalog.jsonb_build_object('left', true, 'room_deleted', false);
end;
$$;

revoke all on function public.hc_leave_room(text, text) from public;
grant execute on function public.hc_leave_room(text, text) to anon, authenticated;
