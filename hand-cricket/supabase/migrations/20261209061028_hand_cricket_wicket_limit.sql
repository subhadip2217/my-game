-- Configurable wickets per player's batting innings.
alter table private.hc_rooms
  add column if not exists wickets_per_player integer not null default 1
  check (wickets_per_player between 1 and 10);

drop function if exists public.hc_create_room(text, integer);

create function public.hc_create_room(
  p_name text,
  p_overs integer default 2,
  p_wickets_per_player integer default 1
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_code text;
  v_token text := pg_catalog.gen_random_uuid()::text;
  v_room_id uuid;
  v_name text := pg_catalog.left(pg_catalog.btrim(coalesce(p_name, '')), 24);
begin
  if v_name = '' then raise exception 'Enter a display name.'; end if;
  if p_overs is null or p_overs < 1 or p_overs > 20 then
    raise exception 'Overs must be between 1 and 20.';
  end if;
  if p_wickets_per_player is null or p_wickets_per_player < 1 or p_wickets_per_player > 10 then
    raise exception 'Choose between 1 and 10 wickets per player.';
  end if;

  loop
    v_code := pg_catalog.upper(pg_catalog.substr(pg_catalog.replace(pg_catalog.gen_random_uuid()::text, '-', ''), 1, 12));
    exit when not exists (select 1 from private.hc_rooms where code = v_code);
  end loop;

  insert into private.hc_rooms(code, overs, wickets_per_player)
  values (v_code, p_overs, p_wickets_per_player)
  returning id into v_room_id;

  insert into private.hc_members(room_id, token, display_name, role, seat)
  values (v_room_id, v_token, v_name, 'player', 1);

  return pg_catalog.jsonb_build_object(
    'code', v_code, 'token', v_token, 'role', 'player', 'seat', 1, 'status', 'waiting'
  );
end;
$$;

revoke all on function public.hc_create_room(text, integer, integer) from public;
grant execute on function public.hc_create_room(text, integer, integer) to anon, authenticated;

create or replace function public.hc_get_room(p_code text, p_token text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_room private.hc_rooms%rowtype;
  v_member private.hc_members%rowtype;
  v_has_submitted boolean := false;
  v_me jsonb := null;
  v_pending integer := 0;
  v_wickets_lost integer := 0;
begin
  select * into v_room
  from private.hc_rooms
  where code = pg_catalog.upper(pg_catalog.btrim(p_code));
  if not found then raise exception 'Room not found.'; end if;

  if p_token is not null then
    update private.hc_members set last_seen_at = now()
    where room_id = v_room.id and token = p_token returning * into v_member;

    if found then
      if v_member.role = 'player' and v_room.status = 'playing' then
        select case
          when v_member.seat = v_room.batting_seat then coalesce(c.batter_choice is not null, false)
          else coalesce(c.bowler_choice is not null, false)
        end into v_has_submitted
        from (select 1) dummy
        left join private.hc_turn_choices c
          on c.room_id = v_room.id and c.innings = v_room.innings and c.ball_no = v_room.balls + 1;
      end if;
      v_me := pg_catalog.jsonb_build_object(
        'role', v_member.role, 'seat', v_member.seat,
        'display_name', v_member.display_name, 'has_submitted', v_has_submitted
      );
    end if;
  end if;

  select coalesce((select
    (case when c.batter_choice is not null then 1 else 0 end)
    + (case when c.bowler_choice is not null then 1 else 0 end)
    from private.hc_turn_choices c
    where c.room_id = v_room.id and c.innings = v_room.innings and c.ball_no = v_room.balls + 1), 0)
  into v_pending;

  select count(*)::integer into v_wickets_lost
  from private.hc_events e
  where e.room_id = v_room.id and e.innings = v_room.innings and e.wicket;

  return pg_catalog.jsonb_build_object(
    'code', v_room.code,
    'overs', v_room.overs,
    'wickets_per_player', v_room.wickets_per_player,
    'wickets_lost', v_wickets_lost,
    'wickets_remaining', case when v_room.wickets_per_player > v_wickets_lost
      then v_room.wickets_per_player - v_wickets_lost else 0 end,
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
      select coalesce(pg_catalog.jsonb_agg(
        pg_catalog.jsonb_build_object(
          'name', m.display_name, 'role', m.role, 'seat', m.seat,
          'online', (m.last_seen_at > now() - interval '12 seconds')
        ) order by coalesce(m.seat, 3), m.joined_at
      ), '[]'::jsonb)
      from private.hc_members m where m.room_id = v_room.id
    ),
    'me', v_me,
    'pending_count', v_pending,
    'events', (
      select coalesce(pg_catalog.jsonb_agg(x.item order by x.id desc), '[]'::jsonb)
      from (
        select e.id,
          pg_catalog.jsonb_build_object(
            'id', e.id, 'innings', e.innings, 'ball_no', e.ball_no,
            'batter_name', e.batter_name, 'bowler_name', e.bowler_name,
            'batter_choice', e.batter_choice, 'bowler_choice', e.bowler_choice,
            'runs', e.runs, 'wicket', e.wicket,
            'wicket_no', case when e.wicket then (
              select count(*)::integer from private.hc_events w
              where w.room_id = e.room_id and w.innings = e.innings
                and w.wicket and w.ball_no <= e.ball_no
            ) else null end,
            'total_score', e.total_score
          ) item
        from private.hc_events e
        where e.room_id = v_room.id
        order by e.id desc
        limit 20
      ) x
    ),
    'chat', (
      select coalesce(pg_catalog.jsonb_agg(x.item order by x.id desc), '[]'::jsonb)
      from (
        select c.id, pg_catalog.jsonb_build_object(
          'name', c.display_name, 'message', c.message, 'created_at', c.created_at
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

create or replace function public.hc_submit_choice(p_code text, p_token text, p_choice integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_room private.hc_rooms%rowtype;
  v_member private.hc_members%rowtype;
  v_turn private.hc_turn_choices%rowtype;
  v_batter_name text;
  v_bowler_name text;
  v_runs integer;
  v_new_score integer;
  v_new_balls integer;
  v_wicket boolean;
  v_over boolean;
  v_wickets_lost integer;
  v_winner smallint;
  v_one_name text;
  v_two_name text;
  v_result text;
begin
  if p_choice is null or p_choice < 1 or p_choice > 6 then
    raise exception 'Choose a number from 1 to 6.';
  end if;

  select * into v_room from private.hc_rooms
  where code = pg_catalog.upper(pg_catalog.btrim(p_code)) for update;
  if not found then raise exception 'Room not found.'; end if;
  if v_room.status <> 'playing' then raise exception 'This match is not accepting moves.'; end if;

  select * into v_member from private.hc_members
  where room_id = v_room.id and token = p_token;
  if not found or v_member.role <> 'player' then raise exception 'Only players can make a move.'; end if;

  insert into private.hc_turn_choices(room_id, innings, ball_no)
  values (v_room.id, v_room.innings, v_room.balls + 1) on conflict do nothing;
  select * into v_turn from private.hc_turn_choices
  where room_id = v_room.id and innings = v_room.innings and ball_no = v_room.balls + 1 for update;

  if v_member.seat = v_room.batting_seat then
    if v_turn.batter_choice is not null then raise exception 'You have already picked for this ball.'; end if;
    update private.hc_turn_choices set batter_choice = p_choice
    where room_id = v_room.id and innings = v_room.innings and ball_no = v_room.balls + 1;
  else
    if v_turn.bowler_choice is not null then raise exception 'You have already picked for this ball.'; end if;
    update private.hc_turn_choices set bowler_choice = p_choice
    where room_id = v_room.id and innings = v_room.innings and ball_no = v_room.balls + 1;
  end if;

  select * into v_turn from private.hc_turn_choices
  where room_id = v_room.id and innings = v_room.innings and ball_no = v_room.balls + 1;
  if v_turn.batter_choice is null or v_turn.bowler_choice is null then
    return pg_catalog.jsonb_build_object('waiting', true, 'ball_no', v_room.balls + 1);
  end if;

  v_wicket := v_turn.batter_choice = v_turn.bowler_choice;
  v_runs := case when v_wicket then 0 else v_turn.batter_choice end;
  v_new_score := v_room.score + v_runs;
  v_new_balls := v_room.balls + 1;

  select display_name into v_batter_name from private.hc_members
  where room_id = v_room.id and role = 'player' and seat = v_room.batting_seat;
  select display_name into v_bowler_name from private.hc_members
  where room_id = v_room.id and role = 'player' and seat <> v_room.batting_seat;

  insert into private.hc_events(
    room_id, innings, ball_no, batter_name, bowler_name,
    batter_choice, bowler_choice, runs, wicket, total_score
  )
  values (
    v_room.id, v_room.innings, v_room.balls + 1, v_batter_name, v_bowler_name,
    v_turn.batter_choice, v_turn.bowler_choice, v_runs, v_wicket, v_new_score
  );

  select count(*)::integer into v_wickets_lost from private.hc_events e
  where e.room_id = v_room.id and e.innings = v_room.innings and e.wicket;

  v_over := v_wickets_lost >= v_room.wickets_per_player
    or v_new_balls >= v_room.overs * 6
    or (v_room.innings = 2 and v_new_score > v_room.first_score);

  delete from private.hc_turn_choices
  where room_id = v_room.id and innings = v_room.innings and ball_no = v_room.balls + 1;

  if v_over and v_room.innings = 1 then
    update private.hc_rooms
    set first_score = v_new_score,
        target = v_new_score + 1,
        innings = 2,
        batting_seat = (3 - v_room.batting_seat),
        score = 0,
        balls = 0,
        updated_at = now(),
        result_text = case
          when v_wickets_lost >= v_room.wickets_per_player then 'All wickets used. First innings complete.'
          when v_new_balls >= v_room.overs * 6 then 'Overs finished. First innings complete.'
          else 'First innings complete.'
        end
    where id = v_room.id;

    return pg_catalog.jsonb_build_object(
      'resolved', true, 'innings_complete', true, 'wicket', v_wicket,
      'wicket_no', case when v_wicket then v_wickets_lost else null end,
      'wickets_lost', v_wickets_lost,
      'wickets_remaining', case when v_room.wickets_per_player > v_wickets_lost
        then v_room.wickets_per_player - v_wickets_lost else 0 end,
      'runs', v_runs
    );
  elsif v_over then
    select display_name into v_one_name from private.hc_members
    where room_id = v_room.id and role = 'player' and seat = 1;
    select display_name into v_two_name from private.hc_members
    where room_id = v_room.id and role = 'player' and seat = 2;

    v_winner := case
      when v_new_score > v_room.first_score then v_room.batting_seat
      when v_new_score < v_room.first_score then (3 - v_room.batting_seat)
      else 0
    end;
    v_result := case
      when v_winner = 0 then 'Match tied.'
      else (case when v_winner = 1 then v_one_name else v_two_name end) || ' won the match.'
    end;

    update private.hc_rooms
    set status = 'completed', second_score = v_new_score, score = v_new_score,
        balls = v_new_balls, result_text = v_result, updated_at = now()
    where id = v_room.id;
    insert into private.hc_results(
      room_id, player_one_name, player_two_name,
      player_one_score, player_two_score, winner_seat
    )
    values (v_room.id, v_one_name, v_two_name, v_room.first_score, v_new_score, v_winner);

    return pg_catalog.jsonb_build_object(
      'resolved', true, 'match_complete', true, 'wicket', v_wicket,
      'wicket_no', case when v_wicket then v_wickets_lost else null end,
      'wickets_lost', v_wickets_lost,
      'wickets_remaining', case when v_room.wickets_per_player > v_wickets_lost
        then v_room.wickets_per_player - v_wickets_lost else 0 end,
      'runs', v_runs, 'winner_seat', v_winner, 'result_text', v_result
    );
  else
    update private.hc_rooms
    set score = v_new_score, balls = v_new_balls, updated_at = now(),
        result_text = case
          when v_wicket then 'WICKET ' || v_wickets_lost::text || ' · ' ||
            (case when v_room.wickets_per_player > v_wickets_lost
              then v_room.wickets_per_player - v_wickets_lost else 0 end)::text || ' remaining'
          else v_runs::text || ' run(s).'
        end
    where id = v_room.id;

    return pg_catalog.jsonb_build_object(
      'resolved', true, 'wicket', v_wicket,
      'wicket_no', case when v_wicket then v_wickets_lost else null end,
      'wickets_lost', v_wickets_lost,
      'wickets_remaining', case when v_room.wickets_per_player > v_wickets_lost
        then v_room.wickets_per_player - v_wickets_lost else 0 end,
      'runs', v_runs, 'score', v_new_score, 'balls', v_new_balls
    );
  end if;
end;
$$;

revoke all on function public.hc_submit_choice(text, text, integer) from public;
grant execute on function public.hc_submit_choice(text, text, integer) to anon, authenticated;
