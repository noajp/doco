-- 012_app_events.sql
--
-- Minimal product analytics, kept in DoCo's own database (no third-party
-- SDK). Clients can only append their own events; nobody reads them back
-- through the API — the weekly numbers are pulled with SQL by the team
-- (DoCo/Database/queries/weekly_metrics.sql).
--
-- Events are tied to the account and deleted with it (on delete cascade).
-- props is small and must never hold location, text or other content.
--
-- Applied to production as `app_events`.

create table public.app_events (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null check (name in (
    'app_open', 'post_created', 'my_map_opened',
    'share_card_opened', 'share_tapped',
    'invite_link_opened', 'group_created', 'group_joined'
  )),
  props jsonb not null default '{}'::jsonb check (pg_column_size(props) < 1024),
  created_at timestamptz not null default now()
);

alter table public.app_events enable row level security;

create policy "Users record their own events" on public.app_events
  for insert to authenticated
  with check (user_id = (select auth.uid()));

revoke all on public.app_events from anon, authenticated;
-- Only name and props come from the client: user_id defaults to auth.uid()
-- and created_at to now(), so events can't be backdated or attributed to
-- someone else (applied to production as `app_events_column_insert_only`)
grant insert (name, props) on public.app_events to authenticated;

create index app_events_name_created on public.app_events (name, created_at);
create index app_events_user_created on public.app_events (user_id, created_at);
