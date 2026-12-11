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
