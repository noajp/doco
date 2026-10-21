-- 014_trips_scoped_feed.sql
--
-- Review follow-ups to 013 (applied to production as `trips_scoped_feed`;
-- no trips existed yet, so nothing was exposed):
--
-- 1. 013 added a trip branch to the posts policy and the posts_feed view.
--    That leaked trip posts into non-trip contexts — a member opening
--    another member's profile, or a notification, saw expired trip posts,
--    and a private account's trip posts reached a non-follower's map.
--    The branch is removed; trip posts are read only through trip_feed(),
--    scoped to one trip the caller belongs to.
-- 2. Turning an attached post anonymous takes it off every trip, so
--    trip_posts.added_by can't reveal who wrote an anonymous post.
-- 3. Blocks between members hide the other's membership and attachments.
-- 4. create_trip() makes a trip and its members in one transaction.

-- 1. posts / posts_feed back to their pre-013 definitions
alter policy "Posts are viewable based on privacy" on public.posts
using (
  (user_id = (select auth.uid()))
  or (
    (
      (
        exists (select 1 from public.profiles where profiles.id = posts.user_id and profiles.is_private = false)
        and is_public = true
        and not private.is_blocked_between((select auth.uid()), user_id)
      )
      or (
        exists (select 1 from public.profiles where profiles.id = posts.user_id and profiles.is_private = true)
        and is_public = true
        and exists (select 1 from public.follows where follows.follower_id = (select auth.uid()) and follows.following_id = posts.user_id and follows.status = 'accepted')
        and not private.is_blocked_between((select auth.uid()), user_id)
      )
    )
    and (expires_at is null or expires_at > now())
    and is_anonymous is not true
  )
);

create or replace view public.posts_feed as
select p.id,
       case when p.is_anonymous then '00000000-0000-0000-0000-000000000000'::uuid else p.user_id end as user_id,
       p.content, p.image_url, p.location_name, p.latitude, p.longitude, p.is_public, p.is_anonymous, p.created_at, p.expires_at,
       case when p.is_anonymous then null::text else pr.display_name end as display_name,
       case when p.is_anonymous then null::text else pr.avatar_url end as avatar_url,
       case when p.is_anonymous then null::text else pr.userid end as userid,
       case when p.is_anonymous then null::boolean else pr.is_private end as is_private
from public.posts p
join public.profiles pr on pr.id = p.user_id
where p.user_id = (select auth.uid())
  or (
    p.is_public = true
    and (p.expires_at is null or p.expires_at > now())
    and not private.is_blocked_between((select auth.uid()), p.user_id)
    and (pr.is_private = false
      or (pr.is_private = true and exists (select 1 from public.follows f where f.follower_id = (select auth.uid()) and f.following_id = p.user_id and f.status = 'accepted')))
  );
alter view public.posts_feed set (security_invoker = false, security_barrier = true);
revoke insert, update, delete, truncate, references, trigger on public.posts_feed from anon, authenticated;
revoke select on public.posts_feed from anon;

drop function private.visible_via_trip(uuid, uuid);

-- Trip posts for one trip, for members only; anonymous and blocked authors excluded
create or replace function public.trip_feed(p_trip uuid)
returns table (
  id uuid, user_id uuid, content text, image_url text, location_name text,
  latitude double precision, longitude double precision,
  created_at timestamptz, expires_at timestamptz,
  display_name text, avatar_url text, userid text
)
language sql stable security definer set search_path = public as $$
  select p.id, p.user_id, p.content, p.image_url, p.location_name, p.latitude, p.longitude,
         p.created_at, p.expires_at, pr.display_name, pr.avatar_url, pr.userid
  from public.trip_posts tp
  join public.posts p on p.id = tp.post_id
  join public.profiles pr on pr.id = p.user_id
  where tp.trip_id = p_trip
    and private.is_trip_member(p_trip, auth.uid())
    and p.is_anonymous is not true
    and not private.is_blocked_between(auth.uid(), p.user_id)
  order by p.created_at;
$$;
revoke all on function public.trip_feed(uuid) from public, anon;
grant execute on function public.trip_feed(uuid) to authenticated;

-- 2. Going anonymous takes a post off every trip
create or replace function private.detach_post_going_anonymous()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.is_anonymous is true and old.is_anonymous is not true then
    delete from public.trip_posts where post_id = new.id;
  end if;
  return new;
end $$;
create trigger posts_anonymous_leaves_trips after update of is_anonymous on public.posts
  for each row execute function private.detach_post_going_anonymous();

-- 3. Blocks hide the other member's row and attachments
alter policy "Members see fellow members" on public.trip_members
  using (
    user_id = (select auth.uid())
    or (private.is_trip_member(trip_id, (select auth.uid()))
        and not private.is_blocked_between((select auth.uid()), user_id))
  );
alter policy "Members see attached posts" on public.trip_posts
  using (
    private.is_trip_member(trip_id, (select auth.uid()))
    and (added_by = (select auth.uid()) or not private.is_blocked_between((select auth.uid()), added_by))
  );

-- 4. Atomic create: the trip and its members, or nothing
create or replace function public.create_trip(p_name text, p_starts_on date, p_ends_on date, p_member_ids uuid[])
returns uuid language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  t uuid;
  m uuid;
begin
  if me is null then raise exception 'not signed in' using errcode = '42501'; end if;
  insert into public.trips (owner_id, name, starts_on, ends_on)
    values (me, btrim(p_name), p_starts_on, p_ends_on) returning id into t;
  foreach m in array coalesce(p_member_ids, '{}') loop
    if m = me then continue; end if;
    if not private.is_mutual_follow(me, m) or private.is_blocked_between(me, m) then
      raise exception 'can only add people you follow each other with' using errcode = '42501';
    end if;
    insert into public.trip_members (trip_id, user_id, added_by) values (t, m, me) on conflict do nothing;
  end loop;
  return t;
end $$;
revoke all on function public.create_trip(text, date, date, uuid[]) from public, anon;
grant execute on function public.create_trip(text, date, date, uuid[]) to authenticated;

revoke truncate, references, trigger on public.trips, public.trip_members, public.trip_posts from authenticated;
