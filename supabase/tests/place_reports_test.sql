begin;
select plan(8);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000f1', 'f1@test.fr');
insert into public.profiles values ('00000000-0000-0000-0000-0000000000f1', 'TestPlace1');
insert into public.restaurants (id, osm_id, name, kind, location) overriding system value values
  (-901, 'node/901', 'Poulet Un', 'restaurant', 'SRID=4326;POINT(-30.00 40.00)'),
  (-902, 'node/902', 'Poulet Deux', 'restaurant', 'SRID=4326;POINT(-30.00 40.00)');

set local role anon;
select throws_ok($$insert into public.place_reports (restaurant_id, user_id, reason) values (-901, '00000000-0000-0000-0000-0000000000f1', 'closed')$$,
  '42501', null, 'signed-out visitors cannot report a place');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000f1", "role": "authenticated"}', true);
select lives_ok($$insert into public.place_reports (restaurant_id, user_id, reason)
  values (-901, auth.uid(), 'closed'), (-901, auth.uid(), 'hours'), (-902, auth.uid(), 'closed')$$, 'a user reports wrong information');
select throws_ok($$insert into public.place_reports (restaurant_id, user_id, reason) values (-901, auth.uid(), 'closed')$$,
  '23505', null, 'the same report counts once');
select throws_ok($$insert into public.place_reports (restaurant_id, user_id, reason) values (-901, auth.uid(), 'ugly')$$,
  '23514', null, 'the reason comes from the list');
select throws_ok($$insert into public.place_reports (restaurant_id, user_id, reason) values (-901, '00000000-0000-0000-0000-0000000000f2', 'closed')$$,
  '42501', null, 'cannot report in someone else''s name');
select throws_ok($$select * from public.place_reports$$, '42501', null, 'reports are not readable');

reset role;
delete from public.restaurants where id = -902;
select is((select count(*)::int from public.place_reports where user_id = '00000000-0000-0000-0000-0000000000f1'), 2,
  'a deleted restaurant takes its reports along');
delete from auth.users where id = '00000000-0000-0000-0000-0000000000f1';
select is((select count(*)::int from public.place_reports where restaurant_id = -901), 0, 'deleting the account deletes its reports');

select * from finish();
rollback;
