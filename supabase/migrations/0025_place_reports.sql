-- "Une info est fausse ?" on a restaurant. The admin fixes the good ones in OpenStreetMap; the monthly import picks them up.
create table public.place_reports (
  restaurant_id bigint not null references public.restaurants on delete cascade,
  user_id uuid not null references public.profiles on delete cascade,
  reason text not null check (reason in ('closed', 'hours', 'address', 'contact', 'no_chicken')),
  created_at timestamptz not null default now(),
  primary key (restaurant_id, user_id, reason)
);
create index place_reports_user_id_idx on public.place_reports (user_id);

-- Write-only for users, like suggestions: only the admin reads them, in the dashboard.
alter table public.place_reports enable row level security;
revoke all on public.place_reports from anon, authenticated;
grant insert (restaurant_id, user_id, reason) on public.place_reports to authenticated;
create policy "users report places in their own name" on public.place_reports for insert to authenticated
  with check ((select auth.uid()) = user_id);
