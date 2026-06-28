-- DoCo App: Enforce blocking for search & follow (SECURITY / UGC)
-- Purpose: A blocked user must not be able to reach the user who blocked them — they must
--          not find that user in search, open their profile, or follow them.
--
-- Applied live via cloud migration; recorded here for repo history.
--
-- Background / bug:
--   * follows INSERT only checked `follower_id = auth.uid()` (no block check), so a blocked
--     user could still follow the blocker.
--   * profiles SELECT was `USING (true)`, so a blocked user could still find the blocker in
--     search (searchUsers queries `profiles` through RLS) and open their profile.
--   * The client-side block filter is one-directional only: a blocked user cannot see who
--     blocked them (user_blocks RLS hides the row), so this must be enforced server-side.
--
-- Design:
--   * Profile hiding is ASYMMETRIC: hide a profile only from viewers its owner has blocked.
--     - blocked viewer  -> blocker's profile hidden (fixes search / profile / follow path)
--     - blocker         -> still sees the blocked user (block-management list keeps working;
--                          the blocker's own search already excludes them client-side)
--   * Follow ban is BIDIRECTIONAL: neither party can follow the other while a block exists.
--   * Both reuse SECURITY DEFINER helpers in the non-API-exposed `private` schema (no rpc
--     endpoint) so they can read user_blocks past its RLS.
--
-- Verified (live, authenticated role simulated):
--   blocked viewer sees blocker profile -> 0 rows; sees own profile -> 1; blocker sees
--   blocked user -> 1; blocked viewer INSERT follow -> RLS rejected; pre-existing
--   block-violating follow rows -> deleted.

-- Dependency: the `private` schema and private.is_blocked_between(uuid, uuid) — used in the
-- follows policy below — are created in the preceding migration
-- 005_private_posts_require_accepted_follow.sql. Migrations run in order, so they already
-- exist here; the idempotent guard below just keeps this file safe to run standalone.
CREATE SCHEMA IF NOT EXISTS private;

-- One-directional "does `blocker` block `blocked`?", bypassing user_blocks RLS.
CREATE OR REPLACE FUNCTION private.has_blocked(blocker uuid, blocked uuid)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
STABLE
SET search_path = public
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.user_blocks
    WHERE blocker_id = blocker AND blocked_id = blocked
  );
$function$;

REVOKE ALL ON FUNCTION private.has_blocked(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.has_blocked(uuid, uuid) TO authenticated, anon;

-- profiles SELECT: a profile is hidden from any viewer its owner has blocked.
-- (anon -> auth.uid() NULL -> has_blocked false -> visible, i.e. unchanged for logged-out.)
DROP POLICY IF EXISTS "Public profiles are viewable by everyone" ON public.profiles;
CREATE POLICY "Profiles viewable unless owner blocked viewer" ON public.profiles
FOR SELECT
USING (
  NOT private.has_blocked(profiles.id, (SELECT auth.uid()))
);

-- follows INSERT: cannot follow when EITHER party has blocked the other (bidirectional).
DROP POLICY IF EXISTS "Users can insert their own follows" ON public.follows;
CREATE POLICY "Users can insert their own follows" ON public.follows
FOR INSERT
WITH CHECK (
  follower_id = (SELECT auth.uid())
  AND NOT private.is_blocked_between((SELECT auth.uid()), following_id)
);

-- Remove any follow rows that violate a block (e.g. created before this fix).
DELETE FROM public.follows f
WHERE private.is_blocked_between(f.follower_id, f.following_id);
