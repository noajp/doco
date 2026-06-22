-- DoCo App: Private Account Post Privacy + Block Hardening (SECURITY)
-- Purpose: A private account's posts must only be visible to ACCEPTED followers, and a
--          post must be hidden whenever EITHER party has blocked the other.
--
-- Fixes (all applied live via cloud migrations; this records them in the repo history):
--   1. fix_private_posts_require_accepted_follow
--   2. posts_rls_drop_legacy_and_bidirectional_blocks
--   3. posts_rls_bidirectional_block_via_secdef
--
-- Security background:
--   * The old policy's private-account branch only checked that a follows row existed,
--     not status='accepted', so a *pending* follow request exposed all of a private
--     account's posts without the owner approving. -> require status='accepted'.
--   * Multiple PERMISSIVE SELECT policies are OR-ed, so the legacy
--     "Public posts are viewable by everyone" (from 001) is dropped explicitly to
--     prevent it bypassing these rules.
--   * The block check must be bidirectional (viewer blocked author OR author blocked
--     viewer). A plain subquery on user_blocks does NOT work for the "author blocked
--     viewer" case because user_blocks RLS only lets the blocker see the row — the
--     blocked viewer can't, so the policy missed it. Use a SECURITY DEFINER helper that
--     bypasses user_blocks RLS and returns only a boolean (block status is never exposed
--     to the user; it is only used inside the policy).
--
-- Verified (live REST): non-follower / pending / anonymous -> hidden; accepted follower
--   and owner -> visible; either-direction block -> hidden.

-- Bidirectional block check that bypasses user_blocks RLS (returns only a boolean).
CREATE OR REPLACE FUNCTION public.is_blocked_between(a uuid, b uuid)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
STABLE
SET search_path = public
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.user_blocks
    WHERE (blocker_id = a AND blocked_id = b)
       OR (blocker_id = b AND blocked_id = a)
  );
$function$;

-- Drop the legacy permissive policy (would OR-bypass the rules) and the current one.
DROP POLICY IF EXISTS "Public posts are viewable by everyone" ON public.posts;
DROP POLICY IF EXISTS "Posts are viewable based on privacy" ON public.posts;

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
            AND NOT public.is_blocked_between((SELECT auth.uid()), posts.user_id)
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
            AND NOT public.is_blocked_between((SELECT auth.uid()), posts.user_id)
        )
    )
    -- Expired posts are never visible
    AND (expires_at IS NULL OR expires_at > now())
);
