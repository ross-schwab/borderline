-- Borderline live scoreboard. Paste the whole file into the Supabase SQL editor and run it. Safe to run again.
--
-- There are no accounts. Each phone makes a random key the first time it plays and sends it with every call.
-- Only the key's SHA-256 is stored, so a copy of this database cannot be used to play as someone else.
-- Tables sit in a schema the web API does not expose. The game can only call the bl_ functions at the bottom.

create schema if not exists borderline;
revoke all on schema borderline from public;

create table if not exists borderline.players(
  id bigint generated always as identity primary key,
  key_hash bytea not null unique,
  via text not null default 'direct' check (via in ('direct','result','group')), -- what brought them: nothing, a shared result, a group invite
  created_at timestamptz not null default now()
);
create table if not exists borderline.groups(
  id bigint generated always as identity primary key,
  code text not null unique,
  name text not null,
  created_at timestamptz not null default now()
);
create table if not exists borderline.members(
  group_id bigint not null references borderline.groups on delete cascade,
  player_id bigint not null references borderline.players on delete cascade,
  pid text not null,  -- the name boiled down by the game to a-z and 0-9, one per group
  name text not null,
  joined_at timestamptz not null default now(),
  primary key(group_id,player_id),
  unique(group_id,pid)
);
create index if not exists members_player on borderline.members(player_id);
create table if not exists borderline.results(
  player_id bigint not null references borderline.players on delete cascade,
  day date not null,
  tries text not null,
  score smallint not null,
  secs integer not null,
  created_at timestamptz not null default now(),
  primary key(player_id,day)
);
create index if not exists results_day on borderline.results(day,score);
create table if not exists borderline.shares(  -- one row per player per day they shared
  player_id bigint not null references borderline.players on delete cascade,
  day date not null,
  primary key(player_id,day)
);

-- Belt and braces: nothing may read the tables directly, even if the schema is exposed by mistake.
alter table borderline.players enable row level security;
alter table borderline.groups  enable row level security;
alter table borderline.members enable row level security;
alter table borderline.results enable row level security;
alter table borderline.shares  enable row level security;

/* ---------- helpers, not callable from the web ---------- */

create or replace function borderline.today() returns date language sql stable set search_path='' as
$$ select (now() at time zone 'America/Chicago')::date $$;

create or replace function borderline.player(p_key text,p_via text default null) returns bigint
language plpgsql set search_path='' as $$
declare v_hash bytea; v_id bigint;
begin
  if p_key is null or p_key !~ '^[0-9a-f]{64}$' then raise exception 'bad_key'; end if;
  v_hash:=sha256(convert_to(p_key,'UTF8'));
  select id into v_id from borderline.players where key_hash=v_hash;
  if v_id is null and p_via is not null then
    insert into borderline.players(key_hash,via) values(v_hash,case when p_via in ('result','group') then p_via else 'direct' end)
      on conflict (key_hash) do update set key_hash=excluded.key_hash returning id into v_id;
  end if;
  return v_id;
end $$;

create or replace function borderline.clean_name(p_name text,p_max int) returns text
language plpgsql immutable set search_path='' as $$
declare v text:=btrim(regexp_replace(coalesce(p_name,''),'[[:cntrl:][:space:]]+',' ','g'));
begin
  if char_length(v)<1 or char_length(v)>p_max then raise exception 'bad_name'; end if;
  return v;
end $$;

-- Puts a player in a group under a name. A player has one name everywhere, so this renames them in their other groups too.
create or replace function borderline.enter(p_player bigint,p_group bigint,p_pid text,p_name text) returns void
language plpgsql set search_path='' as $$
declare v_name text:=borderline.clean_name(p_name,16);
begin
  if p_pid is null or p_pid !~ '^[a-z0-9]{1,120}$' then raise exception 'bad_name'; end if;
  perform 1 from borderline.groups where id=p_group for update; -- so the size limit holds when several join at once
  if not exists(select 1 from borderline.members where group_id=p_group and player_id=p_player) then
    if (select count(*) from borderline.members where group_id=p_group)>=100 then raise exception 'group_full'; end if;
    if (select count(*) from borderline.members where player_id=p_player)>=20 then raise exception 'too_many_groups'; end if;
  end if;
  update borderline.members set pid=p_pid,name=v_name where player_id=p_player and (pid,name) is distinct from (p_pid,v_name);
  insert into borderline.members(group_id,player_id,pid,name) values(p_group,p_player,p_pid,v_name)
    on conflict (group_id,player_id) do nothing;
exception when unique_violation then raise exception 'name_taken';
end $$;

/* ---------- what the game calls ---------- */

-- Records a day's result. The first one sent for a day is the one that counts; the score is worked out here, not trusted.
create or replace function public.bl_submit(p_key text,p_day date,p_tries text,p_secs int,p_via text default 'direct') returns json
language plpgsql security definer set search_path='' as $$
declare v_id bigint; v_score int; v_secs int;
begin
  if p_tries is null or p_tries !~ '^[1-4]{10}$' or p_secs is null or p_secs not between 1 and 86400 then raise exception 'bad_result'; end if;
  if p_day is null or p_day not between borderline.today()-2 and borderline.today() then raise exception 'bad_day'; end if;
  v_id:=borderline.player(p_key,coalesce(p_via,'direct'));
  select sum(4-t::int) into v_score from regexp_split_to_table(p_tries,'') t;
  insert into borderline.results(player_id,day,tries,score,secs) values(v_id,p_day,p_tries,v_score,p_secs) on conflict do nothing;
  select score,secs into v_score,v_secs from borderline.results where player_id=v_id and day=p_day;
  return (select json_build_object('players',count(*),'below',count(*) filter (where score<v_score or (score=v_score and secs>v_secs)))
          from borderline.results where day=p_day);
end $$;

create or replace function public.bl_group_create(p_key text,p_pid text,p_name text,p_group text,p_via text default 'direct') returns json
language plpgsql security definer set search_path='' as $$
declare v_id bigint:=borderline.player(p_key,coalesce(p_via,'direct')); v_group bigint; v_code text; v_name text:=borderline.clean_name(p_group,24);
  v_abc constant text:='ABCDEFGHJKMNPQRSTUVWXYZ23456789'; -- no 0, O, 1, I or L
begin
  loop
    select string_agg(substr(v_abc,1+(get_byte(b,i)%31),1),'') into v_code from (select uuid_send(gen_random_uuid()) b) r,unnest(array[0,1,2,3,4,5,7,9]) i;
    insert into borderline.groups(code,name) values(v_code,v_name) on conflict (code) do nothing returning id into v_group;
    exit when v_group is not null;
  end loop;
  perform borderline.enter(v_id,v_group,p_pid,p_name);
  return json_build_object('code',v_code,'name',v_name);
end $$;

-- Lets an invite say what it is an invite to.
create or replace function public.bl_group_peek(p_code text) returns json
language sql stable security definer set search_path='' as $$
  select json_build_object('code',g.code,'name',g.name,'members',(select count(*) from borderline.members m where m.group_id=g.id))
  from borderline.groups g where g.code=upper(p_code)
$$;

create or replace function public.bl_group_join(p_key text,p_pid text,p_name text,p_code text,p_via text default 'group') returns json
language plpgsql security definer set search_path='' as $$
declare v_group borderline.groups;
begin
  select * into v_group from borderline.groups where code=upper(p_code);
  if v_group.id is null then raise exception 'no_group'; end if;
  perform borderline.enter(borderline.player(p_key,coalesce(p_via,'group')),v_group.id,p_pid,p_name);
  return json_build_object('code',v_group.code,'name',v_group.name);
end $$;

create or replace function public.bl_group_leave(p_key text,p_code text) returns void
language plpgsql security definer set search_path='' as $$
declare v_group bigint;
begin
  select id into v_group from borderline.groups where code=upper(p_code) for update;
  delete from borderline.members where group_id=v_group and player_id=borderline.player(p_key);
  delete from borderline.groups g where g.id=v_group and not exists(select 1 from borderline.members m where m.group_id=g.id);
end $$;

-- A group's members and results, for its members only. With p_since, just the recent days plus everything from people who joined recently.
create or replace function public.bl_board(p_key text,p_code text,p_since date default null) returns json
language plpgsql stable security definer set search_path='' as $$
declare v_id bigint:=borderline.player(p_key); v_group borderline.groups;
begin
  select g.* into v_group from borderline.groups g join borderline.members m on m.group_id=g.id where g.code=upper(p_code) and m.player_id=v_id;
  if v_group.id is null then raise exception 'not_a_member'; end if;
  return json_build_object('code',v_group.code,'name',v_group.name,
    'you',(select pid from borderline.members where group_id=v_group.id and player_id=v_id),
    'members',(select json_agg(json_build_array(pid,name) order by joined_at,pid) from borderline.members where group_id=v_group.id),
    'results',coalesce((select json_agg(json_build_array(m.pid,r.day,r.tries,r.secs) order by r.day,m.pid)
      from borderline.members m join borderline.results r using(player_id)
      where m.group_id=v_group.id and r.day>=borderline.today()-180
        and (p_since is null or r.day>=p_since or m.joined_at>=p_since)),'[]'::json));
end $$;

-- Everything needed to pick up on another device.
create or replace function public.bl_me(p_key text) returns json
language plpgsql stable security definer set search_path='' as $$
declare v_id bigint:=borderline.player(p_key);
begin
  if v_id is null then raise exception 'no_player'; end if;
  return json_build_object(
    'name',(select name from borderline.members where player_id=v_id limit 1),
    'groups',coalesce((select json_agg(json_build_object('code',g.code,'name',g.name) order by m.joined_at) from borderline.members m join borderline.groups g on g.id=m.group_id where m.player_id=v_id),'[]'::json),
    'results',coalesce((select json_agg(json_build_array(day,tries,secs) order by day) from borderline.results where player_id=v_id),'[]'::json));
end $$;

create or replace function public.bl_shared(p_key text) returns void
language sql security definer set search_path='' as $$
  insert into borderline.shares(player_id,day) select p,borderline.today() from borderline.player(p_key) p where p is not null on conflict do nothing
$$;

create or replace function public.bl_forget(p_key text) returns void
language plpgsql security definer set search_path='' as $$
declare v_id bigint:=borderline.player(p_key);
begin
  delete from borderline.players where id=v_id;
  delete from borderline.groups g where not exists(select 1 from borderline.members m where m.group_id=g.id);
end $$;

-- Supabase lets the web call every new public function by default, so say exactly which ones and who.
revoke all on all tables in schema borderline from public;
revoke all on all functions in schema borderline from public;
do $$
declare f text;
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace='public'::regnamespace and p.proname like 'bl\_%' loop
    execute 'revoke all on function '||f||' from public';
    execute 'grant execute on function '||f||' to anon';
  end loop;
end $$;
grant usage on schema public to anon;
notify pgrst,'reload schema';

/* ---------- the numbers a buyer asks for ----------
   Run these in the SQL editor. They are not reachable from the game.
     select * from borderline.daily order by day desc limit 30;
     select * from borderline.cohorts order by week desc; */

create or replace view borderline.daily as
select r.day,count(*) players,
  count(*) filter (where f.first_day=r.day) new_players,
  count(*) filter (where y.player_id is not null) played_yesterday_too,
  (select count(distinct w.player_id) from borderline.results w where w.day between r.day-6 and r.day) players_last_7_days,
  (select count(distinct w.player_id) from borderline.results w where w.day between r.day-29 and r.day) players_last_30_days,
  (select count(*) from borderline.shares s where s.day=r.day) shared,
  round(avg(r.score),1) average_score
from borderline.results r
join (select player_id,min(day) first_day from borderline.results group by 1) f using(player_id)
left join borderline.results y on y.player_id=r.player_id and y.day=r.day-1
group by r.day;

-- Of the people who first played in a given week, what percent played again exactly 1, 7 and 30 days later, and how they arrived.
-- A percent is blank until everyone in that week has had the chance.
create or replace view borderline.cohorts as
with f as (select player_id,min(day) d from borderline.results group by 1)
select date_trunc('week',f.d)::date week,count(*) new_players,
  round(100.0*count(*) filter (where p.via<>'direct')/count(*)) pct_invited,
  case when max(f.d)+1 <borderline.today() then round(100.0*count(*) filter (where exists(select 1 from borderline.results r where r.player_id=f.player_id and r.day=f.d+1 ))/count(*)) end pct_day_1,
  case when max(f.d)+7 <borderline.today() then round(100.0*count(*) filter (where exists(select 1 from borderline.results r where r.player_id=f.player_id and r.day=f.d+7 ))/count(*)) end pct_day_7,
  case when max(f.d)+30<borderline.today() then round(100.0*count(*) filter (where exists(select 1 from borderline.results r where r.player_id=f.player_id and r.day=f.d+30))/count(*)) end pct_day_30
from f join borderline.players p on p.id=f.player_id group by 1;
