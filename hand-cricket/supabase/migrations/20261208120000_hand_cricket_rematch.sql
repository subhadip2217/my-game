-- Add replay support without discarding previous match results.
-- A room can now hold multiple completed result rows; each completion remains on the leaderboard.
alter table private.hc_results drop constraint if exists hc_results_room_id_key;

create or replace function public.hc_rematch(p_code text, p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_room private.hc_rooms%rowtype; v_member private.hc_members%rowtype;
begin
  select * into v_room from private.hc_rooms
  where code = pg_catalog.upper(pg_catalog.btrim(p_code)) for update;
  if not found then raise exception 'Room not found.'; end if;
  if v_room.status <> 'completed' then raise exception 'A rematch is available after the match finishes.'; end if;
  select * into v_member from private.hc_members where room_id = v_room.id and token = p_token;
  if not found or v_member.role <> 'player' then raise exception 'Only a player in this room can start a rematch.'; end if;

  -- Keep the room, player seats, spectators, chat and all completed result rows.
  -- Clear only the previous match's active ball log.
  delete from private.hc_turn_choices where room_id = v_room.id;
  delete from private.hc_events where room_id = v_room.id;

  update private.hc_rooms set status = 'playing', batting_seat = 1, innings = 1,
    score = 0, first_score = null, second_score = null, target = null, balls = 0,
    result_text = null, updated_at = now()
  where id = v_room.id;
  return public.hc_get_room(v_room.code, p_token);
end;
$$;

create or replace function public.hc_submit_choice(p_code text, p_token text, p_choice integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_room private.hc_rooms%rowtype; v_member private.hc_members%rowtype; v_turn private.hc_turn_choices%rowtype;
  v_batter_name text; v_bowler_name text; v_runs integer; v_new_score integer; v_new_balls integer;
  v_wicket boolean; v_over boolean; v_winner smallint; v_one_name text; v_two_name text; v_result text;
begin
  if p_choice is null or p_choice < 1 or p_choice > 6 then raise exception 'Choose a number from 1 to 6.'; end if;
  select * into v_room from private.hc_rooms where code = pg_catalog.upper(pg_catalog.btrim(p_code)) for update;
  if not found then raise exception 'Room not found.'; end if;
  if v_room.status <> 'playing' then raise exception 'This match is not accepting moves.'; end if;
  select * into v_member from private.hc_members where room_id = v_room.id and token = p_token;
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
  select display_name into v_batter_name from private.hc_members where room_id = v_room.id and role = 'player' and seat = v_room.batting_seat;
  select display_name into v_bowler_name from private.hc_members where room_id = v_room.id and role = 'player' and seat <> v_room.batting_seat;

  insert into private.hc_events(room_id, innings, ball_no, batter_name, bowler_name, batter_choice, bowler_choice, runs, wicket, total_score)
  values (v_room.id, v_room.innings, v_room.balls + 1, v_batter_name, v_bowler_name,
    v_turn.batter_choice, v_turn.bowler_choice, v_runs, v_wicket, v_new_score);

  v_over := v_wicket or v_new_balls >= v_room.overs * 6
    or (v_room.innings = 2 and v_new_score > v_room.first_score);
  delete from private.hc_turn_choices
  where room_id = v_room.id and innings = v_room.innings and ball_no = v_room.balls + 1;

  if v_over and v_room.innings = 1 then
    update private.hc_rooms set first_score = v_new_score, target = v_new_score + 1,
      innings = 2, batting_seat = (3 - v_room.batting_seat), score = 0, balls = 0,
      updated_at = now(), result_text = case when v_wicket then 'Wicket! First innings complete.' else 'First innings complete.' end
    where id = v_room.id;
    return pg_catalog.jsonb_build_object('resolved', true, 'innings_complete', true, 'wicket', v_wicket, 'runs', v_runs);
  elsif v_over then
    select display_name into v_one_name from private.hc_members where room_id = v_room.id and role = 'player' and seat = 1;
    select display_name into v_two_name from private.hc_members where room_id = v_room.id and role = 'player' and seat = 2;
    v_winner := case when v_new_score > v_room.first_score then v_room.batting_seat
      when v_new_score < v_room.first_score then (3 - v_room.batting_seat) else 0 end;
    v_result := case when v_winner = 0 then 'Match tied.'
      else (case when v_winner = 1 then v_one_name else v_two_name end) || ' won the match.' end;

    update private.hc_rooms set status = 'completed', second_score = v_new_score,
      score = v_new_score, balls = v_new_balls, result_text = v_result, updated_at = now()
    where id = v_room.id;

    -- Store every finished match; the room's previous results remain intact.
    insert into private.hc_results(room_id, player_one_name, player_two_name, player_one_score, player_two_score, winner_seat)
    values (v_room.id, v_one_name, v_two_name, v_room.first_score, v_new_score, v_winner);

    return pg_catalog.jsonb_build_object('resolved', true, 'match_complete', true, 'wicket', v_wicket,
      'runs', v_runs, 'winner_seat', v_winner, 'result_text', v_result);
  else
    update private.hc_rooms set score = v_new_score, balls = v_new_balls,
      result_text = case when v_wicket then 'WICKET!' else v_runs::text || ' run(s).' end, updated_at = now()
    where id = v_room.id;
    return pg_catalog.jsonb_build_object('resolved', true, 'wicket', v_wicket, 'runs', v_runs, 'score', v_new_score, 'balls', v_new_balls);
  end if;
end;
$$;

revoke all on function public.hc_rematch(text, text) from public;
grant execute on function public.hc_rematch(text, text) to anon, authenticated;
