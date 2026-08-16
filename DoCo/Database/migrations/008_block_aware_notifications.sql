-- ======================================================================
-- Migration: 008_block_aware_notifications (applied 2026-08-16)
--
-- notify_on_like / notify_on_comment はブロック関係を見ていなかったため、
-- ブロックされた相手でも投稿にいいね/コメントすることで相手へ通知を送れた。
-- プッシュ通知の導入でこれは「ブロックした相手にスマホを鳴らされる」ことを
-- 意味するため、新規投稿トリガーと同じ双方向のブロック判定を追加する。
--
-- あわせて、ブロック時に既存の通知を消す処理(従来はfollow系のみ)を
-- 全種別へ拡張する。
-- ======================================================================

CREATE OR REPLACE FUNCTION public.notify_on_like()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE post_owner uuid;
BEGIN
    SELECT user_id INTO post_owner FROM public.posts WHERE id = NEW.post_id;
    IF post_owner IS NULL OR post_owner = NEW.user_id THEN
        RETURN NEW;
    END IF;

    -- どちらか一方でもブロックしていれば通知しない
    IF EXISTS (
        SELECT 1 FROM public.user_blocks b
        WHERE (b.blocker_id = post_owner AND b.blocked_id = NEW.user_id)
           OR (b.blocker_id = NEW.user_id AND b.blocked_id = post_owner)
    ) THEN
        RETURN NEW;
    END IF;

    INSERT INTO public.notifications (recipient_id, actor_id, type, post_id)
    VALUES (post_owner, NEW.user_id, 'like', NEW.post_id);
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.notify_on_comment()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE post_owner uuid;
BEGIN
    SELECT user_id INTO post_owner FROM public.posts WHERE id = NEW.post_id;
    IF post_owner IS NULL OR post_owner = NEW.user_id THEN
        RETURN NEW;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.user_blocks b
        WHERE (b.blocker_id = post_owner AND b.blocked_id = NEW.user_id)
           OR (b.blocker_id = NEW.user_id AND b.blocked_id = post_owner)
    ) THEN
        RETURN NEW;
    END IF;

    INSERT INTO public.notifications (recipient_id, actor_id, type, post_id)
    VALUES (post_owner, NEW.user_id, 'comment', NEW.post_id);
    RETURN NEW;
END $$;

-- ブロックした時点で、その相手との既存通知を双方向で全種別削除する
CREATE OR REPLACE FUNCTION public.remove_notifications_on_block()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
    DELETE FROM public.notifications
    WHERE (recipient_id = NEW.blocker_id AND actor_id = NEW.blocked_id)
       OR (recipient_id = NEW.blocked_id AND actor_id = NEW.blocker_id);
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_remove_notifications_on_block ON public.user_blocks;
CREATE TRIGGER trg_remove_notifications_on_block
    AFTER INSERT ON public.user_blocks
    FOR EACH ROW EXECUTE FUNCTION public.remove_notifications_on_block();
