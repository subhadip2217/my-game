-- Keep room links and match state after players leave, but preserve the
-- earlier temporary-chat behavior by clearing chat once no players remain.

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

  if not exists (
    select 1
    from private.hc_members m
    where m.room_id = v_room_id
      and m.role = 'player'
      and m.left_at is null
  ) then
    delete from private.hc_chat where room_id = v_room_id;
  end if;

  return pg_catalog.jsonb_build_object('left', true, 'room_deleted', false);
end;
$$;

revoke all on function public.hc_leave_room(text, text) from public;
grant execute on function public.hc_leave_room(text, text) to anon, authenticated;
