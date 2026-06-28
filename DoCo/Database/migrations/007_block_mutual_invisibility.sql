-- DoCo App: Mutual (bidirectional) block invisibility (SECURITY / UGC)
-- Purpose: Upgrade 006's asymmetric profile hiding to fully mutual, server-enforced
--          invisibility so blocking never relies on a client-side filter.
--
-- Applied live; recorded here for repo history.
--
-- Background:
--   006 hid a profile only from viewers its owner had blocked (asymmetric). That fixed the
--   safety-critical direction (blocked user cannot reach the blocker) server-side, but the
--   reverse (blocker not seeing the blocked user in search) still relied on the client-side
--   blockedUserIds filter — the same client-only enforcement we want to avoid. This makes it
--   symmetric and server-enforced in both directions.
--
-- Trade-off handled:
--   A bidirectional profiles SELECT policy also hides the blocked user FROM the blocker, which
--   would break the block-management list (it reads `profiles` directly). A SECURITY DEFINER
--   RPC returns only the caller's own blocked users' profiles, bypassing the policy, so the
--   list keeps working. Client: SupabaseBlockStore.fetchProfiles now calls this RPC.
--
-- Verified (live, authenticated role simulated): blocker sees blocked profile -> 0 (was 1);
--   get_blocked_profiles() returns the blocked user -> 1; own profile -> 1.

-- Dependency: `private` schema + private.is_blocked_between(uuid, uuid) come from migration
-- 005 (and 006). Idempotent guard so this file is safe to run standalone.
CREATE SCHEMA IF NOT EXISTS private;

-- profiles SELECT: hidden if EITHER party blocked the other (bidirectional).
DROP POLICY IF EXISTS "Profiles viewable unless owner blocked viewer" ON public.profiles;
CREATE POLICY "Profiles viewable unless blocked either way" ON public.profiles
FOR SELECT
USING (
  NOT private.is_blocked_between((SELECT auth.uid()), id)
);

-- Block-management list: return the current user's blocked users' basic profile info,
-- bypassing the profiles RLS. Safe — only rows where the caller is the blocker.
CREATE OR REPLACE FUNCTION public.get_blocked_profiles()
RETURNS TABLE (blocked_id uuid, display_name text, avatar_url text)
LANGUAGE sql
SECURITY DEFINER
STABLE
SET search_path = public
AS $function$
  SELECT ub.blocked_id, p.display_name, p.avatar_url
  FROM public.user_blocks ub
  LEFT JOIN public.profiles p ON p.id = ub.blocked_id
  WHERE ub.blocker_id = (SELECT auth.uid())
$function$;

-- anon retains a default EXECUTE on public functions in Supabase, so revoke it explicitly
-- (anon has no auth.uid() and would get zero rows anyway). authenticated keeps EXECUTE.
-- NOTE: the linter's "authenticated can execute a SECURITY DEFINER function" WARN is
-- intentional and safe here — the body filters `WHERE blocker_id = auth.uid()`, so a caller
-- can only ever read their OWN blocked users' profiles.
REVOKE ALL ON FUNCTION public.get_blocked_profiles() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_blocked_profiles() TO authenticated;

-- has_blocked() was only used by 006's asymmetric policy, now replaced. Remove it.
DROP FUNCTION IF EXISTS private.has_blocked(uuid, uuid);
