-- Run once in Supabase > SQL Editor. Counts tournament wins per player (capped at 1000) for the "Nx Champion" badge.
create view champion_counts with (security_invoker=true) as
with fin as (
 select distinct on (m.event_id) m.event_id, m.winner
 from matches m
 where m.round=(select max(round) from matches where event_id=m.event_id) and m.winner is not null
 order by m.event_id, m.slot)
select winner as player_id, least(count(*),1000)::int as titles from fin group by winner;
grant select on champion_counts to anon, authenticated;
