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
