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
