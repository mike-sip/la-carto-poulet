-- Index the foreign keys to profiles: deleting an account cascades through these tables,
-- and "my ratings" / "my suggestions" filter on them. Flagged by the Supabase performance advisor.
create index ratings_user_id_idx on public.ratings (user_id);
create index reports_reporter_id_idx on public.reports (reporter_id);
create index blocks_blocked_id_idx on public.blocks (blocked_id);
create index suggestions_user_id_idx on public.suggestions (user_id);
