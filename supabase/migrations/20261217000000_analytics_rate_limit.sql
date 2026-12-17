-- 사용 통계 호출 제한(2026-12-16 코드 리뷰). track_events 는 로그인 없이 부를 수 있어서,
-- 누군가 반복해서 부르면 표가 끝없이 커져 DB 용량이 찰 수 있다(무료 플랜은 용량이 차면 읽기 전용이 된다).
-- - 보낸 곳(IP)마다 한 시간에 1,000줄까지. 정상 앱은 하루에 수십 줄이다(같은 와이파이의 여러 기기도 넉넉하다).
-- - 서버 전체로 하루 200,000줄까지(사용자가 크게 늘면 올린다).
-- - 한도를 넘은 묶음은 조용히 버리고 0 을 돌려준다. 앱은 오류가 아니면 보낸 것으로 치고 지우므로, 같은 묶음을 계속 다시 보내지 않는다.
-- 기기 id 는 앱이 만드는 값이라 바꿔 가며 보낼 수 있어 한도 기준으로 쓰지 않는다.
-- 함께 고친 것(같은 리뷰):
-- - 'at' 이 형식만 맞고 날짜가 틀리면(2026-13-45…) 묶음 전체가 오류가 나 앱 대기열이 영원히 막혔다 → 그 줄만 버린다.
-- - 재방문을 UTC 날짜로 세어 한국·베트남 아침 재방문이 빠졌다 → 앱이 보내는 기기 시간대(tz, 분)로 현지 날짜를 센다.
--   시간대가 없는 옛 앱(1.0.0)은 '첫 실행 6~48시간 뒤에 연 적이 있음'으로 어림한다.

alter table public.analytics_events add column tz_offset_min smallint;

-- 글자를 시각으로. 틀리면 null(오류를 내지 않는다).
create function public.try_timestamptz(t text) returns timestamptz
language plpgsql stable as $$
begin
  return t::timestamptz;
exception when others then
  return null;
end $$;
revoke execute on function public.try_timestamptz(text) from public;

create table public.analytics_rate (
  source text not null,         -- 보낸 곳(IP). 한도 계산에만 쓰고 이벤트 표에는 남기지 않는다.
  hour timestamptz not null,    -- 한 시간 단위
  n int not null default 0,     -- 그 시간에 받은 줄 수(버린 것 포함)
  primary key (source, hour)
);
create index analytics_rate_hour on public.analytics_rate (hour);
alter table public.analytics_rate enable row level security;
revoke all on public.analytics_rate from public, anon, authenticated;

create or replace function public.track_events(events jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare
  allowed constant text[] := array[
    'first_open', 'login_shown', 'login_choice', 'email_code_sent', 'login_done', 'login_failed',
    'home_ready', 'app_open', 'transaction_added', 'import_done', 'invite_created', 'invite_accepted'];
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

revoke execute on function public.track_events(jsonb) from public;
grant execute on function public.track_events(jsonb) to anon, authenticated;

-- 관리자 퍼널: 재방문을 기기 현지 날짜로 센다(0번 마이그레이션의 admin_funnel 을 바꾼다).
create or replace function public.admin_funnel(since timestamptz default now() - interval '30 days')
returns table (step text, devices bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_app_admin();
  return query
  with cohort as (
    select f.device_id, min(f.occurred_at) as first_at,
           -- 첫 실행 때의 시간대(없으면 null: 옛 앱)
           (array_agg(f.tz_offset_min order by f.occurred_at))[1] as tz
    from analytics_events f where f.name = 'first_open' group by f.device_id
    having min(f.occurred_at) >= since
  ),
  ev as (
    select e.device_id, e.name, e.props, e.occurred_at, c.first_at, c.tz,
           (c.first_at + make_interval(mins => coalesce(c.tz, 0)))::date as first_day,
           (e.occurred_at + make_interval(mins => coalesce(e.tz_offset_min, c.tz, 0)))::date as local_day
    from analytics_events e join cohort c using (device_id)
  ),
  per as (
    select c.device_id,
      bool_or(ev.name = 'login_shown') as shown,
      bool_or(ev.name = 'login_choice' and ev.props->>'method' = 'skip') as skipped,
      bool_or(ev.name = 'login_choice' and ev.props->>'method' <> 'skip') as chose_login,
      bool_or(ev.name = 'login_done') as logged_in,
      bool_or(ev.name = 'home_ready') as home,
      bool_or(ev.name = 'transaction_added') as first_txn,
      count(*) filter (where ev.name = 'transaction_added' and ev.occurred_at < c.first_at + interval '7 days') >= 5 as activated,
      bool_or(ev.name = 'app_open' and case
        when c.tz is not null then ev.local_day = ev.first_day + 1
        else ev.occurred_at >= c.first_at + interval '6 hours' and ev.occurred_at < c.first_at + interval '48 hours' end) as day1,
      bool_or(ev.name = 'app_open' and ev.occurred_at >= c.first_at + interval '6 days' and ev.occurred_at < c.first_at + interval '8 days') as day7,
      bool_or(ev.name = 'invite_created') as invited,
      bool_or(ev.name = 'invite_accepted') as joined
    from cohort c left join ev using (device_id)
    group by c.device_id
  )
  select s.step, s.devices from (
    select 1 as o, '1 첫 실행'::text as step, count(*) as devices from per
    union all select 2, '2 로그인 화면', count(*) filter (where shown) from per
    union all select 3, '3a 로그인 고름', count(*) filter (where chose_login) from per
    union all select 4, '3b 로그인 없이 쓰기', count(*) filter (where skipped) from per
    union all select 5, '4 로그인 성공', count(*) filter (where logged_in) from per
    union all select 6, '5 첫 화면', count(*) filter (where home) from per
    union all select 7, '6 첫 거래', count(*) filter (where first_txn) from per
    union all select 8, '7 활성(7일 안 5건)', count(*) filter (where activated) from per
    union all select 9, '8 다음 날 재방문', count(*) filter (where day1) from per
    union all select 10, '9 7일째 재방문', count(*) filter (where day7) from per
    union all select 11, '10 가족 초대 만듦', count(*) filter (where invited) from per
    union all select 12, '11 초대로 들어옴', count(*) filter (where joined) from per
  ) s order by s.o;
end $$;
