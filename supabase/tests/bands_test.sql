begin;
select plan(17);

insert into public.restaurants (osm_id, name, kind, location)
select 'test/band' || n, 'Poulet ' || n, 'fast_food', 'SRID=4326;POINT(4.84 45.75)' from generate_series(1, 2) n;
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000003' || lpad(n::text, 2, '0'))::uuid, 'band' || n || '@test.fr' from generate_series(1, 14) n;
insert into public.profiles
select ('00000000-0000-0000-0000-0000000003' || lpad(n::text, 2, '0'))::uuid, 'TestBande' || n from generate_series(1, 14) n;
insert into public.ratings (restaurant_id, user_id, stars, hidden, created_at)
select r.id, ('00000000-0000-0000-0000-0000000003' || x.who)::uuid, x.stars, x.hidden, x.day
from (values ('test/band1', '01', 5, false, now()), ('test/band1', '02', 2, false, now() - interval '40 days'),
             ('test/band2', '02', 1, true, now())) x (osm, who, stars, hidden, day)
join public.restaurants r on r.osm_id = x.osm;
create temp table made (code text);
grant select, insert on made to authenticated;
create function pg_temp.as_user(n int) returns text language sql as $$
  select set_config('request.jwt.claims',
    '{"sub": "00000000-0000-0000-0000-0000000003' || lpad(n::text, 2, '0') || '", "role": "authenticated"}', true) $$;

set local role anon;
select throws_ok($$select public.create_band(0)$$, '42501', null, 'a visitor cannot make a band');
select throws_ok($$select public.my_band()$$, '42501', null, 'nor read one');

set local role authenticated;
select pg_temp.as_user(1);
select throws_ok($$select * from public.bands$$, '42501', null, 'the bands are closed');
select throws_ok($$select * from public.band_members$$, '42501', null, 'so are their members');
select is(public.my_band(), null, 'no band at first');
select throws_ok($$select public.create_band(8)$$, '23514', null, 'names come from the list');
select lives_ok($$select public.create_band(3)$$, 'a user makes a band');
insert into made select public.my_band() ->> 'code';
select throws_ok($$select public.create_band(1)$$, '23505', null, 'one band at a time');

select pg_temp.as_user(2);
select throws_ok($$select public.join_band('NOPE')$$, 'P0002', null, 'a wrong code opens nothing');
select lives_ok($$select public.join_band(' ' || lower(code) || ' ') from made$$, 'a friend joins with the code, however typed');
select is((select jsonb_path_query_array(public.my_band(), '$.members[*].month')), '[1, 0]'::jsonb,
  'this month leaves out old and hidden ratings');
select is((select jsonb_path_query_array(public.my_band(), '$.places[*].ratings[*].stars')), '[5, 2]'::jsonb,
  'the shared carnet has everyone''s visible ratings');

insert into public.blocks (blocker_id, blocked_id)
values ('00000000-0000-0000-0000-000000000302', '00000000-0000-0000-0000-000000000301');
select is((select jsonb_path_query_array(public.my_band(), '$.members[*].nickname')), '["TestBande2"]'::jsonb,
  'someone I blocked is left out');

do $$ begin
  for n in 3..12 loop
    perform pg_temp.as_user(n);
    perform public.join_band(code) from made;
  end loop;
end $$;
select pg_temp.as_user(13);
select throws_ok($$select public.join_band(code) from made$$, '54000', null, 'twelve at most');
select is(public.my_band(), null, 'an outsider sees nothing');

do $$ begin
  for n in 2..12 loop
    perform pg_temp.as_user(n);
    perform public.leave_band();
  end loop;
end $$;
reset role;
select is((select count(*)::int from public.bands b join made using (code)), 1, 'a band lives while someone stays');
set local role authenticated;
select pg_temp.as_user(1);
select public.leave_band();
reset role;
select is((select count(*)::int from public.bands b join made using (code)), 0, 'the last one out erases it');

select * from finish();
rollback;
