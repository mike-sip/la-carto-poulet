begin;
select plan(18);

-- Far enough ahead that no real cup is touched. City n has 100 - n places, so its seed follows its number among those drawn.
insert into public.restaurants (osm_id, name, kind, city, location)
select 'test/cup' || n || '-' || i, 'Poulet', 'fast_food', 'TestVille' || lpad(n::text, 2, '0'), 'SRID=4326;POINT(4.84 45.75)'
from generate_series(1, 16) n, generate_series(1, 400 - n) i;
create function pg_temp.vote(day int, match int, seed int, times int) returns void language sql as $$
  select public.cup_vote_at(make_timestamptz(2090, 3, day, 12, 0, 0, 'Europe/Paris'), match, gen_random_uuid(), seed)
  from generate_series(1, times) $$;
create function pg_temp.seeds(day int, round int) returns jsonb language sql as $$
  select jsonb_path_query_array(public.cup_at(make_timestamptz(2090, 3, day, 12, 0, 0, 'Europe/Paris')),
    '$.matches[*] ? (@.round == $r).teams[*].seed', jsonb_build_object('r', round)) $$;

select is(public.cup_round('2026-03-31 23:30+02'), 4, 'the last days belong to the champion');
select is(public.cup_round('2026-03-31 22:30+00'), 1, 'months turn at midnight in Paris');
select is(pg_temp.seeds(1, 1), '[1, 8, 2, 7, 3, 6, 4, 5]'::jsonb, 'the best seeds meet the last ones');
select is((select count(*)::int from public.cup_teams where month = '2090-03-01'), 8, 'eight cities are drawn');
select is(pg_temp.seeds(2, 1), '[1, 8, 2, 7, 3, 6, 4, 5]'::jsonb, 'once only');
select is(pg_temp.seeds(2, 2), '[]'::jsonb, 'no semi-final yet');
select lives_ok($$select pg_temp.vote(3, 1, 8, 2)$$, 'votes count');
select lives_ok($$select pg_temp.vote(3, 1, 1, 1)$$, 'for both sides');
select throws_ok($$select pg_temp.vote(3, 1, 2, 1)$$, '22023', null, 'a city from another match is refused');
select throws_ok($$select pg_temp.vote(3, 5, 1, 1)$$, '22023', null, 'so is a match that does not exist');
select is(pg_temp.seeds(8, 2), '[8, 4, 2, 3]'::jsonb, 'the most votes go through; without any, the better seed does');
select pg_temp.vote(9, 1, 8, 1);
select pg_temp.vote(9, 2, 3, 1);
select is(pg_temp.seeds(15, 3), '[8, 3]'::jsonb, 'then the final');
select throws_ok($$select pg_temp.vote(22, 1, 8, 1)$$, '55000', null, 'no vote once it is over');
select public.cup_vote_at('2090-03-16 12:00+01', 1, '00000000-0000-0000-0000-00000000000a', 8);
select public.cup_vote_at('2090-03-16 12:00+01', 1, '00000000-0000-0000-0000-00000000000a', 3);
select is((select array_agg(seed::int) from public.cup_votes where voter = '00000000-0000-0000-0000-00000000000a'), array[3],
  'voting again moves the vote');

set local role anon;
select throws_ok($$select * from public.cup_votes$$, '42501', null, 'the votes are closed');
select throws_ok($$select * from public.cup_teams$$, '42501', null, 'so are the cities');
select throws_ok($$select public.cup_vote_at(now(), 1, gen_random_uuid(), 1)$$, '42501', null, 'a visitor cannot choose the date');
select is(jsonb_typeof(public.get_cup()), 'object', 'but reads the cup');

select * from finish();
rollback;
