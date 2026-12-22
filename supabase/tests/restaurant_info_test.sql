begin;
select plan(6);

insert into public.restaurants (osm_id, name, kind, location, open_hours, timezone, phone, website, takeaway, halal) values
  ('node/961', 'Poulet Infos', 'fast_food', 'SRID=4326;POINT(-30.00 40.00)', '[[690, 840]]', 'Indian/Reunion',
   '+33 1 02 03 04 05', 'https://poulet.test', true, 'only');

select throws_ok($$update public.restaurants set website = 'javascript:alert(1)' where osm_id = 'node/961'$$, '23514', null,
  'only web addresses are stored');
select throws_ok($$update public.restaurants set open_hours = '{}' where osm_id = 'node/961'$$, '23514', null,
  'hours must be a list');

set local role anon;
select is((select open_hours from public.restaurants_in_bbox(39.9, -30.1, 40.1, -29.9)), '[[690, 840]]'::jsonb,
  'the map gets the hours');
select is((select timezone from public.restaurants_in_bbox(39.9, -30.1, 40.1, -29.9)), 'Indian/Reunion', 'and their time zone');
select results_eq($$select lat, lng, phone, website, takeaway, halal from public.restaurant_info where name = 'Poulet Infos'$$,
  $$values (40.0::float8, -30.0::float8, '+33 1 02 03 04 05', 'https://poulet.test', true, 'only')$$,
  'the sheet gets everything, signed out too');
select throws_ok($$update public.restaurants set phone = '0' where osm_id = 'node/961'$$, '42501', null,
  'visitors cannot change it');

select * from finish();
rollback;
