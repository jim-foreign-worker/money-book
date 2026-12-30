-- 관리자 통계 화면(website/src/admin.html)용. 새로 모으는 정보는 없고, 이미 있는 것에서 합계만 돌려준다.
-- 주는 한국 시각 월요일에 시작한다.

-- 처음 연 주별 재방문. *_base 는 그날까지 충분히 지난 기기 수다: 어제 처음 연 기기가 30일 재방문율을 깎지 않게.
-- 다음 날·7일째는 admin_funnel 과 같은 기준, 30일째는 28~32일 사이에 연 적이 있는지로 본다.
create function public.admin_retention(weeks int default 12)
returns table (week date, devices bigint, d1_base bigint, d1 bigint, d7_base bigint, d7 bigint, d30_base bigint, d30 bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_app_admin();
  return query
  with cohort as (
    select f.device_id, min(f.occurred_at) as first_at,
           (array_agg(f.tz_offset_min order by f.occurred_at))[1] as tz
    from analytics_events f where f.name = 'first_open' group by f.device_id
  ),
  per as (
    select date_trunc('week', c.first_at at time zone 'Asia/Seoul')::date as wk, c.first_at,
      coalesce(bool_or(case
        when c.tz is not null then
          (e.occurred_at + make_interval(mins => coalesce(e.tz_offset_min, c.tz)::int))::date = (c.first_at + make_interval(mins => c.tz::int))::date + 1
        else e.occurred_at >= c.first_at + interval '6 hours' and e.occurred_at < c.first_at + interval '48 hours' end), false) as r1,
      coalesce(bool_or(e.occurred_at >= c.first_at + interval '6 days' and e.occurred_at < c.first_at + interval '8 days'), false) as r7,
      coalesce(bool_or(e.occurred_at >= c.first_at + interval '28 days' and e.occurred_at < c.first_at + interval '32 days'), false) as r30
    from cohort c left join analytics_events e on e.device_id = c.device_id and e.name = 'app_open'
    group by c.device_id, c.first_at, c.tz
  )
  select p.wk, count(*),
    count(*) filter (where p.first_at <= now() - interval '2 days'),
    count(*) filter (where p.first_at <= now() - interval '2 days' and p.r1),
    count(*) filter (where p.first_at <= now() - interval '8 days'),
    count(*) filter (where p.first_at <= now() - interval '8 days' and p.r7),
    count(*) filter (where p.first_at <= now() - interval '32 days'),
    count(*) filter (where p.first_at <= now() - interval '32 days' and p.r30)
  from per p
  where p.wk > date_trunc('week', now() at time zone 'Asia/Seoul')::date - 7 * least(greatest(weeks, 1), 60)
  group by p.wk order by p.wk desc;
end $$;

-- 주간 활성. books: 그 주에 사람이 거래를 1건 이상 적은 가계부 수(고정 지출의 자동 기록은 뺀다. 서버에 있는 가계부만).
-- devices: 그 주에 앱을 연 기기 수(로그인 없이 쓰는 기기 포함), new_devices: 그 주에 처음 연 기기 수.
create function public.admin_weekly_active(weeks int default 12)
returns table (week date, books bigint, devices bigint, new_devices bigint)
language plpgsql stable security definer set search_path = public as $$
declare
  first_week date := date_trunc('week', now() at time zone 'Asia/Seoul')::date - 7 * (least(greatest(weeks, 1), 60) - 1);
  since timestamptz := first_week::timestamp at time zone 'Asia/Seoul';
begin
  perform require_app_admin();
  return query
  with wk as (select first_week + 7 * i as w from generate_series(0, least(greatest(weeks, 1), 60) - 1) i),
  b as (
    select date_trunc('week', t.created_at at time zone 'Asia/Seoul')::date as w, count(distinct t.household_id) as n
    from transactions t where t.created_at >= since and t.recurring_key is null group by 1
  ),
  d as (
    select date_trunc('week', e.occurred_at at time zone 'Asia/Seoul')::date as w,
           count(distinct e.device_id) filter (where e.name = 'app_open') as n,
           count(distinct e.device_id) filter (where e.name = 'first_open') as fresh
    from analytics_events e where e.occurred_at >= since and e.name in ('app_open', 'first_open') group by 1
  )
  select wk.w, coalesce(b.n, 0), coalesce(d.n, 0), coalesce(d.fresh, 0)
  from wk left join b using (w) left join d using (w) order by wk.w desc;
end $$;

revoke execute on function public.admin_retention(int), public.admin_weekly_active(int) from public, anon;
grant execute on function public.admin_retention(int), public.admin_weekly_active(int) to authenticated;
