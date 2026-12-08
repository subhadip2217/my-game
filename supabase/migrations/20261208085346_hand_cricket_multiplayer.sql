-- Hand Cricket multiplayer schema and server-side game functions.
-- Private tables are accessed only through validated public RPC functions.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists private.hc_rooms (
 id uuid primary key default gen_random_uuid(), code text not null unique check(code ~ '^[A-F0-9]{12}$'),
 overs integer not null default 2 check(overs between 1 and 20), status text not null default 'waiting' check(status in ('waiting','playing','completed')),
 batting_seat smallint not null default 1 check(batting_seat in (1,2)), innings smallint not null default 1 check(innings in (1,2)),
 score integer not null default 0 check(score>=0), first_score integer, second_score integer, target integer,
 balls integer not null default 0 check(balls>=0), result_text text, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists private.hc_members (
 id uuid primary key default gen_random_uuid(), room_id uuid not null references private.hc_rooms(id) on delete cascade,
 token text not null unique, display_name text not null, role text not null check(role in ('player','spectator')),
 seat smallint check(seat in (1,2)), joined_at timestamptz not null default now(),
 check((role='player' and seat in (1,2)) or (role='spectator' and seat is null))
);
create unique index if not exists hc_one_player_per_seat on private.hc_members(room_id,seat) where role='player';
create index if not exists hc_members_room_idx on private.hc_members(room_id);
create table if not exists private.hc_turn_choices (
 room_id uuid not null references private.hc_rooms(id) on delete cascade, innings smallint not null, ball_no integer not null,
 batter_choice smallint check(batter_choice between 1 and 6), bowler_choice smallint check(bowler_choice between 1 and 6),
 primary key(room_id,innings,ball_no)
);
create table if not exists private.hc_events (
 id bigserial primary key, room_id uuid not null references private.hc_rooms(id) on delete cascade,
 innings smallint not null, ball_no integer not null, batter_name text not null, bowler_name text not null,
 batter_choice smallint not null, bowler_choice smallint not null, runs integer not null, wicket boolean not null,
 total_score integer not null, created_at timestamptz not null default now()
);
create index if not exists hc_events_room_idx on private.hc_events(room_id,id desc);
create table if not exists private.hc_chat (
 id bigserial primary key, room_id uuid not null references private.hc_rooms(id) on delete cascade,
 display_name text not null, message text not null check(char_length(message) between 1 and 300), created_at timestamptz not null default now()
);
create index if not exists hc_chat_room_idx on private.hc_chat(room_id,id desc);
create table if not exists private.hc_results (
 id bigserial primary key, room_id uuid not null unique references private.hc_rooms(id) on delete cascade,
 player_one_name text not null, player_two_name text not null, player_one_score integer not null, player_two_score integer not null,
 winner_seat smallint not null check(winner_seat in (0,1,2)), completed_at timestamptz not null default now()
);

create or replace function public.hc_create_room(p_name text,p_overs integer default 2)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_code text; v_token text:=pg_catalog.gen_random_uuid()::text; v_room_id uuid; v_name text:=pg_catalog.left(pg_catalog.btrim(pg_catalog.coalesce(p_name,'')),24);
begin
 if v_name='' then raise exception 'Enter a display name.'; end if;
 if p_overs is null or p_overs<1 or p_overs>20 then raise exception 'Overs must be between 1 and 20.'; end if;
 loop v_code:=pg_catalog.upper(pg_catalog.substr(pg_catalog.replace(pg_catalog.gen_random_uuid()::text,'-',''),1,12));
 exit when not exists(select 1 from private.hc_rooms where code=v_code); end loop;
 insert into private.hc_rooms(code,overs) values(v_code,p_overs) returning id into v_room_id;
 insert into private.hc_members(room_id,token,display_name,role,seat) values(v_room_id,v_token,v_name,'player',1);
 return pg_catalog.jsonb_build_object('code',v_code,'token',v_token,'role','player','seat',1,'status','waiting');
end; $$;

create or replace function public.hc_join_room(p_code text,p_name text,p_role text default 'player')
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_room private.hc_rooms%rowtype; v_name text:=pg_catalog.left(pg_catalog.btrim(pg_catalog.coalesce(p_name,'')),24);
v_role text:=pg_catalog.lower(pg_catalog.btrim(pg_catalog.coalesce(p_role,'player'))); v_seat smallint; v_token text:=pg_catalog.gen_random_uuid()::text;
begin
 if v_name='' then raise exception 'Enter a display name.'; end if;
 if v_role not in ('player','spectator') then raise exception 'Choose player or spectator.'; end if;
 select * into v_room from private.hc_rooms where code=pg_catalog.upper(pg_catalog.btrim(p_code)) for update;
 if not found then raise exception 'Room not found. Check the invite code.'; end if;
 if v_room.status='completed' then raise exception 'This match has already finished.'; end if;
 if v_role='player' then
  if exists(select 1 from private.hc_members where room_id=v_room.id and role='player' and seat=2) then raise exception 'Both player seats are already filled. Join as a spectator instead.'; end if;
  v_seat:=2;
 else v_seat:=null; end if;
 insert into private.hc_members(room_id,token,display_name,role,seat) values(v_room.id,v_token,v_name,v_role,v_seat);
 return pg_catalog.jsonb_build_object('code',v_room.code,'token',v_token,'role',v_role,'seat',v_seat,'status',v_room.status);
end; $$;

create or replace function public.hc_get_room(p_code text,p_token text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_room private.hc_rooms%rowtype; v_member private.hc_members%rowtype; v_has_submitted boolean:=false; v_me jsonb:=null; v_pending integer:=0;
begin
 select * into v_room from private.hc_rooms where code=pg_catalog.upper(pg_catalog.btrim(p_code));
 if not found then raise exception 'Room not found.'; end if;
 if p_token is not null then
  select * into v_member from private.hc_members where room_id=v_room.id and token=p_token;
  if found then
   if v_member.role='player' then
    select case when v_member.seat=v_room.batting_seat then coalesce(c.batter_choice is not null,false) else coalesce(c.bowler_choice is not null,false) end
     into v_has_submitted from (select 1) dummy left join private.hc_turn_choices c
      on c.room_id=v_room.id and c.innings=v_room.innings and c.ball_no=v_room.balls+1;
   end if;
   v_me:=pg_catalog.jsonb_build_object('role',v_member.role,'seat',v_member.seat,'display_name',v_member.display_name,'has_submitted',v_has_submitted);
  end if;
 end if;
 select coalesce((select (case when c.batter_choice is not null then 1 else 0 end)+(case when c.bowler_choice is not null then 1 else 0 end)
   from private.hc_turn_choices c where c.room_id=v_room.id and c.innings=v_room.innings and c.ball_no=v_room.balls+1),0) into v_pending;
 return pg_catalog.jsonb_build_object(
  'code',v_room.code,'overs',v_room.overs,'status',v_room.status,'batting_seat',v_room.batting_seat,'innings',v_room.innings,
  'score',v_room.score,'first_score',v_room.first_score,'second_score',v_room.second_score,'target',v_room.target,'balls',v_room.balls,
  'result_text',v_room.result_text,
  'members',(select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('name',m.display_name,'role',m.role,'seat',m.seat) order by coalesce(m.seat,3),m.joined_at),'[]'::jsonb) from private.hc_members m where m.room_id=v_room.id),
  'me',v_me,'pending_count',v_pending,
  'events',(select coalesce(pg_catalog.jsonb_agg(x.item order by x.id desc),'[]'::jsonb) from
   (select e.id,pg_catalog.jsonb_build_object('innings',e.innings,'ball_no',e.ball_no,'batter_name',e.batter_name,'bowler_name',e.bowler_name,
    'batter_choice',e.batter_choice,'bowler_choice',e.bowler_choice,'runs',e.runs,'wicket',e.wicket,'total_score',e.total_score) item
    from private.hc_events e where e.room_id=v_room.id order by e.id desc limit 20) x),
  'chat',(select coalesce(pg_catalog.jsonb_agg(x.item order by x.id desc),'[]'::jsonb) from
   (select c.id,pg_catalog.jsonb_build_object('name',c.display_name,'message',c.message,'created_at',c.created_at) item
    from private.hc_chat c where c.room_id=v_room.id order by c.id desc limit 40) x)
 );
end; $$;

create or replace function public.hc_start_match(p_code text,p_token text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_room private.hc_rooms%rowtype; v_host private.hc_members%rowtype;
begin
 select * into v_room from private.hc_rooms where code=pg_catalog.upper(pg_catalog.btrim(p_code)) for update;
 if not found then raise exception 'Room not found.'; end if;
 select * into v_host from private.hc_members where room_id=v_room.id and token=p_token and role='player' and seat=1;
 if not found then raise exception 'Only the room creator can start the match.'; end if;
 if v_room.status<>'waiting' then raise exception 'The match has already started.'; end if;
 if not exists(select 1 from private.hc_members where room_id=v_room.id and role='player' and seat=2) then raise exception 'Waiting for the second player to join.'; end if;
 update private.hc_rooms set status='playing',updated_at=now() where id=v_room.id;
 return public.hc_get_room(v_room.code,p_token);
end; $$;

create or replace function public.hc_submit_choice(p_code text,p_token text,p_choice integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_room private.hc_rooms%rowtype; v_member private.hc_members%rowtype; v_turn private.hc_turn_choices%rowtype;
v_batter_name text; v_bowler_name text; v_runs integer; v_new_score integer; v_new_balls integer; v_wicket boolean; v_over boolean;
v_winner smallint; v_one_name text; v_two_name text; v_result text;
begin
 if p_choice is null or p_choice<1 or p_choice>6 then raise exception 'Choose a number from 1 to 6.'; end if;
 select * into v_room from private.hc_rooms where code=pg_catalog.upper(pg_catalog.btrim(p_code)) for update;
 if not found then raise exception 'Room not found.'; end if;
 if v_room.status<>'playing' then raise exception 'This match is not accepting moves.'; end if;
 select * into v_member from private.hc_members where room_id=v_room.id and token=p_token;
 if not found or v_member.role<>'player' then raise exception 'Only players can make a move.'; end if;
 insert into private.hc_turn_choices(room_id,innings,ball_no) values(v_room.id,v_room.innings,v_room.balls+1) on conflict do nothing;
 select * into v_turn from private.hc_turn_choices where room_id=v_room.id and innings=v_room.innings and ball_no=v_room.balls+1 for update;
 if v_member.seat=v_room.batting_seat then
  if v_turn.batter_choice is not null then raise exception 'You have already picked for this ball.'; end if;
  update private.hc_turn_choices set batter_choice=p_choice where room_id=v_room.id and innings=v_room.innings and ball_no=v_room.balls+1;
 else
  if v_turn.bowler_choice is not null then raise exception 'You have already picked for this ball.'; end if;
  update private.hc_turn_choices set bowler_choice=p_choice where room_id=v_room.id and innings=v_room.innings and ball_no=v_room.balls+1;
 end if;
 select * into v_turn from private.hc_turn_choices where room_id=v_room.id and innings=v_room.innings and ball_no=v_room.balls+1;
 if v_turn.batter_choice is null or v_turn.bowler_choice is null then return pg_catalog.jsonb_build_object('waiting',true,'ball_no',v_room.balls+1); end if;
 v_wicket:=v_turn.batter_choice=v_turn.bowler_choice; v_runs:=case when v_wicket then 0 else v_turn.batter_choice end;
 v_new_score:=v_room.score+v_runs; v_new_balls:=v_room.balls+1;
 select display_name into v_batter_name from private.hc_members where room_id=v_room.id and role='player' and seat=v_room.batting_seat;
 select display_name into v_bowler_name from private.hc_members where room_id=v_room.id and role='player' and seat<>v_room.batting_seat;
 insert into private.hc_events(room_id,innings,ball_no,batter_name,bowler_name,batter_choice,bowler_choice,runs,wicket,total_score)
 values(v_room.id,v_room.innings,v_room.balls+1,v_batter_name,v_bowler_name,v_turn.batter_choice,v_turn.bowler_choice,v_runs,v_wicket,v_new_score);
 v_over:=v_wicket or v_new_balls>=v_room.overs*6 or (v_room.innings=2 and v_new_score>v_room.first_score);
 delete from private.hc_turn_choices where room_id=v_room.id and innings=v_room.innings and ball_no=v_room.balls+1;
 if v_over and v_room.innings=1 then
  update private.hc_rooms set first_score=v_new_score,target=v_new_score+1,innings=2,batting_seat=(3-v_room.batting_seat),
   score=0,balls=0,updated_at=now(),result_text=case when v_wicket then 'Wicket! First innings complete.' else 'First innings complete.' end where id=v_room.id;
  return pg_catalog.jsonb_build_object('resolved',true,'innings_complete',true,'wicket',v_wicket,'runs',v_runs);
 elsif v_over then
  select display_name into v_one_name from private.hc_members where room_id=v_room.id and role='player' and seat=1;
  select display_name into v_two_name from private.hc_members where room_id=v_room.id and role='player' and seat=2;
  v_winner:=case when v_new_score>v_room.first_score then v_room.batting_seat when v_new_score<v_room.first_score then (3-v_room.batting_seat) else 0 end;
  v_result:=case when v_winner=0 then 'Match tied.' else (case when v_winner=1 then v_one_name else v_two_name end)||' won the match.' end;
  update private.hc_rooms set status='completed',second_score=v_new_score,score=v_new_score,balls=v_new_balls,result_text=v_result,updated_at=now() where id=v_room.id;
  insert into private.hc_results(room_id,player_one_name,player_two_name,player_one_score,player_two_score,winner_seat)
   values(v_room.id,v_one_name,v_two_name,v_room.first_score,v_new_score,v_winner) on conflict(room_id) do nothing;
  return pg_catalog.jsonb_build_object('resolved',true,'match_complete',true,'wicket',v_wicket,'runs',v_runs,'winner_seat',v_winner,'result_text',v_result);
 else
  update private.hc_rooms set score=v_new_score,balls=v_new_balls,result_text=case when v_wicket then 'WICKET!' else v_runs::text||' run(s).' end,updated_at=now() where id=v_room.id;
  return pg_catalog.jsonb_build_object('resolved',true,'wicket',v_wicket,'runs',v_runs,'score',v_new_score,'balls',v_new_balls);
 end if;
end; $$;

create or replace function public.hc_send_chat(p_code text,p_token text,p_message text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_room_id uuid; v_name text; v_message text:=pg_catalog.btrim(pg_catalog.coalesce(p_message,'')); v_chat private.hc_chat%rowtype;
begin
 if pg_catalog.char_length(v_message)<1 or pg_catalog.char_length(v_message)>300 then raise exception 'Messages must be between 1 and 300 characters.'; end if;
 select id into v_room_id from private.hc_rooms where code=pg_catalog.upper(pg_catalog.btrim(p_code));
 if not found then raise exception 'Room not found.'; end if;
 select display_name into v_name from private.hc_members where room_id=v_room_id and token=p_token;
 if not found then raise exception 'Join the room before chatting.'; end if;
 insert into private.hc_chat(room_id,display_name,message) values(v_room_id,v_name,v_message) returning * into v_chat;
 return pg_catalog.jsonb_build_object('name',v_chat.display_name,'message',v_chat.message,'created_at',v_chat.created_at);
end; $$;

create or replace function public.hc_get_leaderboard()
returns jsonb language sql security definer set search_path='' as $$
 with appearances as (
  select player_one_name as name,player_one_score as runs,(winner_seat=1)::integer as wins,(winner_seat=0)::integer as draws from private.hc_results
  union all select player_two_name as name,player_two_score as runs,(winner_seat=2)::integer as wins,(winner_seat=0)::integer as draws from private.hc_results
 ), totals as (
  select name,count(*)::integer as games,sum(wins)::integer as wins,sum(draws)::integer as draws,sum(runs)::integer as runs from appearances group by name
 )
 select coalesce(jsonb_agg(jsonb_build_object('name',ranked.name,'games',ranked.games,'wins',ranked.wins,'draws',ranked.draws,
  'runs',ranked.runs,'losses',ranked.games-ranked.wins-ranked.draws) order by ranked.wins desc,ranked.runs desc,ranked.name),'[]'::jsonb)
 from (select * from totals order by wins desc,runs desc,name limit 25) ranked;
$$;

revoke all on function public.hc_create_room(text,integer) from public;
revoke all on function public.hc_join_room(text,text,text) from public;
revoke all on function public.hc_get_room(text,text) from public;
revoke all on function public.hc_start_match(text,text) from public;
revoke all on function public.hc_submit_choice(text,text,integer) from public;
revoke all on function public.hc_send_chat(text,text,text) from public;
revoke all on function public.hc_get_leaderboard() from public;
grant execute on function public.hc_create_room(text,integer) to anon,authenticated;
grant execute on function public.hc_join_room(text,text,text) to anon,authenticated;
grant execute on function public.hc_get_room(text,text) to anon,authenticated;
grant execute on function public.hc_start_match(text,text) to anon,authenticated;
grant execute on function public.hc_submit_choice(text,text,integer) to anon,authenticated;
grant execute on function public.hc_send_chat(text,text,text) to anon,authenticated;
grant execute on function public.hc_get_leaderboard() to anon,authenticated;
