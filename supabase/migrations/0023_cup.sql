-- La Coupe de France du poulet: 8 cities a month, knocked out by votes from the app or docs/coupe.html, without an account.
-- Quarter-finals from the 1st, semi-finals from the 8th, final from the 15th, champion from the 22nd (Paris time).
-- Nothing runs on a schedule: the first visit of a month draws its cities, and winners are counted from the votes.
create table public.cup_teams (
  month date not null,
  seed smallint not null check (seed between 1 and 8),  -- 1 has the most restaurants
  city text not null,
  primary key (month, seed)
);

create table public.cup_votes (
  month date not null,
  round smallint not null,
  match smallint not null,
  voter uuid not null,  -- random, made by the voter's phone or browser
  seed smallint not null,
  primary key (month, round, match, voter),
  foreign key (month, seed) references public.cup_teams (month, seed) on delete cascade
);
create index cup_votes_team_idx on public.cup_votes (month, seed);

alter table public.cup_teams enable row level security;
alter table public.cup_votes enable row level security;
revoke all on public.cup_teams, public.cup_votes from anon, authenticated;

-- The seed playing on one side (1 or 2) of a match.
create function public.cup_side(p_month date, p_round int, p_match int, p_side int) returns int
language plpgsql stable
set search_path = ''
as $$
declare
  from_match int; a int; b int; votes_a int; votes_b int;
begin
  if p_round = 1 then return case p_side when 1 then p_match else 9 - p_match end; end if;
  -- Semi-finals: 1 meets 4, 2 meets 3. Final: 1 meets 2.
  from_match := case when p_side = 1 then p_match when p_round = 2 then 5 - p_match else 2 end;
  a := public.cup_side(p_month, p_round - 1, from_match, 1);
  b := public.cup_side(p_month, p_round - 1, from_match, 2);
  select count(*) filter (where v.seed = a), count(*) filter (where v.seed = b) into votes_a, votes_b
    from public.cup_votes v where v.month = p_month and v.round = p_round - 1 and v.match = from_match;
  return case when votes_b > votes_a or (votes_a = votes_b and b < a) then b else a end;  -- a tie goes to the better seed
end;
$$;

create function public.cup_round(p_now timestamptz) returns int
language sql immutable
set search_path = ''
as $$ select least(((extract(day from p_now at time zone 'Europe/Paris')::int - 1) / 7) + 1, 4) $$;

-- Null while the database knows fewer than 8 cities.
create function public.cup_at(p_now timestamptz) returns jsonb
language plpgsql volatile
set search_path = ''
as $$
declare
  this_month date := date_trunc('month', p_now at time zone 'Europe/Paris')::date;
  this_round int := public.cup_round(p_now);
begin
  if not exists (select 1 from public.cup_teams t where t.month = this_month) then
    perform pg_advisory_xact_lock(23);  -- two first visitors would draw twice
    delete from public.cup_teams t where t.month < this_month - interval '2 months';
    insert into public.cup_teams (month, seed, city)
      select this_month, row_number() over (order by drawn.places desc, drawn.city), drawn.city
      from (select big.city, big.places
            from (select r.city, count(*) as places from public.restaurants r where r.city is not null
                  group by r.city order by places desc, r.city limit 16) big
            order by md5(big.city || this_month::text) limit 8) drawn
      where (select count(distinct r.city) from public.restaurants r) >= 8
      on conflict do nothing;
  end if;
  if not exists (select 1 from public.cup_teams t where t.month = this_month) then return null; end if;
  return jsonb_build_object(
    'month', this_month,
    'round', this_round,
    'ends_at', (case when this_round = 4 then this_month + interval '1 month' else this_month + this_round * interval '7 days' end)
               at time zone 'Europe/Paris',
    'matches', (
      select jsonb_agg(jsonb_build_object('round', g.round, 'match', g.match, 'teams', (
               select jsonb_agg(jsonb_build_object('seed', t.seed, 'city', t.city, 'votes',
                        (select count(*) from public.cup_votes v where v.month = this_month and v.round = g.round
                                                                   and v.match = g.match and v.seed = t.seed)) order by side)
               from generate_series(1, 2) side
               join public.cup_teams t on t.month = this_month and t.seed = public.cup_side(this_month, g.round, g.match, side)))
             order by g.round, g.match)
      from (select r as round, m as match from generate_series(1, least(this_round, 3)) r, generate_series(1, 8 >> r) m) g));
end;
$$;

create function public.cup_vote_at(p_now timestamptz, p_match int, p_voter uuid, p_seed int) returns void
language plpgsql volatile
set search_path = ''
as $$
declare
  this_month date := date_trunc('month', p_now at time zone 'Europe/Paris')::date;
  this_round int := public.cup_round(p_now);
begin
  if this_round = 4 then raise exception 'cup over' using errcode = '55000'; end if;
  if p_match not between 1 and (8 >> this_round) or p_seed not in
     (public.cup_side(this_month, this_round, p_match, 1), public.cup_side(this_month, this_round, p_match, 2)) then
    raise exception 'not in this match' using errcode = '22023';
  end if;
  -- The link is public and voters are anonymous: the limit only keeps a script from filling the free database.
  perform pg_advisory_xact_lock(23, p_match);
  if (select count(*) from public.cup_votes v where v.month = this_month and v.round = this_round and v.match = p_match
                                               and v.voter <> p_voter) >= 5000 then
    raise exception 'too many votes' using errcode = '54000';
  end if;
  insert into public.cup_votes (month, round, match, voter, seed) values (this_month, this_round, p_match, p_voter, p_seed)
    on conflict (month, round, match, voter) do update set seed = excluded.seed;
end;
$$;

create function public.get_cup() returns jsonb
language sql volatile security definer
set search_path = ''
as $$ select public.cup_at(now()) $$;

create function public.vote_cup(p_match int, p_voter uuid, p_seed int) returns void
language sql volatile security definer
set search_path = ''
as $$ select public.cup_vote_at(now(), p_match, p_voter, p_seed) $$;

revoke execute on function public.cup_side, public.cup_round, public.cup_at, public.cup_vote_at, public.get_cup, public.vote_cup
  from public, anon, authenticated;
grant execute on function public.get_cup, public.vote_cup to anon, authenticated;
