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
