-- Run once in Supabase > SQL Editor. Adds player time zones and event start times.
alter table profiles add column timezone text;
create or replace function set_my_timezone(tz text) returns void language sql security definer set search_path=public as $$ update profiles set timezone=left(tz,64) where id=auth.uid() $$;
grant execute on function set_my_timezone(text) to authenticated;
alter table events add column starts_at timestamptz, add column host_timezone text;
