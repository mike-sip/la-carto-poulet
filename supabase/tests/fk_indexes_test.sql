begin;
select plan(1);

-- Every foreign key in public needs an index whose leading columns are the key's columns.
select is_empty(
  $$
    select c.conrelid::regclass::text || '.' || c.conname
    from pg_constraint c
    where c.contype = 'f'
      and c.connamespace = 'public'::regnamespace
      and not exists (
        select 1 from pg_index i
        where i.indrelid = c.conrelid
          and (i.indkey::int2[])[0:cardinality(c.conkey) - 1] = c.conkey
      )
  $$,
  'every foreign key in public has an index'
);

select * from finish();
rollback;
