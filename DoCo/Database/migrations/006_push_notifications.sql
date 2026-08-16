-- ======================================================================
-- Migration: 006_push_notifications (applied 2026-08-16)
-- 1. device_tokens: APNs tokens per user/device
-- 2. new_post notifications: fan out to a poster's accepted followers
-- 3. push dispatch: every notifications INSERT calls the send-push
--    Edge Function through pg_net (async, fire-and-forget)
--
-- NOTE: the Edge Function needs these secrets set in the Supabase
-- dashboard before any push is actually delivered:
--   APNS_KEY_ID, APNS_TEAM_ID, APNS_PRIVATE_KEY, APNS_BUNDLE_ID
-- ======================================================================

CREATE EXTENSION IF NOT EXISTS pg_net;

-- ---------------------------------------------------------------- tokens
CREATE TABLE IF NOT EXISTS public.device_tokens (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    token text NOT NULL UNIQUE,
    platform text NOT NULL DEFAULT 'ios',
    environment text NOT NULL DEFAULT 'production',
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_device_tokens_user ON public.device_tokens(user_id);

ALTER TABLE public.device_tokens ENABLE ROW LEVEL SECURITY;

-- 自分のトークンのみ読み書き可能。送信側(Edge Function)はservice roleで読む
CREATE POLICY "device_tokens_select_own" ON public.device_tokens
    FOR SELECT TO authenticated USING (user_id = auth.uid());
CREATE POLICY "device_tokens_insert_own" ON public.device_tokens
    FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid());
CREATE POLICY "device_tokens_update_own" ON public.device_tokens
    FOR UPDATE TO authenticated USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
CREATE POLICY "device_tokens_delete_own" ON public.device_tokens
    FOR DELETE TO authenticated USING (user_id = auth.uid());

-- -------------------------------------------------- new-post notifications
-- 投稿が作られたら、その投稿者をフォロー中(accepted)の全員へ通知を作る。
-- 匿名投稿は投稿者を明かさないため対象外。どちらか一方でもブロック関係が
-- あるペアは除外する。
CREATE OR REPLACE FUNCTION public.notify_followers_on_post()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
    IF COALESCE(NEW.is_anonymous, false) THEN
        RETURN NEW;
    END IF;

    INSERT INTO public.notifications (recipient_id, actor_id, type, post_id)
    SELECT f.follower_id, NEW.user_id, 'new_post', NEW.id
    FROM public.follows f
    WHERE f.following_id = NEW.user_id
      AND f.status = 'accepted'
      AND f.follower_id <> NEW.user_id
      AND NOT EXISTS (
          SELECT 1 FROM public.user_blocks b
          WHERE (b.blocker_id = f.follower_id AND b.blocked_id = NEW.user_id)
             OR (b.blocker_id = NEW.user_id AND b.blocked_id = f.follower_id)
      );

    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_notify_followers_on_post ON public.posts;
CREATE TRIGGER trg_notify_followers_on_post
    AFTER INSERT ON public.posts
    FOR EACH ROW EXECUTE FUNCTION public.notify_followers_on_post();

-- --------------------------------------------------------- push dispatch
-- notifications への INSERT ごとに send-push Edge Function を非同期で叩く。
-- pg_net は schema "net" に入る点に注意(extensions.net.* は3部構成名として
-- 解釈され実行時に必ず失敗する)。
CREATE OR REPLACE FUNCTION public.dispatch_push_notification()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
    PERFORM net.http_post(
        url := 'https://kkznkqshpdzlhtuawasm.supabase.co/functions/v1/send-push',
        headers := jsonb_build_object(
            'Content-Type', 'application/json',
            'x-push-hook-secret', '<PUSH_HOOK_SECRET>'
        ),
        body := jsonb_build_object('notification_id', NEW.id)
    );
    RETURN NEW;
EXCEPTION WHEN OTHERS THEN
    -- 通知レコード自体は残すべきなので送信フックの失敗では止めない。
    RAISE WARNING 'dispatch_push_notification failed: %', SQLERRM;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_dispatch_push_notification ON public.notifications;
CREATE TRIGGER trg_dispatch_push_notification
    AFTER INSERT ON public.notifications
    FOR EACH ROW EXECUTE FUNCTION public.dispatch_push_notification();
