-- 013_trips.sql
--
-- Group trip maps: a trip has a date range and members; members attach
-- their own posts, and every member sees every attached post on the
-- trip's map. Attached posts stay visible to members after the 7-day
-- public window — the trip is the memory.
--
-- Rules:
--   * only members see a trip, its members and its posts
--   * the owner adds members, and only people they mutually follow
--     (joining by invite link comes with the link domain, ELE_DDC-002)
--   * a member attaches only their own, non-anonymous posts
--   * a member can leave; the owner can remove anyone but themselves;
--     leaving takes your attached posts out of the trip
--   * blocks still win: a member never sees a post from someone they
--     block or who blocks them
--
-- Applied to production as `trips`.

create table public.trips (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 60),
  starts_on date not null,
  ends_on date not null,
  created_at timestamptz not null default now(),
  check (ends_on >= starts_on and ends_on - starts_on <= 90)
);

create table public.trip_members (
  trip_id uuid not null references public.trips(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  added_by uuid default auth.uid() references auth.users(id) on delete set null,
  joined_at timestamptz not null default now(),
  primary key (trip_id, user_id)
);

create table public.trip_posts (
  trip_id uuid not null references public.trips(id) on delete cascade,
  post_id uuid not null references public.posts(id) on delete cascade,
  added_by uuid not null default auth.uid() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (trip_id, post_id)
);

create index trip_members_user on public.trip_members (user_id);
create index trip_posts_post on public.trip_posts (post_id);
create index trips_owner on public.trips (owner_id);

-- Helpers run as owner so policies don't recurse through each other's RLS
create or replace function private.is_trip_member(t uuid, u uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.trip_members where trip_id = t and user_id = u);
$$;

create or replace function private.is_trip_owner(t uuid, u uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.trips where id = t and owner_id = u);
$$;

create or replace function private.is_mutual_follow(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.follows where follower_id = a and following_id = b and status = 'accepted')
     and exists (select 1 from public.follows where follower_id = b and following_id = a and status = 'accepted');
$$;

-- Can `viewer` see post `p` because both are in a trip it is attached to?
create or replace function private.visible_via_trip(p uuid, viewer uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.trip_posts tp
    join public.trip_members tm on tm.trip_id = tp.trip_id and tm.user_id = viewer
    where tp.post_id = p
  );
$$;

revoke all on function private.is_trip_member(uuid, uuid), private.is_trip_owner(uuid, uuid),
  private.is_mutual_follow(uuid, uuid), private.visible_via_trip(uuid, uuid) from public, anon;
grant execute on function private.is_trip_member(uuid, uuid), private.is_trip_owner(uuid, uuid),
  private.is_mutual_follow(uuid, uuid), private.visible_via_trip(uuid, uuid) to authenticated;

-- The owner is always a member
create or replace function private.add_trip_owner_as_member()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.trip_members (trip_id, user_id, added_by) values (new.id, new.owner_id, new.owner_id);
  return new;
end $$;
create trigger trips_owner_is_member after insert on public.trips
  for each row execute function private.add_trip_owner_as_member();

-- Leaving takes your posts out of the trip
create or replace function private.remove_departed_member_posts()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  delete from public.trip_posts where trip_id = old.trip_id and added_by = old.user_id;
  return old;
end $$;
create trigger trip_members_departure after delete on public.trip_members
  for each row execute function private.remove_departed_member_posts();

alter table public.trips enable row level security;
alter table public.trip_members enable row level security;
alter table public.trip_posts enable row level security;

create policy "Members see their trips" on public.trips for select to authenticated
  using (owner_id = (select auth.uid()) or private.is_trip_member(id, (select auth.uid())));
create policy "Users create their own trips" on public.trips for insert to authenticated
  with check (owner_id = (select auth.uid()));
create policy "Owners edit their trips" on public.trips for update to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy "Owners delete their trips" on public.trips for delete to authenticated
  using (owner_id = (select auth.uid()));

create policy "Members see fellow members" on public.trip_members for select to authenticated
  using (private.is_trip_member(trip_id, (select auth.uid())));
create policy "Owners add mutual follows" on public.trip_members for insert to authenticated
  with check (
    private.is_trip_owner(trip_id, (select auth.uid()))
    and private.is_mutual_follow((select auth.uid()), user_id)
    and not private.is_blocked_between((select auth.uid()), user_id)
  );
create policy "Members leave, owners remove others" on public.trip_members for delete to authenticated
  using (
    user_id = (select auth.uid()) and not private.is_trip_owner(trip_id, user_id)
    or private.is_trip_owner(trip_id, (select auth.uid())) and user_id <> (select auth.uid())
  );

create policy "Members see attached posts" on public.trip_posts for select to authenticated
  using (private.is_trip_member(trip_id, (select auth.uid())));
create policy "Members attach their own posts" on public.trip_posts for insert to authenticated
  with check (
    added_by = (select auth.uid())
    and private.is_trip_member(trip_id, (select auth.uid()))
    and exists (select 1 from public.posts p where p.id = post_id and p.user_id = (select auth.uid()) and p.is_anonymous is not true)
  );
create policy "Members detach their posts, owners any" on public.trip_posts for delete to authenticated
  using (added_by = (select auth.uid()) or private.is_trip_owner(trip_id, (select auth.uid())));

revoke all on public.trips, public.trip_members, public.trip_posts from anon;
revoke update on public.trip_members, public.trip_posts from authenticated;

-- posts: members of a trip see its attached posts, regardless of expiry,
-- never anonymous ones, never across a block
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
  or (
    is_anonymous is not true
    and not private.is_blocked_between((select auth.uid()), user_id)
    and private.visible_via_trip(id, (select auth.uid()))
  )
);

-- posts_feed runs as its owner: add the same trip branch to its WHERE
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
  )
  or (
    p.is_anonymous is not true
    and not private.is_blocked_between((select auth.uid()), p.user_id)
    and private.visible_via_trip(p.id, (select auth.uid()))
  );

-- create or replace view can reset options; keep it owner-rights and a barrier
alter view public.posts_feed set (security_invoker = false, security_barrier = true);
revoke insert, update, delete, truncate, references, trigger on public.posts_feed from anon, authenticated;
revoke select on public.posts_feed from anon;
