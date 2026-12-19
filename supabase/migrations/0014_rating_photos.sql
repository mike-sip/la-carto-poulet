-- One photo per rating. The app compresses it (max 1600 px, JPEG), the bucket refuses anything else over 500 KB.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('rating-photos', 'rating-photos', true, 512000, array['image/jpeg']);

-- Users write, list and delete only under their own `user_id/` folder. Reads go through the public URL.
create policy "users upload their rating photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'rating-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "users list their rating photos" on storage.objects for select to authenticated
  using (bucket_id = 'rating-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "users delete their rating photos" on storage.objects for delete to authenticated
  using (bucket_id = 'rating-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- The path must sit in the author's own folder, so a rating can't show someone else's photo.
alter table public.ratings add column photo_path text
  check (photo_path ~ ('^' || user_id::text || '/[0-9a-f-]+\.jpg$'));
grant insert (photo_path), update (photo_path) on public.ratings to authenticated;

-- The view already drops hidden ratings and blocked authors, so their photos are never listed.
-- The file name is a random UUID, so the public URL of a hidden photo can't be guessed.
create or replace view public.rating_list with (security_invoker = true) as
  select r.id, r.restaurant_id, r.stars, r.comment, r.created_at, p.nickname,
         r.user_id, coalesce(r.user_id = (select auth.uid()), false) as is_mine, r.photo_path
  from public.ratings r join public.profiles p using (user_id)
  where not r.hidden
    and not exists (select 1 from public.blocks b where b.blocked_id = r.user_id);

-- The app removes photos through the Storage API first. These are the safety net for the paths it can't
-- cover (account deletion cascade, a restaurant dropped by the import, a failed call): they delete the
-- object's row, so the photo stops being served at once.
-- shortcut: SQL can't reach the file itself, so that rare case leaves an unreachable file; clean it up
-- from the dashboard if the bucket nears the 1 GB free tier.
-- storage.allow_delete_query lifts Storage's guard against SQL deletes, for this statement only.
create function public.delete_rating_photo() returns trigger language plpgsql security definer set search_path = '' as $$
declare
  guard text := current_setting('storage.allow_delete_query', true);
begin
  perform set_config('storage.allow_delete_query', 'true', true);
  delete from storage.objects where bucket_id = 'rating-photos' and name = old.photo_path;
  perform set_config('storage.allow_delete_query', coalesce(guard, 'false'), true);
  return null;
end $$;
revoke execute on function public.delete_rating_photo() from public, anon, authenticated;
create trigger ratings_delete_photo after delete on public.ratings
  for each row when (old.photo_path is not null) execute function public.delete_rating_photo();

-- Also drops photos no rating points to anymore (a replaced photo whose removal failed).
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform set_config('storage.allow_delete_query', 'true', true);
  delete from storage.objects
  where bucket_id = 'rating-photos' and (storage.foldername(name))[1] = auth.uid()::text;
  perform set_config('storage.allow_delete_query', 'false', true);
  delete from auth.users where id = auth.uid();
end $$;
