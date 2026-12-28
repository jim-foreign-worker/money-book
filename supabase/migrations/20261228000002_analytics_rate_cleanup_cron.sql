-- 요청 제한용 IP 기록(analytics_rate)을 제때 지운다. 전에는 통계를 받을 때 1% 확률로만 지워, 이용이 적으면 며칠씩 남았다.
-- 한도 계산은 최근 24시간만 보므로(track_events) 25시간이 지난 줄은 필요 없다. 한 시간마다 지우니 길어도 26시간쯤 남는다.
select cron.schedule('analytics-rate-cleanup', '37 * * * *',
                     $$delete from public.analytics_rate where hour < now() - interval '25 hours'$$);
