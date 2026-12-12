-- 사용 통계(자체 수집). 첫 사용 퍼널·재방문·가족 초대를 본다.
-- - 사람과 잇지 않는다: 계정 id·이메일 없이, 앱이 만든 무작위 기기 id(device_id)만 남긴다. 광고 id 도 쓰지 않는다.
-- - 값은 남기지 않는다: 금액·메모·분류·계좌 이름 없이 "언제 무엇을 했는지"와 짧은 구분값(입력 경로 등)만.
-- - 자녀 계정, '사용 통계 보내기'를 끈 기기는 앱이 보내지 않는다.
-- - 앱은 track_events 로만 쓴다(로그인 안 한 사람도). 표를 직접 읽고 쓸 수 없다. 보는 것은 관리자 함수로만.

create table public.analytics_events (
  id bigint generated always as identity primary key,
  device_id uuid not null,
  name text not null,
  props jsonb not null default '{}',
  platform text not null default '',
  lang text not null default '',
  app_version text not null default '',
  occurred_at timestamptz not null,
  received_at timestamptz not null default now()
);
create index analytics_events_name_time on public.analytics_events (name, occurred_at);
create index analytics_events_device_time on public.analytics_events (device_id, occurred_at);

alter table public.analytics_events enable row level security;
revoke all on public.analytics_events from public, anon, authenticated;

-- 앱이 모아 둔 이벤트를 한 번에 보낸다. 돌려주는 값: 저장한 개수.
-- events: [{"device_id": uuid, "name": "first_open", "props": {...}, "platform": "ios", "lang": "ko", "app_version": "1.0.0", "at": "2026-12-12T00:00:00Z"}]
-- 모르는 이름·형식이 틀린 줄은 조용히 버린다(오래된 앱이 보내도 앱이 멈추지 않게).
create function public.track_events(events jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare
  allowed constant text[] := array[
    'first_open', 'login_shown', 'login_choice', 'email_code_sent', 'login_done', 'login_failed',
    'home_ready', 'app_open', 'transaction_added', 'import_done', 'invite_created', 'invite_accepted'];
  n int;
begin
  if jsonb_typeof(events) is distinct from 'array' then raise exception 'events must be an array'; end if;
  if jsonb_array_length(events) > 50 then raise exception 'too many events'; end if;
  insert into analytics_events (device_id, name, props, platform, lang, app_version, occurred_at)
    select (e->>'device_id')::uuid,
           e->>'name',
           coalesce(e->'props', '{}'),
           left(coalesce(e->>'platform', ''), 20),
           left(coalesce(e->>'lang', ''), 10),
           left(coalesce(e->>'app_version', ''), 20),
           -- 기기 시계가 틀려도 받은 때 근처로 둔다(30일 전 ~ 지금).
           least(greatest(coalesce((e->>'at')::timestamptz, now()), now() - interval '30 days'), now())
    from jsonb_array_elements(events) e
    where jsonb_typeof(e) = 'object'
      and coalesce(e->>'device_id', '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      and e->>'name' = any (allowed)
      and jsonb_typeof(coalesce(e->'props', '{}')) = 'object'
      and length(coalesce(e->'props', '{}')::text) <= 300
      and coalesce(e->>'at', '') ~ '^\d{4}-\d{2}-\d{2}T[0-9:.]+(Z|[+-]\d{2}:?\d{2})?$';
  get diagnostics n = row_count;
  return n;
end $$;

-- 관리자: 첫 사용 퍼널. since 이후에 처음 연 기기들을 따라간다.
-- 단계별 기기 수. 첫 거래·활성(7일 안에 거래 5건)·재방문(첫날 다음 날/7일째 즈음 다시 엶)은 여기서 계산한다.
create function public.admin_funnel(since timestamptz default now() - interval '30 days')
returns table (step text, devices bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_app_admin();
  return query
  with cohort as (
    select device_id, min(occurred_at) as first_at
    from analytics_events where name = 'first_open' group by device_id
    having min(occurred_at) >= since
  ),
  ev as (
    select e.device_id, e.name, e.props, e.occurred_at, c.first_at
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
      bool_or(ev.name = 'app_open' and ev.occurred_at::date = (c.first_at + interval '1 day')::date) as day1,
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

-- 관리자: 이벤트 이름·구분값별 개수(첫 거래 입력 경로, 로그인 방법, 실패 단계 등).
create function public.admin_event_counts(since timestamptz default now() - interval '30 days')
returns table (name text, detail text, events bigint, devices bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_app_admin();
  return query
    select e.name, coalesce(e.props->>'method', e.props->>'source', e.props->>'stage', ''), count(*), count(distinct e.device_id)
    from analytics_events e where e.occurred_at >= since
    group by 1, 2 order by 1, 2;
end $$;

revoke execute on function public.track_events(jsonb), public.admin_funnel(timestamptz), public.admin_event_counts(timestamptz)
  from public;
grant execute on function public.track_events(jsonb) to anon, authenticated;
grant execute on function public.admin_funnel(timestamptz), public.admin_event_counts(timestamptz) to authenticated;
revoke execute on function public.admin_funnel(timestamptz), public.admin_event_counts(timestamptz) from anon;
