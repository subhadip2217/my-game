-- Fair toss before each match and each rematch.
alter table private.hc_rooms add column if not exists toss_winner smallint;
alter table private.hc_rooms add column if not exists toss_choice text;
alter table private.hc_rooms drop constraint if exists hc_rooms_status_check;
alter table private.hc_rooms add constraint hc_rooms_status_check check (status in ('waiting','toss','playing','completed'));
alter table private.hc_rooms add constraint hc_rooms_toss_winner_check check (toss_winner is null or toss_winner in (1,2));
alter table private.hc_rooms add constraint hc_rooms_toss_choice_check check (toss_choice is null or toss_choice in ('bat','bowl'));

create or replace function public.hc_join_room(p_code text,p_name text,p_role text default 'player')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 v_room private.hc_rooms%rowtype;
 v_name text:=pg_catalog.left(pg_catalog.btrim(coalesce(p_name,'')),24);
 v_role text:=pg_catalog.lower(pg_catalog.btrim(coalesce(p_role,'player')));
 v_seat smallint;
 v_token text:=pg_catalog.gen_random_uuid()::text;
begin
 if v_name='' then raise exception 'Enter a display name.'; end if;
 if v_role not in ('player','spectator') then raise exception 'Choose player or spectator.'; end if;
 select * into v_room from private.hc_rooms where code=pg_catalog.upper(pg_catalog.btrim(p_code)) for update;
 if not found then raise exception 'Room not found. Check the invite code.'; end if;
 if v_room.status='completed' then raise exception 'This match has already finished.'; end if;
 if v_role='player' then
  if v_room.status<>'waiting' then raise exception 'The match has already started. Join as a spectator instead.'; end if;
  if exists(select 1 from private.hc_members where room_id=v_room.id and role='player' and seat=2) then raise exception 'Both player seats are already filled. Join as a spectator instead.'; end if;
  v_seat:=2;
 else v_seat:=null;
 end if;
 insert into private.hc_members(room_id,token,display_name,role,seat) values(v_room.id,v_token,v_name,v_role,v_seat);
 if v_role='player' and v_seat=2 then
  update private.hc_rooms set status='toss',
   toss_winner=case when pg_catalog.random()<0.5 then 1 else 2 end,
   toss_choice=null,updated_at=now() where id=v_room.id;
 end if;
 return pg_catalog.jsonb_build_object('code',v_room.code,'token',v_token,'role',v_role,'seat',v_seat,'status',
  case when v_role='player' and v_seat=2 then 'toss' else v_room.status end);
end;
$$;

create or replace function public.hc_get_room(p_code text,p_token text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_room private.hc_rooms%rowtype; v_member private.hc_members%rowtype;
 v_has_submitted boolean:=false; v_me jsonb:=null; v_pending integer:=0;
begin
 select * into v_room from private.hc_rooms where code=pg_catalog.upper(pg_catalog.btrim(p_code));
 if not found then raise exception 'Room not found.'; end if;
 if p_token is not null then
  select * into v_member from private.hc_members where room_id=v_room.id and token=p_token;
  if found then
   if v_member.role='player' and v_room.status='playing' then
    select case when v_member.seat=v_room.batting_seat then coalesce(c.batter_choice is not null,false)
      else coalesce(c.bowler_choice is not null,false) end into v_has_submitted
    from (select 1) dummy left join private.hc_turn_choices c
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
  'result_text',v_room.result_text,'toss_winner',v_room.toss_winner,'toss_choice',v_room.toss_choice,
  'members',(select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('name',m.display_name,'role',m.role,'seat',m.seat) order by coalesce(m.seat,3),m.joined_at),'[]'::jsonb) from private.hc_members m where m.room_id=v_room.id),
  'me',v_me,'pending_count',v_pending,
  'events',(select coalesce(pg_catalog.jsonb_agg(x.item order by x.id desc),'[]'::jsonb) from
   (select e.id,pg_catalog.jsonb_build_object('id',e.id,'innings',e.innings,'ball_no',e.ball_no,'batter_name',e.batter_name,'bowler_name',e.bowler_name,
    'batter_choice',e.batter_choice,'bowler_choice',e.bowler_choice,'runs',e.runs,'wicket',e.wicket,'total_score',e.total_score) item
    from private.hc_events e where e.room_id=v_room.id order by e.id desc limit 20) x),
  'chat',(select coalesce(pg_catalog.jsonb_agg(x.item order by x.id desc),'[]'::jsonb) from
   (select c.id,pg_catalog.jsonb_build_object('name',c.display_name,'message',c.message,'created_at',c.created_at) item
    from private.hc_chat c where c.room_id=v_room.id order by c.id desc limit 40) x)
 );
end;
$$;

create or replace function public.hc_choose_toss(p_code text,p_token text,p_choice text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_room private.hc_rooms%rowtype; v_member private.hc_members%rowtype;
 v_choice text:=pg_catalog.lower(pg_catalog.btrim(coalesce(p_choice,'')));
begin
 select * into v_room from private.hc_rooms where code=pg_catalog.upper(pg_catalog.btrim(p_code)) for update;
 if not found then raise exception 'Room not found.'; end if;
 if v_room.status<>'toss' then raise exception 'The toss is not waiting for a choice.'; end if;
 select * into v_member from private.hc_members where room_id=v_room.id and token=p_token;
 if not found or v_member.role<>'player' or v_member.seat<>v_room.toss_winner then
  raise exception 'Only the toss winner can choose to bat or bowl.';
 end if;
 if v_choice not in ('bat','bowl') then raise exception 'Choose bat or bowl.'; end if;
 update private.hc_rooms set status='playing',toss_choice=v_choice,
  batting_seat=case when v_choice='bat' then v_room.toss_winner else (3-v_room.toss_winner) end,
  updated_at=now() where id=v_room.id;
 return public.hc_get_room(v_room.code,p_token);
end;
$$;

create or replace function public.hc_rematch(p_code text,p_token text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_room private.hc_rooms%rowtype; v_member private.hc_members%rowtype;
begin
 select * into v_room from private.hc_rooms where code=pg_catalog.upper(pg_catalog.btrim(p_code)) for update;
 if not found then raise exception 'Room not found.'; end if;
 if v_room.status<>'completed' then raise exception 'A rematch is available after the match finishes.'; end if;
 select * into v_member from private.hc_members where room_id=v_room.id and token=p_token;
 if not found or v_member.role<>'player' then raise exception 'Only a player in this room can start a rematch.'; end if;
 delete from private.hc_turn_choices where room_id=v_room.id;
 delete from private.hc_events where room_id=v_room.id;
 update private.hc_rooms set status='toss',batting_seat=1,innings=1,score=0,first_score=null,second_score=null,target=null,
  balls=0,result_text=null,toss_winner=case when pg_catalog.random()<0.5 then 1 else 2 end,toss_choice=null,updated_at=now()
 where id=v_room.id;
 return public.hc_get_room(v_room.code,p_token);
end;
$$;

revoke all on function public.hc_choose_toss(text,text,text) from public;
grant execute on function public.hc_choose_toss(text,text,text) to anon,authenticated;
