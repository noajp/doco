-- DoCo App: Safety & UGC Features Migration
-- Purpose: Document current production schema for safety/UGC compliance
--          (App Store Review Guideline 1.2 requirements)
-- Note: All statements are idempotent. Production DB already has these via
--       cloud-applied migrations (20260226061856..20260228110614 etc).

-- ============================================================================
-- 1. posts: add is_anonymous and expires_at columns
-- ============================================================================
ALTER TABLE public.posts
    ADD COLUMN IF NOT EXISTS is_anonymous BOOLEAN DEFAULT FALSE;

ALTER TABLE public.posts
    ADD COLUMN IF NOT EXISTS expires_at TIMESTAMP WITH TIME ZONE
    DEFAULT (NOW() + INTERVAL '7 days');

CREATE INDEX IF NOT EXISTS idx_posts_expires_cleanup
    ON public.posts(expires_at)
    WHERE expires_at IS NOT NULL;

-- ============================================================================
-- 2. reports: user-submitted reports of objectionable content
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.reports (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    reporter_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    target_type TEXT NOT NULL
        CHECK (target_type IN ('post', 'comment', 'user')),
    target_id UUID NOT NULL,
    reason TEXT NOT NULL
        CHECK (reason IN ('spam', 'harassment', 'hate_speech', 'nudity',
                          'violence', 'self_harm', 'false_information', 'other')),
    description TEXT,
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'reviewed', 'resolved', 'dismissed')),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW() NOT NULL,
    UNIQUE(reporter_id, target_type, target_id)
);

ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can create their own reports" ON public.reports;
CREATE POLICY "Users can create their own reports" ON public.reports
    FOR INSERT TO authenticated
    WITH CHECK ((SELECT auth.uid()) = reporter_id);

DROP POLICY IF EXISTS "Users can view their own reports" ON public.reports;
CREATE POLICY "Users can view their own reports" ON public.reports
    FOR SELECT TO authenticated
    USING ((SELECT auth.uid()) = reporter_id);

CREATE INDEX IF NOT EXISTS idx_reports_reporter_id ON public.reports(reporter_id);

-- ============================================================================
-- 3. user_blocks: block list. Blocked content must be hidden instantly.
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.user_blocks (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    blocker_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    blocked_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW() NOT NULL,
    UNIQUE(blocker_id, blocked_id)
);

ALTER TABLE public.user_blocks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can create their own blocks" ON public.user_blocks;
CREATE POLICY "Users can create their own blocks" ON public.user_blocks
    FOR INSERT TO authenticated
    WITH CHECK ((SELECT auth.uid()) = blocker_id);

DROP POLICY IF EXISTS "Users can view their own blocks" ON public.user_blocks;
CREATE POLICY "Users can view their own blocks" ON public.user_blocks
    FOR SELECT TO authenticated
    USING ((SELECT auth.uid()) = blocker_id);

DROP POLICY IF EXISTS "Users can delete their own blocks" ON public.user_blocks;
CREATE POLICY "Users can delete their own blocks" ON public.user_blocks
    FOR DELETE TO authenticated
    USING ((SELECT auth.uid()) = blocker_id);

CREATE INDEX IF NOT EXISTS idx_user_blocks_blocker_id ON public.user_blocks(blocker_id);
CREATE INDEX IF NOT EXISTS idx_user_blocks_blocked_id ON public.user_blocks(blocked_id);

-- ============================================================================
-- 4. terms_acceptance: EULA/Terms acceptance audit trail
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.terms_acceptance (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    version TEXT NOT NULL,
    accepted_at TIMESTAMP WITH TIME ZONE DEFAULT NOW() NOT NULL,
    UNIQUE(user_id, version)
);

ALTER TABLE public.terms_acceptance ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can record their own terms acceptance" ON public.terms_acceptance;
CREATE POLICY "Users can record their own terms acceptance" ON public.terms_acceptance
    FOR INSERT TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Users can view their own terms acceptance" ON public.terms_acceptance;
CREATE POLICY "Users can view their own terms acceptance" ON public.terms_acceptance
    FOR SELECT TO authenticated
    USING ((SELECT auth.uid()) = user_id);

CREATE INDEX IF NOT EXISTS idx_terms_acceptance_user_id ON public.terms_acceptance(user_id);

-- ============================================================================
-- 5. notifications: like / follow / comment notifications
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.notifications (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    recipient_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    actor_id UUID REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
    type TEXT NOT NULL,
    post_id UUID REFERENCES public.posts(id) ON DELETE CASCADE,
    is_read BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view own notifications" ON public.notifications;
CREATE POLICY "Users can view own notifications" ON public.notifications
    FOR SELECT
    USING (recipient_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS "Users can insert own notifications" ON public.notifications;
CREATE POLICY "Users can insert own notifications" ON public.notifications
    FOR INSERT
    WITH CHECK (actor_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS "Users can update own notifications" ON public.notifications;
CREATE POLICY "Users can update own notifications" ON public.notifications
    FOR UPDATE
    USING (recipient_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS "Users can delete their own notifications" ON public.notifications;
CREATE POLICY "Users can delete their own notifications" ON public.notifications
    FOR DELETE
    USING (recipient_id = (SELECT auth.uid()) OR actor_id = (SELECT auth.uid()));

CREATE INDEX IF NOT EXISTS notifications_recipient_id_idx
    ON public.notifications(recipient_id, created_at DESC);

CREATE INDEX IF NOT EXISTS notifications_is_read_idx
    ON public.notifications(recipient_id, is_read);
