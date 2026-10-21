-- 010_owner_reads_own_expired_posts.sql
--
-- Posts leave the map after 7 days but stay on their author's own map
-- ("My Map") forever. The SELECT policy applied the expiry check to every
-- branch, including the author's own, so an author could not read their own
-- expired rows and their profile silently lost them after a week.
--
-- After this change:
--   * the author reads all of their own posts, expired or not
--   * everyone else still sees only unexpired posts, under the same
--     privacy / follow / block rules as before
--
-- Applied to production as `owner_reads_own_expired_posts`.

alter policy "Posts are viewable based on privacy" on public.posts
using (
  (user_id = (select auth.uid()))
  or (
    (
      (
        exists (
          select 1 from public.profiles
          where profiles.id = posts.user_id and profiles.is_private = false
        )
        and is_public = true
        and not private.is_blocked_between((select auth.uid()), user_id)
      )
      or (
        exists (
          select 1 from public.profiles
          where profiles.id = posts.user_id and profiles.is_private = true
        )
        and is_public = true
        and exists (
          select 1 from public.follows
          where follows.follower_id = (select auth.uid())
            and follows.following_id = posts.user_id
            and follows.status = 'accepted'
        )
        and not private.is_blocked_between((select auth.uid()), user_id)
      )
    )
    and (expires_at is null or expires_at > now())
  )
);
