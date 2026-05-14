# Database Migrations — Source of Truth

**The authoritative migration history lives in Supabase, not in this folder.**

The `.sql` files here (`001`–`003`) are an early, partial snapshot from the
start of the project. They are **out of sync with the production database**
and must not be treated as the current schema. Known divergences include:

- `profiles` uses `userid` (not `username`), and has `home_country`,
  `header_image_url`, `is_private` columns not present in `001`.
- `posts` has `expires_at` and `is_anonymous`.
- `follows.status` defaults to `accepted` (not `pending`).
- Tables `notifications`, `reports`, `user_blocks`, `terms_acceptance`,
  `timezone_cache` exist in production but are absent here.

## Where the real migrations are

The production project (`kkznkqshpdzlhtuawasm`) tracks every migration in
Supabase's own migration history. Inspect or manage it with the Supabase
MCP tools / CLI:

```
mcp__supabase__list_migrations  project_id: kkznkqshpdzlhtuawasm
mcp__supabase__list_tables      project_id: kkznkqshpdzlhtuawasm  verbose: true
```

## Recent fixes applied directly to production

- `fix_handle_new_user_noop_profile_created_by_app` — `handle_new_user()`
  still INSERTed into a `username` column that had been renamed to `userid`,
  so it always failed (silently, inside an `EXCEPTION` handler) and never
  created a profile row. Profile rows are created explicitly by the app
  during the sign-up profile-setup step, so the trigger is now an explicit
  no-op.

## TODO

Reconcile this folder with the production schema (or remove it and rely on
the Supabase migration history exclusively) so the repo stops misrepresenting
the database.
