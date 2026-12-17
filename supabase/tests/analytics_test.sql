-- 사용 통계(자체 수집) 테스트. admin_test.sql 다음에 같은 DB 에서 돈다(A=관리자, N=일반).
\set ON_ERROR_STOP on
create function pg_temp.as_user(u text) returns void language sql as
 $$ select set_config('request.jwt.claim.sub', u, false); $$;
create function pg_temp.expect_fail(q text, why text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK (거부됨): %', why; return; end;
  raise exception 'FAIL: 허용되면 안 됨: %', why;
end $$;
create function pg_temp.expect(cond boolean, why text) returns void language plpgsql as $$
begin if not cond then raise exception 'FAIL: %', why; end if; raise notice 'OK: %', why; end $$;
-- 시각: 열흘 전 0시(UTC) + 분. 날짜를 박아 두면 30일 뒤 저장 시각이 당겨져 시험이 깨진다.
create function pg_temp.t(minutes int) returns text language sql as
 $$ select to_char((date_trunc('day', now() at time zone 'utc') - interval '10 days' + make_interval(mins => minutes)), 'YYYY-MM-DD"T"HH24:MI:SS"Z"') $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- 로그인 안 한 앱(anon)도 보낼 수 있다. 모르는 이름·틀린 기기 id·큰 값은 버린다.
set role anon;
select pg_temp.as_user('');
select pg_temp.expect(track_events(jsonb_build_array(
  jsonb_build_object('device_id','d1d1d1d1-0000-0000-0000-000000000000','name','first_open','props','{}'::jsonb,'platform','ios','lang','ko','app_version','1.0.0','at',pg_temp.t(0)),
  jsonb_build_object('device_id','d1d1d1d1-0000-0000-0000-000000000000','name','login_shown','at',pg_temp.t(1)),
  jsonb_build_object('device_id','d1d1d1d1-0000-0000-0000-000000000000','name','login_choice','props','{"method":"skip"}'::jsonb,'at',pg_temp.t(2)),
  jsonb_build_object('device_id','d1d1d1d1-0000-0000-0000-000000000000','name','hack','at',pg_temp.t(2)),
  jsonb_build_object('device_id','not-a-uuid','name','first_open','at',pg_temp.t(2)),
  jsonb_build_object('device_id','d1d1d1d1-0000-0000-0000-000000000000','name','app_open','props',jsonb_build_object('x',repeat('a',400)),'at',pg_temp.t(2)),
  'not an object'::text
)) = 3, '알맞은 3줄만 저장');
select pg_temp.expect_fail($$select count(*) from analytics_events$$, 'anon 이 표를 읽기');
select pg_temp.expect_fail($$insert into analytics_events (device_id, name, occurred_at) values (gen_random_uuid(), 'first_open', now())$$, 'anon 이 표에 직접 쓰기');
select pg_temp.expect_fail($$select * from admin_funnel()$$, 'anon 이 퍼널 보기');
select pg_temp.expect_fail($$select track_events((select jsonb_agg(x) from generate_series(1, 51) x))$$, '한 번에 51개');

-- 로그인한 사람도 보낸다(첫 거래 6건, 다음 날 재방문).
set role authenticated;
select pg_temp.as_user('c3c3c3c3-0000-0000-0000-000000000000');
select pg_temp.expect(track_events((
  select jsonb_agg(jsonb_build_object('device_id','d2d2d2d2-0000-0000-0000-000000000000','name',n,'props',p::jsonb,'at',pg_temp.t(m)))
  from (values
    ('first_open','{}',0),('login_choice','{"method":"email"}',1),
    ('login_done','{"method":"email"}',2),('home_ready','{}',3),
    ('transaction_added','{"source":"quick"}',4),('transaction_added','{"source":"quick"}',5),
    ('transaction_added','{"source":"manual"}',6),('transaction_added','{"source":"receipt"}',1440),
    ('transaction_added','{"source":"message"}',2880),('app_open','{}',1440 + 540)
  ) v(n,p,m))) = 10, '로그인한 사람 10줄');
select pg_temp.expect(track_events(jsonb_build_array(jsonb_build_object('device_id','d3d3d3d3-0000-0000-0000-000000000000','name','app_open','at','2000-01-01T00:00:00Z'))) = 1,
  '기기 시계가 먼 과거여도 받는다');
select pg_temp.expect_fail($$select count(*) from analytics_events$$, '일반 사용자가 표 읽기');
select pg_temp.expect_fail($$select * from admin_funnel()$$, '일반 사용자가 퍼널 보기');
select pg_temp.expect_fail($$select * from admin_event_counts()$$, '일반 사용자가 개수 보기');

-- 관리자: 퍼널. 기기 시계가 미래·먼 과거여도 저장 시각은 받은 때 근처로 맞춘다.
select pg_temp.as_user('a0a0a0a0-0000-0000-0000-000000000000');
select pg_temp.expect((select devices from admin_funnel(now() - interval '20 days') where step = '1 첫 실행') = 2, '첫 실행 2대');
select pg_temp.expect((select devices from admin_funnel(now() - interval '20 days') where step = '3b 로그인 없이 쓰기') = 1, '로그인 없이 1대');
select pg_temp.expect((select devices from admin_funnel(now() - interval '20 days') where step = '4 로그인 성공') = 1, '로그인 1대');
select pg_temp.expect((select devices from admin_funnel(now() - interval '20 days') where step = '6 첫 거래') = 1, '첫 거래 1대');
select pg_temp.expect((select devices from admin_funnel(now() - interval '20 days') where step = '7 활성(7일 안 5건)') = 1, '활성 1대');
select pg_temp.expect((select devices from admin_funnel(now() - interval '20 days') where step = '8 다음 날 재방문') = 1, '다음 날 재방문 1대');
select pg_temp.expect((select events from admin_event_counts(now() - interval '20 days') where name = 'transaction_added' and detail = 'quick') = 2, '입력 경로별 개수');
reset role;
select pg_temp.expect((select count(*) from analytics_events) = 14, '모두 14줄');
select pg_temp.expect((select occurred_at from analytics_events where device_id = 'd3d3d3d3-0000-0000-0000-000000000000') > now() - interval '31 days', '먼 과거 시각을 당겼음');

-- 호출 제한: 같은 IP 는 한 시간에 1,000줄까지. 넘으면 조용히 0(오류 아님, 앱이 같은 묶음을 다시 보내지 않게).
set role anon;
select set_config('request.headers', '{"x-forwarded-for": "203.0.113.7, 10.0.0.1"}', false);
create temp table batch50 as select (
  select jsonb_agg(jsonb_build_object('device_id','d4d4d4d4-0000-0000-0000-000000000000','name','app_open','at',pg_temp.t(i)))
  from generate_series(1, 50) i) as b;
grant select on batch50 to anon;
select pg_temp.expect((select sum(track_events((select b from batch50))) from generate_series(1, 20)) = 1000, '한 시간 1,000줄까지는 받는다');
select pg_temp.expect(track_events((select b from batch50)) = 0, '1,000줄을 넘으면 0(버림)');
select set_config('request.headers', '{"x-forwarded-for": "198.51.100.9"}', false);
select pg_temp.expect(track_events((select b from batch50)) = 50, '다른 IP 는 따로 센다');
select set_config('request.headers', '', false);
reset role;
select pg_temp.expect((select count(*) from analytics_events where device_id = 'd4d4d4d4-0000-0000-0000-000000000000') = 1050, '버린 묶음은 저장 안 함');
select pg_temp.expect((select n from analytics_rate where source = '203.0.113.7') = 1050, '버린 것도 센다');
select pg_temp.expect_fail($$set role anon; select count(*) from analytics_rate$$, 'anon 이 한도 표 읽기');
reset role;

-- 날짜 값이 틀린 줄은 그 줄만 버린다(묶음 전체가 오류가 나 앱 대기열이 막히지 않게).
set role anon;
select pg_temp.expect(track_events(jsonb_build_array(
  jsonb_build_object('device_id','d5d5d5d5-0000-0000-0000-000000000000','name','first_open','tz',540,'at',pg_temp.t(0)),
  jsonb_build_object('device_id','d5d5d5d5-0000-0000-0000-000000000000','name','app_open','tz',540,'at','2026-13-45T00:00:00Z')
)) = 1, '틀린 날짜 줄만 버림');
-- 한국(UTC+9): 첫 실행 09:00 KST, 다음 날 01:00 KST(= UTC 로는 같은 날 16:00)에 다시 엶 → 다음 날 재방문.
select pg_temp.expect(track_events(jsonb_build_array(
  jsonb_build_object('device_id','d5d5d5d5-0000-0000-0000-000000000000','name','app_open','tz',540,'at',pg_temp.t(16 * 60))
)) = 1, '시간대가 있는 재방문');
select pg_temp.expect(track_events(jsonb_build_array(
  jsonb_build_object('device_id','d6d6d6d6-0000-0000-0000-000000000000','name','first_open','tz',99999,'at',pg_temp.t(0))
)) = 1, '이상한 시간대는 비우고 받는다');
reset role;
select pg_temp.expect((select tz_offset_min from analytics_events where device_id = 'd5d5d5d5-0000-0000-0000-000000000000' and name = 'first_open') = 540, '시간대 저장');
select pg_temp.expect((select tz_offset_min from analytics_events where device_id = 'd6d6d6d6-0000-0000-0000-000000000000') is null, '범위 밖 시간대는 null');
select pg_temp.as_user('a0a0a0a0-0000-0000-0000-000000000000');
set role authenticated;
select pg_temp.expect((select devices from admin_funnel(now() - interval '20 days') where step = '8 다음 날 재방문') = 2, '현지 날짜로 다음 날 재방문(옛 앱 1대 + 한국 1대)');
reset role;
\echo ALL ANALYTICS TESTS PASSED
