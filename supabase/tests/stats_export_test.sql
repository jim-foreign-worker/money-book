-- 대시보드에 넘기는 합계(stats_export). stats_test.sql 다음에 같은 DB 에서 돈다(A=관리자).
\set ON_ERROR_STOP on
create function pg_temp.as_user(u text) returns void language sql as
 $$ select set_config('request.jwt.claim.sub', u, false); $$;
create function pg_temp.expect_fail(q text, why text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK (거부됨): %', why; return; end;
  raise exception 'FAIL: 허용되면 안 됨: %', why;
end $$;
create function pg_temp.expect(cond boolean, why text) returns void language plpgsql as $$
begin if cond is not true then raise exception 'FAIL: %', why; end if; raise notice 'OK: %', why; end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set role anon;
select pg_temp.as_user('');
select pg_temp.expect_fail($$select stats_export(current_date - 30, current_date)$$, 'anon 이 합계 읽기');
set role authenticated;
select pg_temp.as_user('a0a0a0a0-0000-0000-0000-000000000000');
select pg_temp.expect_fail($$select stats_export(current_date - 30, current_date)$$, '관리자도 직접은 못 부른다(service_role 만)');
reset role;

begin;
delete from analytics_events;
-- 새 이벤트 세 개를 받는다. 통계를 보내는 앱은 로그인하지 않았을 수 있다.
set role anon;
select pg_temp.as_user('');
select pg_temp.expect(track_events(jsonb_build_array(
  jsonb_build_object('device_id','f1f1f1f1-0000-0000-0000-000000000000','name','install_source','props','{"source":"cafe","campaign":"jan"}'::jsonb,'at',to_char(now() at time zone 'utc','YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  jsonb_build_object('device_id','f1f1f1f1-0000-0000-0000-000000000000','name','heard_from','props','{"answer":"friend"}'::jsonb,'at',to_char(now() at time zone 'utc','YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  jsonb_build_object('device_id','f1f1f1f1-0000-0000-0000-000000000000','name','feature_used','props','{"feature":"budget"}'::jsonb,'at',to_char(now() at time zone 'utc','YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  jsonb_build_object('device_id','f1f1f1f1-0000-0000-0000-000000000000','name','feature_used','props','{"feature":"홍길동 010-1234"}'::jsonb,'at',to_char(now() at time zone 'utc','YYYY-MM-DD"T"HH24:MI:SS"Z"'))
)) = 4, '새 이벤트를 받는다');
reset role;
insert into analytics_events (device_id, name, props, platform, lang, app_version, occurred_at, tz_offset_min)
select ('eeeeeeee-0000-0000-0000-00000000000' || k)::uuid, n, p::jsonb, pf, 'ko', v, now() - a, 540 from (values
  (1, 'first_open', '{}', 'ios', '1.0.4', interval '40 days'), (1, 'login_done', '{}', 'ios', '1.0.4', interval '40 days'),
  (1, 'home_ready', '{}', 'ios', '1.0.4', interval '40 days'), (1, 'transaction_added', '{"source":"quick"}', 'ios', '1.0.4', interval '40 days'),
  (1, 'app_open', '{}', 'ios', '1.0.4', interval '39 days'), (1, 'app_open', '{}', 'ios', '1.0.4', interval '33 days'), (1, 'app_open', '{}', 'ios', '1.0.5', interval '10 days'),
  (2, 'first_open', '{}', 'android', '', interval '40 days'), (2, 'app_open', '{}', 'android', '', interval '40 days'),
  (3, 'first_open', '{}', 'ios', '1.0.5', interval '1 second'), (3, 'app_open', '{}', 'ios', '1.0.5', interval '1 second'),
  (3, 'app_open', '{}', 'ios', '1.0.5', interval '2 seconds')) v(k, n, p, pf, v, a);

create temp table rows as select r.* from jsonb_to_recordset(
  stats_export(((now() at time zone 'Asia/Seoul')::date - 60), (now() at time zone 'Asia/Seoul')::date)) r(day date, metric text, dim text, key text, value bigint);
create temp table t as select (now() at time zone 'Asia/Seoul')::date as today, ((now() - interval '40 days') at time zone 'Asia/Seoul')::date as old;
create function pg_temp.v(d date, m text, di text, k text) returns bigint language sql as
 $$ select value from rows where day = d and metric = m and dim = di and key = k $$;

select pg_temp.expect((select pg_temp.v(old, 'new_devices', 'all', 'all') = 2 and pg_temp.v(old, 'new_devices', 'platform', 'ios') = 1
  and pg_temp.v(old, 'new_devices', 'app_version', 'unknown') = 1 from t), '새 기기: 전체와 기준별');
select pg_temp.expect((select pg_temp.v(old, 'funnel_login', 'all', 'all') = 1 and pg_temp.v(old, 'funnel_home', 'all', 'all') = 1
  and pg_temp.v(old, 'funnel_first_txn', 'all', 'all') = 1 and pg_temp.v(old, 'funnel_activated', 'all', 'all') = 0 from t), '단계별 기기 수(0 도 나온다)');
select pg_temp.expect((select pg_temp.v(today, 'active_devices', 'all', 'all') = 1 from t), '하루에 여러 번 열어도 한 대');
select pg_temp.expect((select pg_temp.v(old, 'txn_source', 'source', 'quick') = 1 from t), '거래 입력 경로');
select pg_temp.expect((select pg_temp.v(today, 'install_source', 'source', 'cafe') = 1 and pg_temp.v(today, 'heard_from', 'source', 'friend') = 1
  and pg_temp.v(today, 'feature', 'source', 'budget') = 1 from t), '새 이벤트 세 개의 합계');
select pg_temp.expect((select pg_temp.v(today, 'feature', 'source', 'other') = 1 from t), '형식이 다른 구분값은 other 로');
select pg_temp.expect((select count(*) = 0 from rows where day < (select today - 60 from t) or day > (select today from t)), '기간 밖의 날짜는 없다');
select pg_temp.expect((select count(*) = count(distinct (day, metric, dim, key)) from rows), '같은 줄이 두 번 나오지 않는다');

-- 개인정보: 줄마다 정한 다섯 항목만, 구분값에 기기 id 나 적은 글이 없다.
select pg_temp.expect((select bool_and((select array_agg(k order by k) from jsonb_object_keys(x) k) = array['day','dim','key','metric','value'])
  from jsonb_array_elements(stats_export(current_date - 60, current_date)) x), '정한 항목만 나간다');
select pg_temp.expect(stats_export(current_date - 60, current_date)::text !~ 'eeeeeeee|f1f1f1f1|[가-힣]|[0-9a-f]{8}-[0-9a-f]{4}-', '기기 id·적은 글이 없다');

-- 관리자 화면과 같은 값.
set role authenticated;
select pg_temp.as_user('a0a0a0a0-0000-0000-0000-000000000000');
create temp table ret as select * from admin_retention(8);
create temp table act as select * from admin_weekly_active(8);
create temp table counts as select * from admin_event_counts();
reset role;
select pg_temp.expect((select count(*) > 0 and bool_and(
    (pg_temp.v(week, 'cohort_d1', 'all', 'all'), pg_temp.v(week, 'cohort_d1_base', 'all', 'all'), pg_temp.v(week, 'cohort_d7', 'all', 'all'),
     pg_temp.v(week, 'cohort_d7_base', 'all', 'all'), pg_temp.v(week, 'cohort_d30', 'all', 'all'), pg_temp.v(week, 'cohort_d30_base', 'all', 'all'))
    = (d1, d1_base, d7, d7_base, d30, d30_base)) from ret), '재방문이 관리자 화면과 같다');
select pg_temp.expect((select sum(d30) = 1 and sum(d30_base) = 2 from ret), '비교한 값이 비어 있지 않다');
select pg_temp.expect((select bool_and(coalesce(pg_temp.v(week, 'weekly_active_books', 'all', 'all'), 0) = books
  and coalesce(pg_temp.v(week, 'weekly_active_devices', 'all', 'all'), 0) = devices) and sum(books) > 0 from act), '주간 활성이 관리자 화면과 같다');
select pg_temp.expect(exists (select 1 from counts where name = 'heard_from' and detail = 'friend')
  and exists (select 1 from counts where name = 'feature_used' and detail = 'budget'), '관리자 개수에 답과 기능이 보인다');
rollback;
\echo ALL STATS EXPORT TESTS PASSED
