-- Apple refresh tokens of Sign in with Apple users, kept only so account deletion can revoke them
-- (App Review 5.1.1(v)). Written and read by the `apple-token` edge function with the service role;
-- RLS with no policy keeps them away from the app's anon and authenticated keys.
create table public.apple_tokens (
  user_id uuid primary key references auth.users on delete cascade,
  refresh_token text not null,
  created_at timestamptz not null default now()
);
alter table public.apple_tokens enable row level security;
revoke all on public.apple_tokens from anon, authenticated;
