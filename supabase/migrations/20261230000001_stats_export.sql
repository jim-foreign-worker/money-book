-- 새로 기록하는 이벤트 세 개와, 운영 대시보드에 넘길 날짜별 합계(Edge Function stats-export).
-- 운영에는 이 이벤트를 보내는 앱보다 먼저 넣는다: track_events 는 모르는 이름을 조용히 버리고 앱은 보낸 것으로 보고 지운다.

-- 20261217000000 의 track_events 에서 허용 목록만 늘렸다.
create or replace function public.track_events(events jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare
  allowed constant text[] := array[
    'first_open', 'login_shown', 'login_choice', 'email_code_sent', 'login_done', 'login_failed',
    'home_ready', 'app_open', 'transaction_added', 'import_done', 'invite_created', 'invite_accepted',
    'install_source', 'heard_from', 'feature_used'];
  per_source_hourly constant int := 1000;
  global_daily constant int := 200000;
  headers json := nullif(current_setting('request.headers', true), '')::json;
  src text := coalesce(nullif(trim(split_part(headers->>'x-forwarded-for', ',', 1)), ''), 'unknown');
  this_hour timestamptz := date_trunc('hour', now());
  wanted int;
  used int;
  n int;
begin
  if jsonb_typeof(events) is distinct from 'array' then raise exception 'events must be an array'; end if;
  wanted := jsonb_array_length(events);
  if wanted > 50 then raise exception 'too many events'; end if;
  if wanted = 0 then return 0; end if;

  -- 받은 만큼 먼저 센다(버리는 묶음도 센다: 한도를 넘긴 곳이 계속 두드려도 표는 늘지 않는다).
  insert into analytics_rate (source, hour, n) values (src, this_hour, wanted)
    on conflict (source, hour) do update set n = analytics_rate.n + excluded.n
    returning analytics_rate.n into used;
  if used > per_source_hourly then return 0; end if;
  if (select coalesce(sum(r.n), 0) from analytics_rate r where r.hour > this_hour - interval '24 hours') > global_daily then
    return 0;
  end if;

  insert into analytics_events (device_id, name, props, platform, lang, app_version, occurred_at, tz_offset_min)
    select (e->>'device_id')::uuid,
           e->>'name',
           coalesce(e->'props', '{}'),
           left(coalesce(e->>'platform', ''), 20),
           left(coalesce(e->>'lang', ''), 10),
           left(coalesce(e->>'app_version', ''), 20),
           -- 기기 시계가 틀려도 받은 때 근처로 둔다(30일 전 ~ 지금).
           least(greatest(at, now() - interval '30 days'), now()),
           -- 기기 시간대(UTC 와의 차이, 분). 지구상 범위(-12h ~ +14h)만 받는다.
           case when e->>'tz' ~ '^-?\d{1,3}$' and (e->>'tz')::int between -720 and 840 then (e->>'tz')::smallint end
    from jsonb_array_elements(events) e,
         lateral (select try_timestamptz(e->>'at') as at) t
    where jsonb_typeof(e) = 'object'
      and coalesce(e->>'device_id', '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      and e->>'name' = any (allowed)
      and jsonb_typeof(coalesce(e->'props', '{}')) = 'object'
      and length(coalesce(e->'props', '{}')::text) <= 300
      and coalesce(e->>'at', '') ~ '^\d{4}-\d{2}-\d{2}T[0-9:.]+(Z|[+-]\d{2}:?\d{2})?$'
      and t.at is not null;
  get diagnostics n = row_count;

  -- 오래된 한도 기록은 가끔 지운다(이틀이면 충분하다).
  if random() < 0.01 then delete from analytics_rate where hour < now() - interval '2 days'; end if;
  return n;
end $$;

-- 구분값에 기능(feature)과 답(answer)도 보인다.
create or replace function public.admin_event_counts(since timestamptz default now() - interval '30 days')
returns table (name text, detail text, events bigint, devices bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_app_admin();
  return query
    select e.name, coalesce(e.props->>'method', e.props->>'source', e.props->>'stage', e.props->>'feature', e.props->>'answer', ''),
           count(*), count(distinct e.device_id)
    from analytics_events e where e.occurred_at >= since
    group by 1, 2 order by 1, 2;
end $$;

-- 밖으로 나가는 구분값. track_events 는 누구나 부를 수 있어 아무 글자나 들어올 수 있으므로, 짧은 식별자가 아니면 other 로 묶는다.
create function public.stats_key(t text) returns text language sql immutable as
  $$ select case when coalesce(t, '') = '' then 'unknown' when lower(t) ~ '^[a-z0-9._-]{1,40}$' then lower(t) else 'other' end $$;

-- 날짜별 합계. 기기 id·이벤트 원본·계정·가계부 내용은 돌려주지 않는다.
-- - 날짜는 한국 시각. 주간·재방문(cohort) 줄의 day 는 그 주 월요일이고, 월요일이 기간 안에 있는 주를 통째로 센다.
-- - 재방문은 admin_retention, 단계는 admin_funnel 과 같은 기준이다. 기준을 바꾸면 함께 바꾼다(stats_export_test.sql 이 비교한다).
-- - 한 덩어리 jsonb 로 돌려준다: 표로 돌려주면 API 가 1,000줄에서 자른다.
create function public.stats_export(from_day date, to_day date) returns jsonb
language sql stable security definer set search_path = public as $$
  with first_open as (
    select f.device_id, min(f.occurred_at) as first_at,
           (array_agg(f.tz_offset_min order by f.occurred_at))[1] as tz,
           (array_agg(f.platform order by f.occurred_at))[1] as platform,
           (array_agg(f.app_version order by f.occurred_at))[1] as app_version,
           (array_agg(f.lang order by f.occurred_at))[1] as lang
    from analytics_events f where f.name = 'first_open' group by f.device_id
  ),
  cohort as (
    select c.*, (c.first_at at time zone 'Asia/Seoul')::date as day,
           date_trunc('week', c.first_at at time zone 'Asia/Seoul')::date as week
    from first_open c
    where (c.first_at at time zone 'Asia/Seoul')::date between from_day and to_day + 6
  ),
  per as (
    select c.device_id, c.first_at, c.day, c.week, c.platform, c.app_version, c.lang,
      coalesce(bool_or(e.name = 'login_done'), false) as logged_in,
      coalesce(bool_or(e.name = 'home_ready'), false) as home,
      coalesce(bool_or(e.name = 'transaction_added'), false) as first_txn,
      count(*) filter (where e.name = 'transaction_added' and e.occurred_at < c.first_at + interval '7 days') >= 5 as activated,
      coalesce(bool_or(e.name = 'app_open' and case
        when c.tz is not null then
          (e.occurred_at + make_interval(mins => coalesce(e.tz_offset_min, c.tz)::int))::date = (c.first_at + make_interval(mins => c.tz::int))::date + 1
        else e.occurred_at >= c.first_at + interval '6 hours' and e.occurred_at < c.first_at + interval '48 hours' end), false) as r1,
      coalesce(bool_or(e.name = 'app_open' and e.occurred_at >= c.first_at + interval '6 days' and e.occurred_at < c.first_at + interval '8 days'), false) as r7,
      coalesce(bool_or(e.name = 'app_open' and e.occurred_at >= c.first_at + interval '28 days' and e.occurred_at < c.first_at + interval '32 days'), false) as r30
    from cohort c left join analytics_events e on e.device_id = c.device_id
    group by c.device_id, c.first_at, c.day, c.week, c.tz, c.platform, c.app_version, c.lang
  ),
  per_dim as (
    select p.*, d.dim, d.key from per p cross join lateral (values
      ('all', 'all'), ('platform', stats_key(p.platform)), ('app_version', stats_key(p.app_version)), ('lang', stats_key(p.lang))) d(dim, key)
  ),
  ev as (
    select e.device_id, e.name, e.props, d.dim, d.key,
           (e.occurred_at at time zone 'Asia/Seoul')::date as day,
           date_trunc('week', e.occurred_at at time zone 'Asia/Seoul')::date as week
    from analytics_events e cross join lateral (values
      ('all', 'all'), ('platform', stats_key(e.platform)), ('app_version', stats_key(e.app_version)), ('lang', stats_key(e.lang))) d(dim, key)
    where e.occurred_at >= from_day::timestamp at time zone 'Asia/Seoul'
      and e.occurred_at < (to_day + 7)::timestamp at time zone 'Asia/Seoul'
      and e.name in ('app_open', 'transaction_added', 'feature_used', 'install_source', 'heard_from', 'invite_created', 'invite_accepted')
  ),
  rows as (
    select p.day, m.metric, p.dim, p.key, sum(m.n) as value
    from per_dim p cross join lateral (values
      ('new_devices', 1), ('funnel_login', p.logged_in::int), ('funnel_home', p.home::int),
      ('funnel_first_txn', p.first_txn::int), ('funnel_activated', p.activated::int)) m(metric, n)
    where p.day <= to_day group by 1, 2, 3, 4
    union all
    select p.week, m.metric, p.dim, p.key, sum(m.n)
    from per_dim p cross join lateral (values
      ('cohort_d1_base', (p.first_at <= now() - interval '2 days')::int), ('cohort_d1', (p.first_at <= now() - interval '2 days' and p.r1)::int),
      ('cohort_d7_base', (p.first_at <= now() - interval '8 days')::int), ('cohort_d7', (p.first_at <= now() - interval '8 days' and p.r7)::int),
      ('cohort_d30_base', (p.first_at <= now() - interval '32 days')::int), ('cohort_d30', (p.first_at <= now() - interval '32 days' and p.r30)::int)) m(metric, n)
    where p.week between from_day and to_day group by 1, 2, 3, 4
    union all
    select v.day, case v.name when 'app_open' then 'active_devices' else v.name end, v.dim, v.key, count(distinct v.device_id)
    from ev v where v.name in ('app_open', 'invite_created', 'invite_accepted') and v.day <= to_day group by 1, 2, 3, 4
    union all
    select v.week, 'weekly_active_devices', v.dim, v.key, count(distinct v.device_id)
    from ev v where v.name = 'app_open' and v.week between from_day and to_day group by 1, 3, 4
    union all
    select v.day, s.metric, 'source', s.key, count(distinct v.device_id)
    from ev v cross join lateral (select
        case v.name when 'transaction_added' then 'txn_source' when 'feature_used' then 'feature' else v.name end as metric,
        stats_key(case v.name when 'feature_used' then v.props->>'feature' when 'heard_from' then v.props->>'answer' else v.props->>'source' end) as key) s
    where v.dim = 'all' and v.day <= to_day and v.name in ('transaction_added', 'feature_used', 'install_source', 'heard_from')
    group by 1, 2, 4
    union all
    -- 사람이 거래를 적은 가계부(admin_weekly_active 의 books 와 같다). 가계부에는 플랫폼·언어 구분이 없다.
    select date_trunc('week', t.created_at at time zone 'Asia/Seoul')::date, 'weekly_active_books', 'all', 'all', count(distinct t.household_id)
    from transactions t
    where t.recurring_key is null and t.created_at >= from_day::timestamp at time zone 'Asia/Seoul'
      and t.created_at < (to_day + 7)::timestamp at time zone 'Asia/Seoul'
      and date_trunc('week', t.created_at at time zone 'Asia/Seoul')::date between from_day and to_day
    group by 1
  )
  select coalesce(jsonb_agg(jsonb_build_object('day', r.day, 'metric', r.metric, 'dim', r.dim, 'key', r.key, 'value', r.value)
    order by r.day, r.metric, r.dim, r.key), '[]') from rows r;
$$;

revoke execute on function public.stats_key(text), public.stats_export(date, date) from public, anon, authenticated;
grant execute on function public.stats_export(date, date) to service_role;
