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
