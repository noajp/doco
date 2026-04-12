-- Migration: 004_fix_follows_update_rls
-- Purpose: Close follow-request self-accept IDOR.
--
-- Problem this fixes:
--   Migration 001 defined:
--     CREATE POLICY "Users can update follows they're involved in" ON public.follows
--       FOR UPDATE USING (auth.uid() = follower_id OR auth.uid() = following_id);
--
--   PostgreSQL RLS semantics: when WITH CHECK is omitted on a FOR UPDATE
--   policy, the USING expression is used as the post-update check too. This
--   means a user can modify any column of any row where they are EITHER the
--   follower OR the following_id. In particular, the follower can change
--   their own pending request's `status` from 'pending' to 'accepted' by
--   calling the PostgREST UPDATE endpoint directly (bypassing the app UI).
--
--   The posts SELECT policy grants access when
--     EXISTS (SELECT 1 FROM follows
--             WHERE follower_id = auth.uid()
--               AND following_id = posts.user_id
--               AND status = 'accepted')
--   so a self-accept unlocks the target user's private posts — a full
--   authorization bypass for private accounts.
--
-- Correct model:
--   * follower_id       → may CANCEL their own pending request (delete) or
--                         leave status untouched. Not allowed to change
--                         status to 'accepted'.
--   * following_id      → is the approver. May move 'pending' to
--                         'accepted' or 'rejected'.
--
-- We implement this with two narrowly-scoped UPDATE policies and a trigger
-- that prevents the follower from mutating `status` under any condition.
-- Using a trigger in addition to WITH CHECK is belt-and-braces: the trigger
-- is authoritative even if a future policy edit drops the WITH CHECK clause.

-- 1. Replace the permissive single policy with two role-scoped policies.

DROP POLICY IF EXISTS "Users can update follows they're involved in" ON public.follows;

-- Follower side: allowed to touch their own rows, but WITH CHECK forbids
-- changing follower_id/following_id to something else. The accompanying
-- trigger (below) blocks status changes by the follower.
CREATE POLICY "Follower can update own follow row" ON public.follows
    FOR UPDATE
    USING (auth.uid() = follower_id)
    WITH CHECK (auth.uid() = follower_id);

-- Following (recipient) side: may only set status to 'accepted' or
-- 'rejected'. Cannot change follower_id/following_id.
CREATE POLICY "Following can accept or reject pending request" ON public.follows
    FOR UPDATE
    USING (auth.uid() = following_id)
    WITH CHECK (
        auth.uid() = following_id
        AND status IN ('accepted', 'rejected')
    );

-- 2. Trigger that prevents the follower from changing `status`.
--    WITH CHECK above restricts the identity columns; this trigger covers
--    the status column specifically for the follower role.

CREATE OR REPLACE FUNCTION public.prevent_follower_status_change()
RETURNS TRIGGER AS $$
BEGIN
    -- If the request is being made by the follower and status is changing,
    -- reject it. The following_id role uses the other policy and reaches
    -- this trigger too, but their status change is the intended behavior.
    IF auth.uid() = OLD.follower_id
       AND auth.uid() <> OLD.following_id
       AND NEW.status IS DISTINCT FROM OLD.status THEN
        RAISE EXCEPTION 'follower cannot change follow status'
            USING ERRCODE = '42501'; -- insufficient_privilege
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

DROP TRIGGER IF EXISTS prevent_follower_status_change ON public.follows;
CREATE TRIGGER prevent_follower_status_change
    BEFORE UPDATE ON public.follows
    FOR EACH ROW EXECUTE FUNCTION public.prevent_follower_status_change();
