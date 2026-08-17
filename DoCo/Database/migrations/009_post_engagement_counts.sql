-- ======================================================================
-- Migration: 009_post_engagement_counts
--
-- 目的: いいね数・コメント数をサーバー側で数える
--
-- 従来クライアントは likes / comments の行を全部ダウンロードして
-- 件数を数えていた。PostgREST は 1 リクエストの返却行数に上限
-- (既定 1000 行) があるため、表示中の投稿の合計いいねが 1000 を超えると
--   - 件数が実際より少なく表示される
--   - 自分のいいね行が返却から漏れてハートが未いいね表示になる
--   - その状態でタップすると UNIQUE 制約違反になり、楽観的更新が巻き戻る
-- という問題が起きる。件数は DB 側で集計すれば返却は「投稿数ぶんの行」で
-- 済むので、人気投稿がいくつあっても上限に当たらない。
--
-- 適用方法: Supabase ダッシュボード → SQL Editor に貼って実行
-- ======================================================================

CREATE OR REPLACE FUNCTION public.post_engagement_counts(post_ids uuid[])
RETURNS TABLE (
    post_id uuid,
    like_count bigint,
    comment_count bigint
)
LANGUAGE sql
STABLE
-- SECURITY INVOKER のまま: 呼び出したユーザーの権限で走るので
-- likes / comments の RLS がそのまま効く(閲覧は authenticated に許可済み)
SECURITY INVOKER
SET search_path = public
AS $$
    SELECT
        p.id AS post_id,
        (SELECT count(*) FROM public.likes    l WHERE l.post_id = p.id) AS like_count,
        (SELECT count(*) FROM public.comments c WHERE c.post_id = p.id) AS comment_count
    FROM public.posts p
    WHERE p.id = ANY(post_ids);
$$;

-- 匿名ユーザーには渡さない(アプリはサインイン後にしか使わない)
REVOKE ALL ON FUNCTION public.post_engagement_counts(uuid[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.post_engagement_counts(uuid[]) TO authenticated;

-- 集計を軽く保つためのインデックス。
-- idx_likes_post / idx_comments_post は 005 で作成済みなので、
-- ここでは存在しない場合の保険としてのみ作成する。
CREATE INDEX IF NOT EXISTS idx_likes_post    ON public.likes(post_id);
CREATE INDEX IF NOT EXISTS idx_comments_post ON public.comments(post_id);
