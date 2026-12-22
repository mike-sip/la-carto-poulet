-- Practical information from OpenStreetMap, written by the import script only.
alter table public.restaurants
  -- Weekly [start, end] pairs in minutes since Monday 00:00, in the place's own time zone. Null when unknown.
  add column open_hours jsonb check (jsonb_typeof(open_hours) = 'array'),
  add column timezone text not null default 'Europe/Paris',
  add column phone text,
  add column website text check (website ~ '^https?://'),
  add column takeaway boolean,
  add column halal text check (halal in ('yes', 'only'));

-- One restaurant with everything its sheet shows; also opens shared links.
create view public.restaurant_info with (security_invoker = true) as
  select r.id, r.name, r.kind, r.address, r.city,
         extensions.st_y(r.location::extensions.geometry) as lat,
         extensions.st_x(r.location::extensions.geometry) as lng,
         s.avg_stars, r.open_hours, r.timezone, r.phone, r.website, r.takeaway, r.halal
  from public.restaurants r left join public.restaurant_stats s on s.restaurant_id = r.id;
revoke all on public.restaurant_info from anon, authenticated;
grant select on public.restaurant_info to anon, authenticated;

-- Same as 0010 plus the hours, for the "Ouvert" filter and the list. The return type changes, so drop and recreate.
drop function public.restaurants_in_bbox;

create function public.restaurants_in_bbox(min_lat double precision, min_lng double precision,
                                           max_lat double precision, max_lng double precision)
returns table (id bigint, name text, kind text, address text, city text,
               lat double precision, lng double precision, avg_stars double precision,
               open_hours jsonb, timezone text)
language sql stable
set search_path = ''
as $$
  select r.id, r.name, r.kind, r.address, r.city,
         extensions.st_y(r.location::extensions.geometry), extensions.st_x(r.location::extensions.geometry),
         s.avg_stars, r.open_hours, r.timezone
  from public.restaurants r
  left join public.restaurant_stats s on s.restaurant_id = r.id
  where r.location operator(extensions.&&) extensions.st_makeenvelope(min_lng, min_lat, max_lng, max_lat, 4326)::extensions.geography
  order by r.location operator(extensions.<->)
           extensions.st_setsrid(extensions.st_makepoint((min_lng + max_lng) / 2, (min_lat + max_lat) / 2), 4326)::extensions.geography
  limit 500;
$$;

grant execute on function public.restaurants_in_bbox to anon, authenticated;
