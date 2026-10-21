-- weekly_metrics.sql — DoCo の週次指標（本番で service role / SQL エディタから実行）
--
-- WAU            : その週に app_open したユーザー数
-- posters        : その週に投稿したユーザー数（posts を正とする）
-- poster_rate    : posters / WAU
-- new_users      : その週に作られたプロフィール数
-- my_map_users   : マイマップを開いたユーザー数
-- sharers        : 共有ボタンを押したユーザー数
-- invite_opens   : 招待リンクが開かれた回数
-- groups_created : 作られたグループ旅の数

with weeks as (
  -- weeks start Monday 00:00 JST
  select (generate_series(
    date_trunc('week', now() at time zone 'Asia/Tokyo') - interval '7 weeks',
    date_trunc('week', now() at time zone 'Asia/Tokyo'),
    interval '1 week'
  )) at time zone 'Asia/Tokyo' as week
)
select
  (w.week at time zone 'Asia/Tokyo')::date as week_of,
  (select count(distinct user_id) from app_events e where e.name = 'app_open' and e.created_at >= w.week and e.created_at < w.week + interval '1 week') as wau,
  (select count(distinct user_id) from posts p where p.created_at >= w.week and p.created_at < w.week + interval '1 week') as posters,
  round(
    (select count(distinct user_id) from posts p where p.created_at >= w.week and p.created_at < w.week + interval '1 week')::numeric
    / nullif((select count(distinct user_id) from app_events e where e.name = 'app_open' and e.created_at >= w.week and e.created_at < w.week + interval '1 week'), 0), 2
  ) as poster_rate,
  (select count(*) from profiles pr where pr.created_at >= w.week and pr.created_at < w.week + interval '1 week') as new_users,
  (select count(distinct user_id) from app_events e where e.name = 'my_map_opened' and e.created_at >= w.week and e.created_at < w.week + interval '1 week') as my_map_users,
  (select count(distinct user_id) from app_events e where e.name = 'share_tapped' and e.created_at >= w.week and e.created_at < w.week + interval '1 week') as sharers,
  (select count(*) from app_events e where e.name = 'invite_link_opened' and e.created_at >= w.week and e.created_at < w.week + interval '1 week') as invite_opens,
  (select count(*) from app_events e where e.name = 'group_created' and e.created_at >= w.week and e.created_at < w.week + interval '1 week') as groups_created
from weeks w
order by w.week desc;
