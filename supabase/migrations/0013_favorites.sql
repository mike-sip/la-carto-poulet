-- Restaurants a user saved. Private: nobody else sees them, not even as a count.
create table public.favorites (
  user_id uuid not null references public.profiles on delete cascade,  -- deleting an account removes them
  restaurant_id bigint not null references public.restaurants on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, restaurant_id)
);
-- The primary key covers user_id; this one keeps restaurant deletes (re-imports) fast.
create index favorites_restaurant_id_idx on public.favorites (restaurant_id);

alter table public.favorites enable row level security;
revoke all on public.favorites from anon, authenticated;
grant select, insert (user_id, restaurant_id), delete on public.favorites to authenticated;

create policy "users read their favorites" on public.favorites for select to authenticated
  using ((select auth.uid()) = user_id);
create policy "users add their favorites" on public.favorites for insert to authenticated
  with check ((select auth.uid()) = user_id);
create policy "users remove their favorites" on public.favorites for delete to authenticated
  using ((select auth.uid()) = user_id);

-- The "Mes favoris" list, newest first, with what the app needs to open the restaurant on the map.
-- RLS on favorites keeps it to my own rows.
create view public.my_favorites with (security_invoker = true) as
  select r.id, r.name, r.kind, r.address, r.city,
         extensions.st_y(r.location::extensions.geometry) as lat,
         extensions.st_x(r.location::extensions.geometry) as lng,
         f.created_at
  from public.favorites f join public.restaurants r on r.id = f.restaurant_id;
revoke all on public.my_favorites from anon, authenticated;
grant select on public.my_favorites to authenticated;
