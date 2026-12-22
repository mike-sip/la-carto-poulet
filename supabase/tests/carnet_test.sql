begin;
select plan(9);

insert into public.restaurants (osm_id, name, kind, city, location)
select 'node/97' || n, 'Carnet ' || n, 'fast_food', case when n < 4 then 'Testville' else 'Ailleurs' end,
       'SRID=4326;POINT(-30.00 40.00)' from generate_series(1, 4) n;
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000002' || lpad(n::text, 2, '0'))::uuid, 'carnet' || n || '@test.fr' from generate_series(1, 13) n;
insert into public.profiles
select ('00000000-0000-0000-0000-0000000002' || lpad(n::text, 2, '0'))::uuid, 'Carnet' || lpad(n::text, 2, '0') from generate_series(1, 13) n;
-- User 1 rated 3 places in Testville, users 2 to 12 two, user 13 one there and one elsewhere.
insert into public.ratings (user_id, restaurant_id, stars)
select p.user_id, r.id, 4 from public.profiles p, public.restaurants r
where p.nickname like 'Carnet__' and r.osm_id like 'node/97_'
  and case p.nickname when 'Carnet01' then r.osm_id <= 'node/973' when 'Carnet13' then r.osm_id in ('node/971', 'node/974')
      else r.osm_id <= 'node/972' end;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-000000000213", "role": "authenticated"}', true);
select is((select array_agg(name order by name) from public.my_tastings), array['Carnet 1', 'Carnet 4'], 'my carnet holds my ratings only');
select is((select array[place, tastings] from public.city_ranking('Testville') limit 1), array[1, 3], 'most tastings first');
select is((select count(*)::int from public.city_ranking('Testville')), 11, 'top 10 plus me');
select is((select array[place, tastings] from public.city_ranking('Testville') where is_me), array[13, 1], 'my own place, counting this city only');
insert into public.blocks (blocker_id, blocked_id) values (auth.uid(), '00000000-0000-0000-0000-000000000201');
select is((select count(*)::int from public.city_ranking('Testville') where nickname = 'Carnet01'), 0, 'people I blocked are left out');
select is((select count(*)::int from public.city_ranking('Nulle part')), 0, 'unknown city: empty');

reset role;
update public.ratings set hidden = true where user_id = '00000000-0000-0000-0000-000000000202';
set local role authenticated;
select is((select count(*)::int from public.city_ranking('Testville') where nickname = 'Carnet02'), 0, 'hidden ratings do not count');

set local role anon;
select throws_ok($$select * from public.my_tastings$$, '42501', null, 'signed-out visitors have no carnet');
select throws_ok($$select * from public.city_ranking('Testville')$$, '42501', null, 'nor the ranking');

select * from finish();
rollback;
