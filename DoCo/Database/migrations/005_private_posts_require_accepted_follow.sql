-- DoCo App: Private Account Post Privacy + Block Hardening (SECURITY)
-- Purpose: A private account's posts must only be visible to ACCEPTED followers, and a
--          post must be hidden whenever EITHER party has blocked the other.
--
-- Fixes (all applied live via cloud migrations; this records them in the repo history):
--   1. fix_private_posts_require_accepted_follow
--   2. posts_rls_drop_legacy_and_bidirectional_blocks
--   3. posts_rls_bidirectional_block_via_secdef
--   4. harden_secdef_functions_rpc_exposure
--
-- Security background:
--   * The old policy's private-account branch only checked that a follows row existed,
--     not status='accepted', so a *pending* follow request exposed all of a private
--     account's posts without the owner approving. -> require status='accepted'.
--   * Multiple PERMISSIVE SELECT policies are OR-ed, so the legacy
--     "Public posts are viewable by everyone" (from 001) is dropped explicitly.
--   * The block check must be bidirectional (viewer blocked author OR author blocked
--     viewer). A plain subquery on user_blocks does NOT work for "author blocked viewer"
--     because user_blocks RLS only lets the blocker read the row. A SECURITY DEFINER
--     helper bypasses user_blocks RLS and returns only a boolean.
--   * That helper must not be reachable as a /rest/v1/rpc endpoint (it would let anyone
--     probe block status). It lives in the non-API-exposed `private` schema (PostgREST
--     only exposes `public`), so there is no RPC endpoint, while the policy can still
--     call it by qualified name.
--
-- Verified (live REST): non-follower / pending / anonymous -> hidden; accepted follower
--   and owner -> visible; either-direction block -> hidden; rpc/is_blocked_between -> 404.

-- Bidirectional block check, in a non-exposed schema so it has no RPC endpoint.
CREATE SCHEMA IF NOT EXISTS private;

CREATE OR REPLACE FUNCTION private.is_blocked_between(a uuid, b uuid)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER          -- bypass user_blocks RLS so the "author blocked viewer" row is visible
STABLE
SET search_path = public
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.user_blocks
    WHERE (blocker_id = a AND blocked_id = b)
       OR (blocker_id = b AND blocked_id = a)
  );
$function$;

REVOKE ALL ON FUNCTION private.is_blocked_between(uuid, uuid) FROM PUBLIC;
-- Grant to BOTH API roles: any role that evaluates the posts SELECT policy must be able
-- to call the helper. anon currently has no SELECT grant on posts (so it's blocked at the
-- table-GRANT layer before RLS runs), but granting here future-proofs logged-out browsing
-- and keeps the policy consistent. The `private` schema is not exposed by PostgREST, so
-- this is never reachable via /rest/v1/rpc.
GRANT USAGE ON SCHEMA private TO authenticated, anon;
GRANT EXECUTE ON FUNCTION private.is_blocked_between(uuid, uuid) TO authenticated, anon;

-- Drop the legacy permissive policy (would OR-bypass the rules), the current policy, and
-- any earlier public-schema copy of the helper.
DROP POLICY IF EXISTS "Public posts are viewable by everyone" ON public.posts;
DROP POLICY IF EXISTS "Posts are viewable based on privacy" ON public.posts;
DROP FUNCTION IF EXISTS public.is_blocked_between(uuid, uuid);

CREATE POLICY "Posts are viewable based on privacy" ON public.posts
FOR SELECT
USING (
    (
        -- Always see your own posts
        (user_id = (SELECT auth.uid()))

        -- Public account: public, non-expired posts, unless either party blocked the other
        OR (
            EXISTS (
                SELECT 1 FROM public.profiles
                WHERE profiles.id = posts.user_id AND profiles.is_private = false
            )
            AND is_public = true
            AND NOT private.is_blocked_between((SELECT auth.uid()), posts.user_id)
        )

        -- Private account: only ACCEPTED followers, unless either party blocked the other
        OR (
            EXISTS (
                SELECT 1 FROM public.profiles
                WHERE profiles.id = posts.user_id AND profiles.is_private = true
            )
            AND is_public = true
            AND EXISTS (
                SELECT 1 FROM public.follows
                WHERE follows.follower_id = (SELECT auth.uid())
                  AND follows.following_id = posts.user_id
                  AND follows.status = 'accepted'   -- FIX: previously absent; 'pending' could view
            )
            AND NOT private.is_blocked_between((SELECT auth.uid()), posts.user_id)
        )
    )
    -- Expired posts are never visible
    AND (expires_at IS NULL OR expires_at > now())
);
