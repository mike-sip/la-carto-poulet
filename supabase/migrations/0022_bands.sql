-- La Bande: friends who share a carnet. One band per user, joined with the code in a link.
-- The tables are closed to the API; the functions below are the only way in.
create table public.bands (
  id uuid primary key default gen_random_uuid(),
  name smallint not null check (name between 0 and 7),  -- an index in the app's own list: no free text to moderate
  code text not null unique default upper(substr(md5(gen_random_uuid()::text), 1, 10)),
  created_at timestamptz not null default now()
);

create table public.band_members (
  user_id uuid primary key references public.profiles (user_id) on delete cascade,
  band_id uuid not null references public.bands (id) on delete cascade,
  joined_at timestamptz not null default now()
);
create index band_members_band_idx on public.band_members (band_id);

alter table public.bands enable row level security;
alter table public.band_members enable row level security;
revoke all on public.bands, public.band_members from anon, authenticated;

create function public.create_band(p_name int) returns void
language plpgsql volatile security definer
set search_path = ''
as $$
declare new_id uuid;
begin
  if auth.uid() is null then raise exception 'sign in first' using errcode = '42501'; end if;
  -- Deleted accounts can leave a band without anyone.
  delete from public.bands b where not exists (select 1 from public.band_members m where m.band_id = b.id);
  insert into public.bands (name) values (p_name) returning id into new_id;
  insert into public.band_members (user_id, band_id) values (auth.uid(), new_id);  -- 23505 when already in one
end;
$$;

create function public.join_band(p_code text) returns void
language plpgsql volatile security definer
set search_path = ''
as $$
declare band uuid;
begin
  if auth.uid() is null then raise exception 'sign in first' using errcode = '42501'; end if;
  -- The lock keeps the 12-member limit true when friends join together.
  select b.id into band from public.bands b where b.code = upper(trim(p_code)) for update;
  if band is null then raise exception 'unknown code' using errcode = 'P0002'; end if;
  if (select count(*) from public.band_members m where m.band_id = band) >= 12 then
    raise exception 'band full' using errcode = '54000';
  end if;
  insert into public.band_members (user_id, band_id) values (auth.uid(), band);
end;
$$;

create function public.leave_band() returns void
language plpgsql volatile security definer
set search_path = ''
as $$
declare band uuid;
begin
  select b.id into band from public.bands b join public.band_members m on m.band_id = b.id
    where m.user_id = auth.uid() for update of b;
  delete from public.band_members m where m.user_id = auth.uid();
  delete from public.bands b where b.id = band and not exists (select 1 from public.band_members m where m.band_id = band);
end;
$$;

-- Null without a band. Hidden ratings and people I blocked are left out, as everywhere else.
create function public.my_band() returns jsonb
language sql stable security definer
set search_path = ''
as $$
  with mine as (
    select b.* from public.bands b join public.band_members m on m.band_id = b.id where m.user_id = auth.uid()
  ), people as (
    select m.user_id, p.nickname
    from public.band_members m join mine on mine.id = m.band_id join public.profiles p on p.user_id = m.user_id
    where not exists (select 1 from public.blocks k where k.blocker_id = auth.uid() and k.blocked_id = m.user_id)
  ), tasted as (
    select t.restaurant_id, t.stars, t.created_at, people.nickname
    from public.ratings t join people on people.user_id = t.user_id
    where not t.hidden
  ), places as (
    select r.id, r.name, r.kind, r.address, r.city,
           extensions.st_y(r.location::extensions.geometry) as lat, extensions.st_x(r.location::extensions.geometry) as lng,
           jsonb_agg(jsonb_build_object('nickname', tasted.nickname, 'stars', tasted.stars) order by tasted.nickname) as ratings,
           max(tasted.created_at) as latest
    from tasted join public.restaurants r on r.id = tasted.restaurant_id
    group by r.id order by latest desc limit 100
  )
  select jsonb_build_object(
    'name', mine.name,
    'code', mine.code,
    'members', (
      select jsonb_agg(jsonb_build_object(
               'nickname', people.nickname, 'is_me', people.user_id = auth.uid(),
               'total', (select count(*) from tasted where tasted.nickname = people.nickname),
               'month', (select count(*) from tasted where tasted.nickname = people.nickname
                         and tasted.created_at >= date_trunc('month', now(), 'Europe/Paris')))
             order by people.nickname)
      from people),
    'places', (select coalesce(jsonb_agg(to_jsonb(places) - 'latest' order by latest desc), '[]') from places))
  from mine;
$$;

revoke execute on function public.create_band, public.join_band, public.leave_band, public.my_band from public, anon, authenticated;
grant execute on function public.create_band, public.join_band, public.leave_band, public.my_band to authenticated;
