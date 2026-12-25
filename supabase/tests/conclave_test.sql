begin;
select plan(21);

insert into public.restaurants (osm_id, name, kind, location)
select 'test/conclave' || n, 'Poulet ' || n, 'fast_food', 'SRID=4326;POINT(4.84 45.75)' from generate_series(1, 4) n;
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000002a' || n)::uuid, 'conclave' || n || '@test.fr' from generate_series(1, 2) n;
insert into public.profiles
select ('00000000-0000-0000-0000-0000000002a' || n)::uuid, 'TestConclave' || n from generate_series(1, 2) n;
create temp table t as select id, right(osm_id, 1)::int as n from public.restaurants where osm_id like 'test/conclave%';
create temp table made (id uuid);
grant select on t to anon, authenticated;
grant select, insert on made to anon, authenticated;

set local role anon;
select throws_ok($$select public.create_conclave(array[1, 2, 3]::bigint[])$$, '42501', null, 'a visitor cannot start a conclave');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000002a1", "role": "authenticated"}', true);
select throws_ok($$select public.create_conclave((select array_agg(id) from t where n = 1))$$, '22023', null, 'one place is not a choice');
select throws_ok($$select public.create_conclave((select array_agg(id) from t))$$, '22023', null, 'four are too many');
select lives_ok($$insert into made select public.create_conclave((select array_agg(id order by n desc) from t where n <= 3))$$,
  'a user starts a conclave');
select is((select public.get_conclave(id) ->> 'is_mine' from made), 'true', 'its creator is recognised');

set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);
select throws_ok($$select * from public.conclaves$$, '42501', null, 'the conclaves are closed');
select throws_ok($$select * from public.conclave_choices$$, '42501', null, 'so are the choices');
select throws_ok($$select * from public.conclave_votes$$, '42501', null, 'and the votes');
select is((select jsonb_path_query_array(public.get_conclave(id), '$.choices[*].name') from made),
  '["Poulet 3", "Poulet 2", "Poulet 1"]'::jsonb, 'a visitor with the link sees the choices, in order');
select is((select public.get_conclave(id) ->> 'is_mine' from made), 'false', 'but does not own them');
select lives_ok($$select public.vote_conclave(made.id, '00000000-0000-0000-0000-00000000000a', t.id) from made, t where n = 1$$,
  'a visitor votes');
select lives_ok($$select public.vote_conclave(made.id, '00000000-0000-0000-0000-00000000000a', t.id) from made, t where n = 2$$,
  'and changes their mind');
select is((select jsonb_path_query_array(public.get_conclave(id), '$.choices[*].votes') from made), '[0, 1, 0]'::jsonb,
  'which moves the vote instead of adding one');
select throws_ok($$select public.vote_conclave(made.id, '00000000-0000-0000-0000-00000000000b', t.id) from made, t where n = 4$$,
  '23503', null, 'only the places drawn can be voted for');
select is(public.get_conclave('00000000-0000-0000-0000-000000000000'), null, 'an unknown conclave is empty');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000002a2", "role": "authenticated"}', true);
select public.close_conclave(id) from made;
select is((select public.get_conclave(id) ->> 'is_closed' from made), 'false', 'someone else cannot close it');
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000002a1", "role": "authenticated"}', true);
select public.close_conclave(id) from made;
select throws_ok($$select public.vote_conclave(made.id, '00000000-0000-0000-0000-00000000000c', t.id) from made, t where n = 1$$,
  '55000', null, 'no vote once its creator closed it');

reset role;
insert into public.conclaves (creator_id) select '00000000-0000-0000-0000-0000000002a1' from generate_series(1, 9);
set local role authenticated;
select throws_ok($$select public.create_conclave((select array_agg(id) from t where n <= 3))$$, '54000', null, 'ten a day at most');
reset role;
select is((select public.get_conclave(c.id) -> 'choices' from public.conclaves c
           where not exists (select 1 from public.conclave_choices h where h.conclave_id = c.id) limit 1), '[]'::jsonb,
  'a conclave whose places are gone stays readable');
update public.conclaves set created_at = now() - interval '8 days';
select is((select public.get_conclave(id) from made), null, 'nothing is shown after 7 days');
delete from auth.users where id = '00000000-0000-0000-0000-0000000002a1';
select is((select count(*)::int from public.conclave_votes v join made on made.id = v.conclave_id), 0,
  'deleting the account removes its conclaves and their votes');

select * from finish();
rollback;
