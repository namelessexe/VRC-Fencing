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
