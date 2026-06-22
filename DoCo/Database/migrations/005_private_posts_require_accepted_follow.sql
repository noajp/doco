-- DoCo App: Private Account Post Privacy Fix (SECURITY)
-- Purpose: A private account's posts must only be visible to ACCEPTED followers.
-- Security: The previous "Posts are viewable based on privacy" SELECT policy, for a
--           private poster, only checked that a follows row existed
--           (follower_id = viewer, following_id = poster) — it did NOT require
--           status = 'accepted'. As a result, anyone could read all of a private
--           account's posts simply by sending a follow REQUEST (status = 'pending'),
--           without the owner ever approving it. This defeats the private-account
--           feature. Replace the policy so the private-account branch requires an
--           ACCEPTED follow.
-- Note: DROP + CREATE (idempotent via IF EXISTS). The production DB already has this
--       via the cloud-applied migration `fix_private_posts_require_accepted_follow`.
-- Verified: non-follower / pending / anonymous -> hidden; accepted follower / owner -> visible.

DROP POLICY IF EXISTS "Posts are viewable based on privacy" ON public.posts;

CREATE POLICY "Posts are viewable based on privacy" ON public.posts
FOR SELECT
USING (
    (
        -- Always see your own posts
        (user_id = (SELECT auth.uid()))

        -- Public account: public, non-expired posts (unless you blocked the author)
        OR (
            EXISTS (
                SELECT 1 FROM public.profiles
                WHERE profiles.id = posts.user_id AND profiles.is_private = false
            )
            AND is_public = true
            AND NOT EXISTS (
                SELECT 1 FROM public.user_blocks
                WHERE user_blocks.blocker_id = (SELECT auth.uid())
                  AND user_blocks.blocked_id = posts.user_id
            )
        )

        -- Private account: only ACCEPTED followers may view (unless you blocked the author)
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
            AND NOT EXISTS (
                SELECT 1 FROM public.user_blocks
                WHERE user_blocks.blocker_id = (SELECT auth.uid())
                  AND user_blocks.blocked_id = posts.user_id
            )
        )
    )
    -- Expired posts are never visible
    AND (expires_at IS NULL OR expires_at > now())
);
