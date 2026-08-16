-- ======================================================================
-- Migration: 005_v2_likes_comments_with_notifications (applied 2026-08-14)
-- Recreates the likes/comments tables dropped in 004_drop_likes_comments
-- (V2 reintroduces both features) and adds notification triggers matching
-- the existing follow-notification trigger pattern.
-- user_id references public.profiles so PostgREST can embed
-- profiles!comments_user_id_fkey in client queries.
-- ======================================================================

CREATE TABLE public.likes (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id uuid NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (post_id, user_id)
);

CREATE INDEX idx_likes_post ON public.likes(post_id);
CREATE INDEX idx_likes_user ON public.likes(user_id);

ALTER TABLE public.likes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "likes_select_authenticated" ON public.likes
    FOR SELECT TO authenticated USING (true);
CREATE POLICY "likes_insert_own" ON public.likes
    FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid());
CREATE POLICY "likes_delete_own" ON public.likes
    FOR DELETE TO authenticated USING (user_id = auth.uid());

CREATE TABLE public.comments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id uuid NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    content text NOT NULL CHECK (char_length(content) BETWEEN 1 AND 1000),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_comments_post ON public.comments(post_id, created_at);

ALTER TABLE public.comments ENABLE ROW LEVEL SECURITY;

CREATE POLICY "comments_select_authenticated" ON public.comments
    FOR SELECT TO authenticated USING (true);
CREATE POLICY "comments_insert_own" ON public.comments
    FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid());
CREATE POLICY "comments_delete_own" ON public.comments
    FOR DELETE TO authenticated USING (user_id = auth.uid());

-- Notification triggers (SECURITY DEFINER bypasses notifications RLS,
-- same as the existing follow triggers). Never notify on self-actions.

CREATE OR REPLACE FUNCTION public.notify_on_like()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE post_owner uuid;
BEGIN
    SELECT user_id INTO post_owner FROM public.posts WHERE id = NEW.post_id;
    IF post_owner IS NOT NULL AND post_owner <> NEW.user_id THEN
        INSERT INTO public.notifications (recipient_id, actor_id, type, post_id)
        VALUES (post_owner, NEW.user_id, 'like', NEW.post_id);
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER trg_notify_on_like
    AFTER INSERT ON public.likes
    FOR EACH ROW EXECUTE FUNCTION public.notify_on_like();

-- Unlike removes its notification (1:1 with the UNIQUE constraint), so
-- like/unlike cycles don't leave stale rows.
CREATE OR REPLACE FUNCTION public.remove_like_notification()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
    DELETE FROM public.notifications
    WHERE type = 'like' AND actor_id = OLD.user_id AND post_id = OLD.post_id;
    RETURN OLD;
END $$;

CREATE TRIGGER trg_remove_like_notification
    AFTER DELETE ON public.likes
    FOR EACH ROW EXECUTE FUNCTION public.remove_like_notification();

CREATE OR REPLACE FUNCTION public.notify_on_comment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE post_owner uuid;
BEGIN
    SELECT user_id INTO post_owner FROM public.posts WHERE id = NEW.post_id;
    IF post_owner IS NOT NULL AND post_owner <> NEW.user_id THEN
        INSERT INTO public.notifications (recipient_id, actor_id, type, post_id)
        VALUES (post_owner, NEW.user_id, 'comment', NEW.post_id);
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER trg_notify_on_comment
    AFTER INSERT ON public.comments
    FOR EACH ROW EXECUTE FUNCTION public.notify_on_comment();
