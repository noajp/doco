-- ======================================================================
-- Migration: 007_notification_preferences (applied 2026-08-16)
-- ユーザーごとのプッシュ通知のオン/オフ。行が無い場合は「全てオン」を
-- 既定とするため、送信側(send-push)は行が無ければ送る判定にしている
-- (既存ユーザーのバックフィル不要)。
--
-- ここで切るのはプッシュ配信のみ。アプリ内の通知一覧には従来どおり記録が
-- 残る(Instagram等と同じ挙動)。
-- ======================================================================

CREATE TABLE IF NOT EXISTS public.notification_preferences (
    user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    push_enabled boolean NOT NULL DEFAULT true,   -- マスタースイッチ
    push_follows boolean NOT NULL DEFAULT true,   -- follow / follow_request / follow_accepted
    push_posts boolean NOT NULL DEFAULT true,     -- new_post(フォロー中の人の投稿)
    push_likes boolean NOT NULL DEFAULT true,     -- like
    push_comments boolean NOT NULL DEFAULT true,  -- comment
    updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.notification_preferences ENABLE ROW LEVEL SECURITY;

CREATE POLICY "notification_prefs_select_own" ON public.notification_preferences
    FOR SELECT TO authenticated USING (user_id = auth.uid());
CREATE POLICY "notification_prefs_insert_own" ON public.notification_preferences
    FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid());
CREATE POLICY "notification_prefs_update_own" ON public.notification_preferences
    FOR UPDATE TO authenticated USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
