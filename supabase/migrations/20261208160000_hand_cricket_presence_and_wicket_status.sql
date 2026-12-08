-- Track the most recent authenticated room poll for each player/member.
alter table private.hc_members
  add column if not exists last_seen_at timestamptz not null default now();

create index if not exists hc_members_room_presence_idx
  on private.hc_members(room_id, last_seen_at desc);

-- Refresh the caller's heartbeat and expose only a boolean presence signal.
create or replace function public.hc_get_room(p_code text, p_token text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_room private.hc_rooms%rowtype;
  v_member private.hc_members%rowtype;
  v_has_submitted boolean := false;
  v_me jsonb := null;
  v_pending integer := 0;
begin
  select * into v_room
  from private.hc_rooms
  where code = pg_catalog.upper(pg_catalog.btrim(p_code));

  if not found then raise exception 'Room not found.'; end if;

  if p_token is not null then
    update private.hc_members
    set last_seen_at = now()
    where room_id = v_room.id and token = p_token
    returning * into v_member;

    if found then
      if v_member.role = 'player' and v_room.status = 'playing' then
        select case
          when v_member.seat = v_room.batting_seat
            then coalesce(c.batter_choice is not null, false)
          else coalesce(c.bowler_choice is not null, false)
        end into v_has_submitted
        from (select 1) dummy
        left join private.hc_turn_choices c
          on c.room_id = v_room.id
         and c.innings = v_room.innings
         and c.ball_no = v_room.balls + 1;
      end if;

      v_me := pg_catalog.jsonb_build_object(
        'role', v_member.role,
        'seat', v_member.seat,
        'display_name', v_member.display_name,
        'has_submitted', v_has_submitted
      );
    end if;
  end if;

  select coalesce(
    (select
       (case when c.batter_choice is not null then 1 else 0 end)
       + (case when c.bowler_choice is not null then 1 else 0 end)
     from private.hc_turn_choices c
     where c.room_id = v_room.id
       and c.innings = v_room.innings
       and c.ball_no = v_room.balls + 1),
    0
  ) into v_pending;

  return pg_catalog.jsonb_build_object(
    'code', v_room.code,
    'overs', v_room.overs,
    'status', v_room.status,
    'batting_seat', v_room.batting_seat,
    'innings', v_room.innings,
    'score', v_room.score,
    'first_score', v_room.first_score,
    'second_score', v_room.second_score,
    'target', v_room.target,
    'balls', v_room.balls,
    'result_text', v_room.result_text,
    'toss_winner', v_room.toss_winner,
    'toss_choice', v_room.toss_choice,
    'members', (
      select coalesce(
        pg_catalog.jsonb_agg(
          pg_catalog.jsonb_build_object(
            'name', m.display_name,
            'role', m.role,
            'seat', m.seat,
            'online', (m.last_seen_at > now() - interval '12 seconds')
          )
          order by coalesce(m.seat, 3), m.joined_at
        ),
        '[]'::jsonb
      )
      from private.hc_members m
      where m.room_id = v_room.id
    ),
    'me', v_me,
    'pending_count', v_pending,
    'events', (
      select coalesce(
        pg_catalog.jsonb_agg(x.item order by x.id desc),
        '[]'::jsonb
      )
      from (
        select e.id,
          pg_catalog.jsonb_build_object(
            'id', e.id,
            'innings', e.innings,
            'ball_no', e.ball_no,
            'batter_name', e.batter_name,
            'bowler_name', e.bowler_name,
            'batter_choice', e.batter_choice,
            'bowler_choice', e.bowler_choice,
            'runs', e.runs,
            'wicket', e.wicket,
            'total_score', e.total_score
          ) item
        from private.hc_events e
        where e.room_id = v_room.id
        order by e.id desc
        limit 20
      ) x
    ),
    'chat', (
      select coalesce(
        pg_catalog.jsonb_agg(x.item order by x.id desc),
        '[]'::jsonb
      )
      from (
        select c.id,
          pg_catalog.jsonb_build_object(
            'name', c.display_name,
            'message', c.message,
            'created_at', c.created_at
          ) item
        from private.hc_chat c
        where c.room_id = v_room.id
        order by c.id desc
        limit 40
      ) x
    )
  );
end;
$$;