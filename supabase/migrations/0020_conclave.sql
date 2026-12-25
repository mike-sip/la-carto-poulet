-- Conclave du poulet: a group votes between 3 restaurants through a link, without an account.
-- The tables are closed to the API; the functions below are the only way in.
create table public.conclaves (
  id uuid primary key default gen_random_uuid(),
  creator_id uuid not null references public.profiles (user_id) on delete cascade,
  created_at timestamptz not null default now(),
  closes_at timestamptz not null default now() + interval '3 hours'
);
create index conclaves_creator_idx on public.conclaves (creator_id, created_at);

create table public.conclave_choices (
  conclave_id uuid not null references public.conclaves (id) on delete cascade,
  restaurant_id bigint not null references public.restaurants (id) on delete cascade,
  rank smallint not null,
  primary key (conclave_id, restaurant_id)
);
create index conclave_choices_restaurant_idx on public.conclave_choices (restaurant_id);

create table public.conclave_votes (
  conclave_id uuid not null,
  voter uuid not null,  -- random, made by the voter's browser
  restaurant_id bigint not null,
  primary key (conclave_id, voter),
  foreign key (conclave_id, restaurant_id) references public.conclave_choices (conclave_id, restaurant_id) on delete cascade
);
create index conclave_votes_choice_idx on public.conclave_votes (conclave_id, restaurant_id);

alter table public.conclaves enable row level security;
alter table public.conclave_choices enable row level security;
alter table public.conclave_votes enable row level security;
revoke all on public.conclaves, public.conclave_choices, public.conclave_votes from anon, authenticated;

create function public.create_conclave(restaurant_ids bigint[]) returns uuid
language plpgsql volatile security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  new_id uuid;
begin
  if me is null then raise exception 'sign in first' using errcode = '42501'; end if;
  if (select count(distinct r.id) from public.restaurants r where r.id = any (restaurant_ids)) not between 2 and 3
     or cardinality(restaurant_ids) > 3 then
    raise exception 'two or three restaurants' using errcode = '22023';
  end if;
  -- One at a time per user, or parallel calls would pass the daily limit.
  perform pg_advisory_xact_lock(hashtextextended(me::text, 20));
  if (select count(*) from public.conclaves c where c.creator_id = me and c.created_at > now() - interval '1 day') >= 10 then
    raise exception 'too many conclaves today' using errcode = '54000';
  end if;
  delete from public.conclaves c where c.created_at < now() - interval '7 days';
  insert into public.conclaves (creator_id) values (me) returning id into new_id;
  insert into public.conclave_choices (conclave_id, restaurant_id, rank)
    select new_id, t.id, min(t.n) from unnest(restaurant_ids) with ordinality t (id, n) group by t.id;
  return new_id;
end;
$$;

-- Null when unknown or erased.
create function public.get_conclave(conclave uuid) returns jsonb
language sql stable security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'closes_at', c.closes_at,
    'is_closed', c.closes_at <= now(),
    'is_mine', coalesce(c.creator_id = auth.uid(), false),
    'choices', (
      -- Empty if an import removed every place: the app and the page can still read it.
      select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name, 'kind', r.kind, 'address', r.address, 'city', r.city,
                                          'votes', (select count(*) from public.conclave_votes v
                                                    where v.conclave_id = c.id and v.restaurant_id = r.id))
                       order by h.rank), '[]')
      from public.conclave_choices h join public.restaurants r on r.id = h.restaurant_id
      where h.conclave_id = c.id))
  from public.conclaves c
  where c.id = conclave and c.created_at > now() - interval '7 days';
$$;

create function public.vote_conclave(conclave uuid, voter_id uuid, choice bigint) returns void
language plpgsql volatile security definer
set search_path = ''
as $$
begin
  -- The lock keeps the 50-vote limit true when votes arrive together.
  perform 1 from public.conclaves c where c.id = conclave and c.closes_at > now() for update;
  if not found then raise exception 'conclave closed' using errcode = '55000'; end if;
  if (select count(*) from public.conclave_votes v where v.conclave_id = conclave and v.voter <> voter_id) >= 50 then
    raise exception 'too many votes' using errcode = '54000';
  end if;
  insert into public.conclave_votes (conclave_id, voter, restaurant_id) values (conclave, voter_id, choice)
    on conflict (conclave_id, voter) do update set restaurant_id = excluded.restaurant_id;
end;
$$;

create function public.close_conclave(conclave uuid) returns void
language sql volatile security definer
set search_path = ''
as $$
  update public.conclaves c set closes_at = now()
  where c.id = conclave and c.creator_id = auth.uid() and c.closes_at > now();
$$;

revoke execute on function public.create_conclave, public.get_conclave, public.vote_conclave, public.close_conclave from public, anon, authenticated;
grant execute on function public.get_conclave, public.vote_conclave to anon, authenticated;
grant execute on function public.create_conclave, public.close_conclave to authenticated;
