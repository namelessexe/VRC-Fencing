-- VR Fencing League: complete database setup in ONE file.
-- Paste this whole file into Supabase > SQL Editor and click Run (confirm the warning about dropping objects).
-- It first removes any earlier/partial copy of the site's tables, so it is safe to run again.
-- WARNING: this deletes all site data (teams, events, results, profiles, photo records). Discord logins are kept.
-- After running, set your own role to owner again (Table Editor > profiles > role).

drop view if exists champion_counts, team_leaderboard, bounties, leaderboard cascade;
drop table if exists champions, matches, event_signups, team_matches, bouts, announcements, events, settings, teams, profiles cascade;
drop function if exists handle_new_user() cascade;
drop function if exists is_owner() cascade;
drop function if exists is_staff() cascade;
drop function if exists set_my_team(bigint) cascade;
drop function if exists set_my_timezone(text) cascade;
drop function if exists update_my_profile(text,text) cascade;
drop function if exists update_my_profile(text,text,text) cascade;
drop function if exists reset_my_avatar() cascade;
drop function if exists cap_signups() cascade;
drop function if exists limit_signups() cascade;
drop policy if exists "avatars public read" on storage.objects;
drop policy if exists "avatars upload own" on storage.objects;
drop policy if exists "avatars update own" on storage.objects;
drop policy if exists "avatars delete own" on storage.objects;
drop policy if exists "champions public read" on storage.objects;
drop policy if exists "champions staff upload" on storage.objects;
drop policy if exists "champions owner delete" on storage.objects;


-- ===== schema.sql =====
-- VRC Fencing database. Paste this whole file into Supabase > SQL Editor > Run.
create table profiles(id uuid primary key references auth.users on delete cascade, discord_name text not null default 'player', avatar_url text, role text not null default 'member' check (role in ('owner','referee','member')), created_at timestamptz default now());
create table teams(id bigint generated always as identity primary key, name text not null, description text, vrc_url text, code text, icon_url text, banner_url text, created_at timestamptz default now());
create table events(id bigint generated always as identity primary key, title text not null, team_id bigint references teams on delete set null, starts_on date not null default current_date, live boolean not null default false, created_by uuid default auth.uid());
create table bouts(id bigint generated always as identity primary key, event_id bigint not null references events on delete cascade, player_a uuid not null references profiles on delete cascade, player_b uuid not null references profiles on delete cascade, winner uuid not null references profiles on delete cascade, created_by uuid default auth.uid(), created_at timestamptz default now(), check (player_a<>player_b and winner in (player_a,player_b)));
create table announcements(id bigint generated always as identity primary key, title text not null, body text, created_at timestamptz default now(), created_by uuid default auth.uid());
create table settings(id int primary key default 1 check (id=1), unlock_after int not null default 3, min_events int not null default 3, prize1 int not null default 500, prize2 int not null default 300, prize3 int not null default 150);
insert into settings default values;

create function is_owner() returns boolean language sql security definer set search_path=public stable as $$ select exists(select 1 from profiles where id=auth.uid() and role='owner') $$;
create function is_staff() returns boolean language sql security definer set search_path=public stable as $$ select exists(select 1 from profiles where id=auth.uid() and role in ('owner','referee')) $$;

create function handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
begin insert into profiles(id,discord_name,avatar_url) values(new.id, coalesce(new.raw_user_meta_data->>'full_name',new.raw_user_meta_data->>'name','player'), new.raw_user_meta_data->>'avatar_url') on conflict do nothing; return new; end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function handle_new_user();

alter table profiles enable row level security; alter table teams enable row level security; alter table events enable row level security;
alter table bouts enable row level security; alter table announcements enable row level security; alter table settings enable row level security;

create policy "read" on profiles for select using (true);
create policy "owner edits roles" on profiles for update using (is_owner()) with check (is_owner());
create policy "read" on teams for select using (true);
create policy "owner writes" on teams for all using (is_owner()) with check (is_owner());
create policy "read" on settings for select using (true);
create policy "owner updates" on settings for update using (is_owner()) with check (is_owner());
create policy "read" on events for select using (true);
create policy "staff add" on events for insert with check (is_staff());
create policy "staff update" on events for update using (is_staff()) with check (is_staff());
create policy "owner delete" on events for delete using (is_owner());
create policy "read" on bouts for select using (true);
create policy "staff add" on bouts for insert with check (is_staff());
create policy "owner edit" on bouts for update using (is_owner()) with check (is_owner());
create policy "owner delete" on bouts for delete using (is_owner());
create policy "read" on announcements for select using (true);
create policy "staff post" on announcements for insert with check (is_staff());
create policy "owner delete" on announcements for delete using (is_owner());

create view leaderboard with (security_invoker=true) as
with res as (
 select event_id, winner as pid, 1 as w, 0 as l from bouts
 union all select event_id, case when winner=player_a then player_b else player_a end, 0, 1 from bouts)
select p.id, p.discord_name, p.avatar_url, sum(w)::int as wins, sum(l)::int as losses, count(distinct event_id)::int as events_played
from res join profiles p on p.id=res.pid group by p.id order by wins desc, losses asc;

create view bounties with (security_invoker=true) as
with s as (select * from settings where id=1),
elig as (select l.* from leaderboard l, s where l.events_played>=s.min_events and (select count(distinct event_id) from bouts)>=s.unlock_after)
select (row_number() over (order by wins desc, losses asc))::int as bounty_rank, elig.*,
 case row_number() over (order by wins desc, losses asc) when 1 then (select prize1 from s) when 2 then (select prize2 from s) else (select prize3 from s) end as prize
from elig order by 1 limit 3;

grant select on leaderboard, bounties to anon, authenticated;

-- ===== bracket.sql =====
-- Run this ONCE in Supabase > SQL Editor (after schema.sql). Adds event sign-ups and brackets.
create table event_signups(event_id bigint not null references events on delete cascade, player_id uuid not null references profiles on delete cascade, created_at timestamptz default now(), primary key(event_id,player_id));
create table matches(id bigint generated always as identity primary key, event_id bigint not null references events on delete cascade, round int not null, slot int not null, player_a uuid references profiles on delete set null, player_b uuid references profiles on delete set null, winner uuid references profiles on delete set null, bout_id bigint references bouts on delete set null, unique(event_id,round,slot));
alter table event_signups enable row level security; alter table matches enable row level security;
create policy "read" on event_signups for select using (true);
create policy "join self or staff adds" on event_signups for insert with check (player_id=auth.uid() or is_staff());
create policy "leave self or staff removes" on event_signups for delete using (player_id=auth.uid() or is_staff());
create policy "read" on matches for select using (true);
create policy "staff manage" on matches for all using (is_staff()) with check (is_staff());

-- Run once in Supabase > SQL Editor. Limits each event to 30 sign-ups.
create or replace function cap_signups() returns trigger language plpgsql as $$
begin if (select count(*) from event_signups where event_id=new.event_id)>=30 then raise exception 'Maximum 30 players per event'; end if; return new; end $$;
drop trigger if exists cap_signups_t on event_signups;
create trigger cap_signups_t before insert on event_signups for each row execute function cap_signups();

-- ===== rewards_text.sql =====
-- Run once in Supabase > SQL Editor. Lets bounty rewards be any text (e.g. "VRC+ for 1 month").
drop view if exists bounties;
alter table settings alter column prize1 drop default, alter column prize2 drop default, alter column prize3 drop default;
alter table settings alter column prize1 type text using prize1::text || ' pts', alter column prize2 type text using prize2::text || ' pts', alter column prize3 type text using prize3::text || ' pts';
alter table settings alter column prize1 set default 'VRC+ for 1 month', alter column prize2 set default '300 pts', alter column prize3 set default '150 pts';
update settings set prize1='VRC+ for 1 month' where id=1;

create view bounties with (security_invoker=true) as
with s as (select * from settings where id=1),
elig as (select l.* from leaderboard l, s where l.events_played>=s.min_events and (select count(distinct event_id) from bouts)>=s.unlock_after)
select (row_number() over (order by wins desc, losses asc))::int as bounty_rank, elig.*,
 case row_number() over (order by wins desc, losses asc) when 1 then (select prize1 from s) when 2 then (select prize2 from s) else (select prize3 from s) end as prize
from elig order by 1 limit 3;
grant select on bounties to anon, authenticated;

-- ===== teams_features.sql =====
-- Run once in Supabase > SQL Editor (after the earlier SQL files).
-- 1) Players pick a team, 2) team points, 3) team-vs-team matches.
alter table profiles add column team_id bigint references teams on delete set null;
create or replace function set_my_team(t bigint) returns void language sql security definer set search_path=public as $$ update profiles set team_id=t where id=auth.uid() $$;
grant execute on function set_my_team(bigint) to authenticated;
alter table settings add column team_win_points int not null default 1, add column team_match_points int not null default 5;

create table team_matches(id bigint generated always as identity primary key, title text, team_a bigint not null references teams on delete cascade, team_b bigint not null references teams on delete cascade, match_date date not null default current_date, finished boolean not null default false, winner_team bigint references teams on delete set null, created_by uuid default auth.uid(), check (team_a<>team_b));
alter table team_matches enable row level security;
create policy "read" on team_matches for select using (true);
create policy "staff add" on team_matches for insert with check (is_staff());
create policy "staff update" on team_matches for update using (is_staff()) with check (is_staff());
create policy "owner delete" on team_matches for delete using (is_owner());
alter table bouts alter column event_id drop not null;
alter table bouts add column team_match_id bigint references team_matches on delete cascade;

drop view if exists bounties;
drop view if exists leaderboard;
create view leaderboard with (security_invoker=true) as
with res as (
 select event_id, winner as pid, 1 as w, 0 as l from bouts
 union all select event_id, case when winner=player_a then player_b else player_a end, 0, 1 from bouts)
select p.id, p.discord_name, p.avatar_url, p.team_id, t.name as team_name, sum(w)::int as wins, sum(l)::int as losses, count(distinct event_id)::int as events_played
from res join profiles p on p.id=res.pid left join teams t on t.id=p.team_id group by p.id, t.name order by wins desc, losses asc;

create view bounties with (security_invoker=true) as
with s as (select * from settings where id=1),
elig as (select l.* from leaderboard l, s where l.events_played>=s.min_events and (select count(distinct event_id) from bouts)>=s.unlock_after)
select (row_number() over (order by wins desc, losses asc))::int as bounty_rank, elig.*,
 case row_number() over (order by wins desc, losses asc) when 1 then (select prize1 from s) when 2 then (select prize2 from s) else (select prize3 from s) end as prize
from elig order by 1 limit 3;

create view team_leaderboard with (security_invoker=true) as
with s as (select * from settings where id=1),
w as (select p.team_id, count(*) as n from bouts b join profiles p on p.id=b.winner where p.team_id is not null group by p.team_id),
m as (select winner_team as team_id, count(*) as n from team_matches where finished and winner_team is not null group by winner_team)
select t.id, t.name, t.icon_url, coalesce(w.n,0)::int as bout_wins, coalesce(m.n,0)::int as match_wins,
 (coalesce(w.n,0)*s.team_win_points + coalesce(m.n,0)*s.team_match_points)::int as points,
 (select count(*) from profiles where team_id=t.id)::int as members
from teams t cross join s left join w on w.team_id=t.id left join m on m.team_id=t.id
order by points desc, bout_wins desc, t.name;
grant select on leaderboard, bounties, team_leaderboard to anon, authenticated;

-- ===== timezones.sql =====
-- Run once in Supabase > SQL Editor. Adds player time zones and event start times.
alter table profiles add column timezone text;
create or replace function set_my_timezone(tz text) returns void language sql security definer set search_path=public as $$ update profiles set timezone=left(tz,64) where id=auth.uid() $$;
grant execute on function set_my_timezone(text) to authenticated;
alter table events add column starts_at timestamptz, add column host_timezone text;

-- ===== profile.sql =====
-- Run once in Supabase > SQL Editor. Adds profile bio and custom profile pictures.
alter table profiles add column bio text, add column discord_avatar_url text;
update profiles set discord_avatar_url=avatar_url where discord_avatar_url is null;

create or replace function handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
begin insert into profiles(id,discord_name,avatar_url,discord_avatar_url) values(new.id, coalesce(new.raw_user_meta_data->>'full_name',new.raw_user_meta_data->>'name','player'), new.raw_user_meta_data->>'avatar_url', new.raw_user_meta_data->>'avatar_url') on conflict do nothing; return new; end $$;

-- Players can change only their own bio and picture, and the picture must be one stored in this project's avatars bucket.
create or replace function update_my_profile(p_bio text, p_avatar text) returns void language plpgsql security definer set search_path=public as $$
begin
 if p_avatar is not null and p_avatar not like 'https://relklwyejwexxgwodbde.supabase.co/storage/v1/object/public/avatars/'||auth.uid()::text||'/%' then raise exception 'Invalid picture'; end if;
 update profiles set bio=left(coalesce(p_bio,''),300), avatar_url=coalesce(p_avatar,avatar_url) where id=auth.uid();
end $$;
create or replace function reset_my_avatar() returns void language sql security definer set search_path=public as $$ update profiles set avatar_url=discord_avatar_url where id=auth.uid() $$;
grant execute on function update_my_profile(text,text), reset_my_avatar() to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('avatars','avatars',true,2097152,array['image/png','image/jpeg','image/webp','image/gif']) on conflict (id) do nothing;
create policy "avatars public read" on storage.objects for select using (bucket_id='avatars');
create policy "avatars upload own" on storage.objects for insert to authenticated with check (bucket_id='avatars' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "avatars update own" on storage.objects for update to authenticated using (bucket_id='avatars' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "avatars delete own" on storage.objects for delete to authenticated using (bucket_id='avatars' and (storage.foldername(name))[1]=auth.uid()::text);

-- ===== champions.sql =====
-- Run once in Supabase > SQL Editor. Adds the Champions photo gallery.
create table champions(id bigint generated always as identity primary key, event_id bigint references events on delete set null, player_id uuid references profiles on delete set null, caption text, image_url text not null check (image_url like 'https://relklwyejwexxgwodbde.supabase.co/storage/v1/object/public/champions/%'), image_path text not null, created_by uuid default auth.uid(), created_at timestamptz not null default now());
alter table champions enable row level security;
create policy "read" on champions for select using (true);
create policy "staff add" on champions for insert with check (is_staff());
create policy "owner edit" on champions for update using (is_owner()) with check (is_owner());
create policy "owner delete" on champions for delete using (is_owner());

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('champions','champions',true,5242880,array['image/png','image/jpeg','image/webp']) on conflict (id) do nothing;
create policy "champions public read" on storage.objects for select using (bucket_id='champions');
create policy "champions staff upload" on storage.objects for insert to authenticated with check (bucket_id='champions' and is_staff());
create policy "champions owner delete" on storage.objects for delete to authenticated using (bucket_id='champions' and is_owner());

-- ===== champion_badges.sql =====
-- Run once in Supabase > SQL Editor. Counts tournament wins per player (capped at 1000) for the "Nx Champion" badge.
create view champion_counts with (security_invoker=true) as
with fin as (
 select distinct on (m.event_id) m.event_id, m.winner
 from matches m
 where m.round=(select max(round) from matches where event_id=m.event_id) and m.winner is not null
 order by m.event_id, m.slot)
select winner as player_id, least(count(*),1000)::int as titles from fin group by winner;
grant select on champion_counts to anon, authenticated;

-- ===== link people who already logged in before this setup =====
insert into profiles(id,discord_name,avatar_url,discord_avatar_url)
select id, coalesce(raw_user_meta_data->>'full_name',raw_user_meta_data->>'name','player'), raw_user_meta_data->>'avatar_url', raw_user_meta_data->>'avatar_url' from auth.users on conflict do nothing;
