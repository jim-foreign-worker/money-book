-- 사용 통계는 13개월이 지나면 지운다(작년 같은 달과 견줄 만큼만 둔다). 개인정보 처리방침의 보관 기간과 같게 둔다.
-- pg_cron 이 있어야 해서 로컬 시험(supabase/tests/run.sh)에서는 건너뛴다(*_cron.sql).
create extension if not exists pg_cron;
select cron.schedule('analytics-retention', '41 3 * * *',
  $$delete from public.analytics_events where received_at < now() - interval '13 months'$$);
