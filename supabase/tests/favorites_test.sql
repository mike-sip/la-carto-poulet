begin;
select plan(12);

insert into public.restaurants (osm_id, name, kind, location) values
  ('node/1', 'Le Poulet Doré', 'fast_food', 'SRID=4326;POINT(4.84 45.75)'),
  ('node/2', 'Frango Rei', 'restaurant', 'SRID=4326;POINT(2.35 48.85)');
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000001a' || n)::uuid, 'fav' || n || '@test.fr' from generate_series(1, 2) n;
insert into public.profiles
select ('00000000-0000-0000-0000-0000000001a' || n)::uuid, 'TestFav' || n from generate_series(1, 2) n;
create temp table t as select id, osm_id from public.restaurants where osm_id in ('node/1', 'node/2');
grant select on t to anon, authenticated;
-- fav2 already saved node/1.
insert into public.favorites (user_id, restaurant_id)
select '00000000-0000-0000-0000-0000000001a2', id from t where osm_id = 'node/1';

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000001a1", "role": "authenticated"}', true);
select lives_ok($$insert into public.favorites (user_id, restaurant_id) select auth.uid(), id from t$$,
  'a user saves restaurants');
select throws_ok($$insert into public.favorites (user_id, restaurant_id) select auth.uid(), id from t where osm_id = 'node/1'$$,
  '23505', null, 'saving twice is refused by the primary key');
select throws_ok($$insert into public.favorites (user_id, restaurant_id)
                   select '00000000-0000-0000-0000-0000000001a2', id from t where osm_id = 'node/2'$$,
  '42501', null, 'cannot save in someone else''s name');
select is((select count(*)::int from public.favorites), 2, 'a user reads only their own favorites');
select is((select array_agg(name order by name) from public.my_favorites), array['Frango Rei', 'Le Poulet Doré'],
  'my_favorites lists them');
select is((select lat from public.my_favorites where name = 'Le Poulet Doré'), 45.75::float8, 'with coordinates for the map');
delete from public.favorites where user_id = '00000000-0000-0000-0000-0000000001a2';
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000001a2", "role": "authenticated"}', true);
select is((select count(*)::int from public.favorites), 1, 'cannot delete someone else''s favorites');
delete from public.favorites;
select is((select count(*)::int from public.favorites), 0, 'a user removes their own favorite');

set local role anon;
select throws_ok($$select * from public.favorites$$, '42501', null, 'signed-out visitors cannot read favorites');
select throws_ok($$select * from public.my_favorites$$, '42501', null, 'nor the list');

-- Deleting an account removes its favorites.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000001a1", "role": "authenticated"}', true);
select public.delete_my_account();
reset role;
select is((select count(*)::int from public.favorites where user_id = '00000000-0000-0000-0000-0000000001a1'), 0,
  'account deletion removes favorites');
insert into public.favorites (user_id, restaurant_id)
select '00000000-0000-0000-0000-0000000001a2', id from t where osm_id = 'node/2';
delete from public.restaurants where osm_id = 'node/2';
select is((select count(*)::int from public.favorites), 0, 'a restaurant removed from the map leaves no favorite behind');

select * from finish();
rollback;
