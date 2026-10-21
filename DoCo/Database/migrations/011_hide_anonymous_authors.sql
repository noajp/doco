-- 011_hide_anonymous_authors.sql
--
-- Anonymous posts hid their author only on the client path: posts_feed
-- masks user_id, but the posts SELECT policy let anyone read another
-- user's anonymous row from `posts` directly — user_id included — and the
-- app did exactly that when opening someone's profile.
--
-- After this change:
--   * posts: a non-author never gets another user's anonymous row
--   * posts_feed: runs as its owner, so it can still return anonymous
--     posts (author masked) for the map; the visibility rules the posts
--     policy enforced are written into the view's WHERE instead
--   * post_engagement_counts: reads posts_feed, so anonymous posts keep
--     their like/comment counts
--   * posts_feed is read-only for clients, and still unreadable when signed out
--
-- Applied to production as `hide_anonymous_authors`.

-- 1. posts: non-authors no longer see anonymous rows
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
    and is_anonymous is not true
  )
);

-- 2. posts_feed: owner-rights view with the visibility rules inline.
--    Same columns and masking as before; only the WHERE is new.
create or replace view public.posts_feed as
select p.id,
       case when p.is_anonymous then '00000000-0000-0000-0000-000000000000'::uuid else p.user_id end as user_id,
       p.content,
       p.image_url,
       p.location_name,
       p.latitude,
       p.longitude,
       p.is_public,
       p.is_anonymous,
       p.created_at,
       p.expires_at,
       case when p.is_anonymous then null::text else pr.display_name end as display_name,
       case when p.is_anonymous then null::text else pr.avatar_url end as avatar_url,
       case when p.is_anonymous then null::text else pr.userid end as userid,
       case when p.is_anonymous then null::boolean else pr.is_private end as is_private
from public.posts p
join public.profiles pr on pr.id = p.user_id
where
  -- the author sees everything of their own
  p.user_id = (select auth.uid())
  or (
    p.is_public = true
    and (p.expires_at is null or p.expires_at > now())
    and not private.is_blocked_between((select auth.uid()), p.user_id)
    and (
      pr.is_private = false
      or (
        pr.is_private = true
        and exists (
          select 1 from public.follows f
          where f.follower_id = (select auth.uid())
            and f.following_id = p.user_id
            and f.status = 'accepted'
        )
      )
    )
  );

alter view public.posts_feed set (security_invoker = false);
-- The view now runs as its owner (RLS bypassed), so make sure caller-supplied
-- filters cannot be evaluated before the visibility WHERE
alter view public.posts_feed set (security_barrier = true);
revoke insert, update, delete, truncate, references, trigger on public.posts_feed from anon, authenticated;
-- Signed-out clients could not read posts_feed before (anon has no SELECT on
-- profiles, which the invoker view needed). Keep it that way now that the
-- view runs as its owner.
revoke select on public.posts_feed from anon;

-- 3. counts through the view so anonymous posts are still counted
create or replace function public.post_engagement_counts(post_ids uuid[])
returns table(post_id uuid, like_count bigint, comment_count bigint)
language sql
stable
set search_path to 'public'
as $function$
    select p.id,
           (select count(*) from public.likes    l where l.post_id = p.id),
           (select count(*) from public.comments c where c.post_id = p.id)
    from public.posts_feed p where p.id = any(post_ids);
$function$;
