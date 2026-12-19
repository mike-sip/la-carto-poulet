begin;
select plan(17);

insert into public.restaurants (osm_id, name, kind, location)
values ('node/1', 'Le Poulet Doré', 'fast_food', 'SRID=4326;POINT(4.84 45.75)'),
       ('node/2', 'Chicken Street', 'fast_food', 'SRID=4326;POINT(4.85 45.76)');
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000a' || n)::uuid, 'a' || n || '@test.fr' from generate_series(1, 2) n;
insert into public.profiles
select ('00000000-0000-0000-0000-0000000000a' || n)::uuid, 'TestPhoto' || n from generate_series(1, 2) n;

select is((select array[public::text, file_size_limit::text, array_to_string(allowed_mime_types, ',')]
           from storage.buckets where id = 'rating-photos'),
  array['true', '512000', 'image/jpeg'], 'public bucket, JPEG only, 500 KB max');

-- Storage RLS: a1 writes only under a1/.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}', true);
select lives_ok($$insert into storage.objects (bucket_id, name) values
  ('rating-photos', '00000000-0000-0000-0000-0000000000a1/11111111-1111-1111-1111-111111111111.jpg'),
  ('rating-photos', '00000000-0000-0000-0000-0000000000a1/22222222-2222-2222-2222-222222222222.jpg'),
  ('rating-photos', '00000000-0000-0000-0000-0000000000a1/33333333-3333-3333-3333-333333333333.jpg')$$,
  'a user uploads into their own folder');
select throws_ok($$insert into storage.objects (bucket_id, name)
  values ('rating-photos', '00000000-0000-0000-0000-0000000000a2/44444444-4444-4444-4444-444444444444.jpg')$$,
  '42501', null, 'a user cannot upload into someone else''s folder');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a2", "role": "authenticated"}', true);
insert into storage.objects (bucket_id, name)
values ('rating-photos', '00000000-0000-0000-0000-0000000000a2/55555555-5555-5555-5555-555555555555.jpg');
select is((select count(*)::int from storage.objects where bucket_id = 'rating-photos'), 1, 'a user lists only their own photos');
select set_config('storage.allow_delete_query', 'true', true);
delete from storage.objects where name like '00000000-0000-0000-0000-0000000000a1/%';
select set_config('storage.allow_delete_query', 'false', true);
reset role;
select is((select count(*)::int from storage.objects where name like '00000000-0000-0000-0000-0000000000a1/%'), 3,
  'a user cannot delete someone else''s photos');

set local role anon;
select throws_ok($$insert into storage.objects (bucket_id, name)
  values ('rating-photos', '00000000-0000-0000-0000-0000000000a1/66666666-6666-6666-6666-666666666666.jpg')$$,
  '42501', null, 'signed-out visitors cannot upload');

-- photo_path: writable by the author, only inside their own folder.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}', true);
select lives_ok($$insert into public.ratings (restaurant_id, user_id, stars, photo_path)
  select id, auth.uid(), 4, '00000000-0000-0000-0000-0000000000a1/11111111-1111-1111-1111-111111111111.jpg'
  from public.restaurants where osm_id = 'node/1'$$, 'a user adds a rating with their photo');
select throws_ok($$insert into public.ratings (restaurant_id, user_id, stars, photo_path)
  select id, auth.uid(), 4, '00000000-0000-0000-0000-0000000000a2/55555555-5555-5555-5555-555555555555.jpg'
  from public.restaurants where osm_id = 'node/2'$$, '23514', null, 'a rating cannot point to someone else''s photo');
select lives_ok($$update public.ratings
  set photo_path = '00000000-0000-0000-0000-0000000000a1/22222222-2222-2222-2222-222222222222.jpg'
  where user_id = auth.uid()$$, 'a user replaces their photo');
select is((select photo_path from public.rating_list where user_id = auth.uid()),
  '00000000-0000-0000-0000-0000000000a1/22222222-2222-2222-2222-222222222222.jpg', 'the list shows the photo');

select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a2", "role": "authenticated"}', true);
update public.ratings set photo_path = null where user_id = '00000000-0000-0000-0000-0000000000a1';
reset role;
select isnt((select photo_path from public.ratings where user_id = '00000000-0000-0000-0000-0000000000a1'), null,
  'a user cannot remove someone else''s photo');

-- Moderation: hidden ratings and blocked authors take their photo with them.
set local role authenticated;
insert into public.blocks values ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000a1');
select is((select count(*)::int from public.rating_list where photo_path is not null), 0,
  'a blocked author''s photo is not listed');
reset role;
update public.ratings set hidden = true where user_id = '00000000-0000-0000-0000-0000000000a1';
set local role anon;
select is((select count(*)::int from public.rating_list where photo_path is not null), 0,
  'a hidden rating''s photo is not listed');
reset role;
update public.ratings set hidden = false where user_id = '00000000-0000-0000-0000-0000000000a1';

-- Cleanup: deleting the rating deletes its photo; deleting the account deletes every photo in the folder.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}', true);
select lives_ok($$delete from public.ratings where user_id = auth.uid()$$, 'a user deletes their rating');
reset role;
select is((select count(*)::int from storage.objects
           where name = '00000000-0000-0000-0000-0000000000a1/22222222-2222-2222-2222-222222222222.jpg'), 0,
  'the rating''s photo is gone');

set local role authenticated;
select lives_ok($$select public.delete_my_account()$$, 'a user deletes their account');
reset role;
select is((select array_agg(name) from storage.objects where bucket_id = 'rating-photos'),
  array['00000000-0000-0000-0000-0000000000a2/55555555-5555-5555-5555-555555555555.jpg'],
  'all their photos are gone, the other user''s stay');

select * from finish();
rollback;
