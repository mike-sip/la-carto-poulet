-- "Mon carnet": the restaurants I rated, newest first in the app. My ratings only, even hidden ones.
create view public.my_tastings with (security_invoker = true) as
  select r.id, r.name, r.kind, r.address, r.city,
         extensions.st_y(r.location::extensions.geometry) as lat,
         extensions.st_x(r.location::extensions.geometry) as lng,
         t.stars, t.created_at
  from public.ratings t join public.restaurants r on r.id = t.restaurant_id
  where t.user_id = (select auth.uid());
revoke all on public.my_tastings from anon, authenticated;
grant select on public.my_tastings to authenticated;

-- Who rated the most restaurants in a city: the top 10, plus me wherever I stand.
-- Built on rating_list, so hidden ratings and people I blocked don't count.
-- shortcut: cities are matched by name, so Saint-Denis (93) and Saint-Denis (La Réunion) share a ranking; store the
-- geocoder's city code if that starts to matter.
create function public.city_ranking(p_city text)
returns table (place int, nickname text, tastings int, is_me boolean)
language sql stable
set search_path = ''
as $$
  with ranked as (
    select rank() over (order by count(*) desc)::int as place,
           row_number() over (order by count(*) desc, l.nickname) as line,
           l.nickname, count(*)::int as tastings, l.is_mine
    from public.rating_list l join public.restaurants r on r.id = l.restaurant_id
    where r.city = p_city
    group by l.nickname, l.is_mine
  )
  select ranked.place, ranked.nickname, ranked.tastings, ranked.is_mine
  from ranked where line <= 10 or is_mine order by line;
$$;
revoke execute on function public.city_ranking from public, anon;
grant execute on function public.city_ranking to authenticated;
