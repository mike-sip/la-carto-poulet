begin;
select plan(5);

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'a1@test.fr');
insert into public.apple_tokens (user_id, refresh_token) values ('00000000-0000-0000-0000-0000000000a1', 'secret');

select ok((select relrowsecurity from pg_class where oid = 'public.apple_tokens'::regclass), 'RLS is on');

set local role anon;
select throws_ok($$select * from public.apple_tokens$$, '42501', null, 'anon cannot read tokens');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "00000000-0000-0000-0000-0000000000a1", "role": "authenticated"}', true);
select throws_ok($$select * from public.apple_tokens$$, '42501', null, 'not even the owner can read their token');
select throws_ok($$insert into public.apple_tokens values ('00000000-0000-0000-0000-0000000000a1', 'x')$$, '42501', null, 'nor write one');

reset role;
delete from auth.users where id = '00000000-0000-0000-0000-0000000000a1';
select is((select count(*)::int from public.apple_tokens), 0, 'deleting the user deletes the token');

select * from finish();
rollback;
