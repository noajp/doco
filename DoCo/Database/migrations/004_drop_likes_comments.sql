-- ======================================================================
-- Migration: 004_drop_likes_comments
-- Purpose: Drop the unused `likes` and `comments` tables.
--
-- Rationale:
-- The like button (UI + service) was removed in commit 7c7fbbe,
-- and the comment feature traces were swept in commit 2e77bba.
-- Both tables still exist on the database with RLS enabled but zero rows.
-- Keeping them invites accidental writes from stale code (e.g., the
-- deleteAccount cleanup path in AuthManager) and confuses future readers.
--
-- Notes:
-- - Use CASCADE to drop any dependent foreign keys (e.g., notifications.post_id
--   may have been referenced via these tables in past schemas).
-- - The `notifications` table itself remains; only its FK rows to likes/comments
--   (if any) get cleaned up.
-- ======================================================================

BEGIN;

DROP TABLE IF EXISTS public.likes CASCADE;
DROP TABLE IF EXISTS public.comments CASCADE;

COMMIT;
