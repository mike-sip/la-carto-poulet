-- Same as 0018 plus the cuisine, for the world tour in the carnet. A new last column needs no drop.
create or replace view public.my_tastings with (security_invoker = true) as
  select r.id, r.name, r.kind, r.address, r.city,
         extensions.st_y(r.location::extensions.geometry) as lat,
         extensions.st_x(r.location::extensions.geometry) as lng,
         t.stars, t.created_at, r.cuisine
  from public.ratings t join public.restaurants r on r.id = t.restaurant_id
  where t.user_id = (select auth.uid());
