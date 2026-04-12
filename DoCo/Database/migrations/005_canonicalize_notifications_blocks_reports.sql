-- Migration: 005_canonicalize_notifications_blocks_reports
-- Purpose: Bring three tables that the iOS client uses (`notifications`,
--          `user_blocks`, `reports`) into version control, and ensure their
--          RLS policies match the intended authorization model.
--
-- Background:
--   These tables are referenced extensively by the client (BlockService,
--   ReportService, SupabaseService, AuthManager) but were never defined in
--   DoCo/Database/migrations/*.sql. They were almost certainly created by
--   hand in the Supabase Studio, which means:
--     - Their schema and RLS policies are not version-controlled
--     - There is no guarantee they match across environments
--     - The blocking feature's RLS enforcement is unverifiable
--
--   This migration is defensive: every CREATE uses IF NOT EXISTS and every
--   policy is DROPped before being recreated, so it is safe to run against
--   an environment where the tables already exist. Running it asserts the
--   canonical schema and closes any drift.
--
--   IMPORTANT: If the production tables differ from what is declared here
--   (extra columns, different types), the `CREATE TABLE IF NOT EXISTS`
--   will skip the body, and only the RLS policies and indexes will be
--   reapplied. That is the desired behavior — we do not want to corrupt
--   production data. After applying, diff the live schema against this
--   file and reconcile.

-- =========================================================================
-- 1. notifications
-- =========================================================================

CREATE TABLE IF NOT EXISTS public.notifications (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    recipient_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    actor_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    type TEXT NOT NULL CHECK (type IN (
        'follow', 'follow_request', 'follow_accepted',
        'like', 'comment', 'mention'
    )),
    post_id UUID REFERENCES public.posts(id) ON DELETE CASCADE,
    is_read BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW()
);

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

-- Recipients can read their own notifications.
DROP POLICY IF EXISTS "Recipients read own notifications" ON public.notifications;
CREATE POLICY "Recipients read own notifications" ON public.notifications
    FOR SELECT USING (auth.uid() = recipient_id);

-- Actors insert notifications addressed to others (never to themselves
-- for follow types, but we permit the row as long as the actor is the
-- caller; self-addressed rows are pointless but not a security issue).
DROP POLICY IF EXISTS "Actors insert notifications they originate" ON public.notifications;
CREATE POLICY "Actors insert notifications they originate" ON public.notifications
    FOR INSERT WITH CHECK (auth.uid() = actor_id);

-- Recipients may update only the `is_read` flag on their own notifications.
-- This is enforced by a narrow WITH CHECK plus a trigger that forbids any
-- other column from changing.
DROP POLICY IF EXISTS "Recipients mark own notifications read" ON public.notifications;
CREATE POLICY "Recipients mark own notifications read" ON public.notifications
    FOR UPDATE USING (auth.uid() = recipient_id)
    WITH CHECK (auth.uid() = recipient_id);

CREATE OR REPLACE FUNCTION public.notifications_prevent_column_tamper()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.id <> OLD.id
       OR NEW.recipient_id <> OLD.recipient_id
       OR NEW.actor_id <> OLD.actor_id
       OR NEW.type <> OLD.type
       OR NEW.post_id IS DISTINCT FROM OLD.post_id
       OR NEW.created_at <> OLD.created_at THEN
        RAISE EXCEPTION 'only is_read may be updated'
            USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

DROP TRIGGER IF EXISTS notifications_prevent_column_tamper ON public.notifications;
CREATE TRIGGER notifications_prevent_column_tamper
    BEFORE UPDATE ON public.notifications
    FOR EACH ROW EXECUTE FUNCTION public.notifications_prevent_column_tamper();

-- Recipients can delete their own notifications; actors can delete ones
-- they originated (used by unfollow to clean up orphan rows).
DROP POLICY IF EXISTS "Delete notifications you are involved in" ON public.notifications;
CREATE POLICY "Delete notifications you are involved in" ON public.notifications
    FOR DELETE USING (auth.uid() = recipient_id OR auth.uid() = actor_id);

CREATE INDEX IF NOT EXISTS idx_notifications_recipient_created
    ON public.notifications(recipient_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notifications_post
    ON public.notifications(post_id) WHERE post_id IS NOT NULL;

-- =========================================================================
-- 2. user_blocks
-- =========================================================================

CREATE TABLE IF NOT EXISTS public.user_blocks (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    blocker_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    blocked_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    CONSTRAINT user_blocks_no_self CHECK (blocker_id <> blocked_id),
    UNIQUE(blocker_id, blocked_id)
);

ALTER TABLE public.user_blocks ENABLE ROW LEVEL SECURITY;

-- Only the blocker can see their own block list. The blocked user must
-- NOT be able to enumerate who has blocked them.
DROP POLICY IF EXISTS "Blockers read their own blocks" ON public.user_blocks;
CREATE POLICY "Blockers read their own blocks" ON public.user_blocks
    FOR SELECT USING (auth.uid() = blocker_id);

DROP POLICY IF EXISTS "Users can block others" ON public.user_blocks;
CREATE POLICY "Users can block others" ON public.user_blocks
    FOR INSERT WITH CHECK (auth.uid() = blocker_id AND blocker_id <> blocked_id);

DROP POLICY IF EXISTS "Users can unblock" ON public.user_blocks;
CREATE POLICY "Users can unblock" ON public.user_blocks
    FOR DELETE USING (auth.uid() = blocker_id);

CREATE INDEX IF NOT EXISTS idx_user_blocks_blocker ON public.user_blocks(blocker_id);
CREATE INDEX IF NOT EXISTS idx_user_blocks_blocked ON public.user_blocks(blocked_id);

-- =========================================================================
-- 3. reports
-- =========================================================================
--
-- This table is moderation telemetry. Only the reporter can see their own
-- report submissions; only authenticated users can submit. Reads by
-- moderators go through service_role (not via RLS) elsewhere.

CREATE TABLE IF NOT EXISTS public.reports (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    reporter_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    target_type TEXT NOT NULL CHECK (target_type IN ('user', 'post', 'comment')),
    target_id TEXT NOT NULL,
    reason TEXT NOT NULL,
    description TEXT,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW()
);

ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Reporters read own reports" ON public.reports;
CREATE POLICY "Reporters read own reports" ON public.reports
    FOR SELECT USING (auth.uid() = reporter_id);

DROP POLICY IF EXISTS "Authenticated users submit reports" ON public.reports;
CREATE POLICY "Authenticated users submit reports" ON public.reports
    FOR INSERT WITH CHECK (auth.uid() = reporter_id);

-- Reports are immutable from the client side. No UPDATE, no DELETE policy.
-- Moderators operate via service_role which bypasses RLS.

CREATE INDEX IF NOT EXISTS idx_reports_reporter ON public.reports(reporter_id);
CREATE INDEX IF NOT EXISTS idx_reports_target
    ON public.reports(target_type, target_id);

-- =========================================================================
-- 4. Enforce user_blocks at the posts SELECT boundary
-- =========================================================================
--
-- BlockService previously relied on the client filtering out blocked
-- users' posts after receiving them. This is defense-in-depth only: a
-- blocked user's posts still reached the device. Push the enforcement
-- into the posts SELECT policy so blocked users' content cannot be read
-- at all by the blocker, and vice versa.

DROP POLICY IF EXISTS "Public posts are viewable by everyone" ON public.posts;
CREATE POLICY "Public posts are viewable by everyone" ON public.posts
    FOR SELECT USING (
        (
            is_public = true
            OR auth.uid() = user_id
            OR EXISTS (
                SELECT 1 FROM public.follows
                WHERE follower_id = auth.uid()
                  AND following_id = user_id
                  AND status = 'accepted'
            )
        )
        -- Hide posts authored by someone who has blocked the viewer, or
        -- someone the viewer has blocked.
        AND NOT EXISTS (
            SELECT 1 FROM public.user_blocks
            WHERE (blocker_id = posts.user_id AND blocked_id = auth.uid())
               OR (blocker_id = auth.uid()    AND blocked_id = posts.user_id)
        )
    );
