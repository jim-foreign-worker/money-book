-- 관리자 통계 화면용 계산. analytics_test.sql 다음에 같은 DB 에서 돈다(A=관리자).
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
grant execute on all functions in schema pg_temp to authenticated, anon;

-- 이 시험의 숫자만 보려고 비우고 시작한다(되돌린다).
begin;
delete from analytics_events;
insert into analytics_events (device_id, name, occurred_at, tz_offset_min)
select ('eeeeeeee-0000-0000-0000-00000000000' || k)::uuid, n, now() - a, 540 from (values
  (1, 'first_open', interval '40 days'), (1, 'app_open', interval '39 days'), (1, 'app_open', interval '33 days'), (1, 'app_open', interval '10 days'),
  (2, 'first_open', interval '40 days'), (2, 'app_open', interval '40 days'),
  (3, 'first_open', interval '1 hour'), (3, 'app_open', interval '1 hour')) v(k, n, a);

set role anon;
select pg_temp.as_user('');
select pg_temp.expect_fail($$select * from admin_retention()$$, 'anon 이 재방문율 보기');
select pg_temp.expect_fail($$select * from admin_weekly_active()$$, 'anon 이 주간 활성 보기');
set role authenticated;
select pg_temp.as_user('c3c3c3c3-0000-0000-0000-000000000000');
select pg_temp.expect_fail($$select * from admin_retention()$$, '일반 사용자가 재방문율 보기');
select pg_temp.expect_fail($$select * from admin_weekly_active()$$, '일반 사용자가 주간 활성 보기');

select pg_temp.as_user('a0a0a0a0-0000-0000-0000-000000000000');
select pg_temp.expect((select row(devices, d1_base, d1, d7_base, d7, d30_base, d30) = row(2::bigint, 2::bigint, 1::bigint, 2::bigint, 1::bigint, 2::bigint, 1::bigint)
  from admin_retention(12) order by week limit 1), '40일 전 두 대: 한 대만 다음 날·7일째·30일째에 다시 엶');
select pg_temp.expect((select row(devices, d1_base, d7_base, d30_base) = row(1::bigint, 0::bigint, 0::bigint, 0::bigint)
  from admin_retention(12) order by week desc limit 1), '방금 연 기기는 아직 비율에 넣지 않는다');
select pg_temp.expect((select count(*) from admin_retention(2)) = 1, '고른 기간의 주만');
select pg_temp.expect((select count(*) from admin_weekly_active(5)) = 5, '기록이 없는 주도 0 으로 나온다');
select pg_temp.expect((select row(devices, new_devices) = row(1::bigint, 1::bigint) from admin_weekly_active(1)), '이번 주에 연 기기와 새 기기');

-- 주간 활성 가계부: 고정 지출이 자동으로 적은 거래만 있으면 세지 않는다.
reset role;
select set_config('t.books', (select books::text from (select count(distinct household_id) as books from transactions
  where recurring_key is null and created_at >= date_trunc('week', now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul') x), false);
set role authenticated;
select pg_temp.expect((select books from admin_weekly_active(1)) = current_setting('t.books')::bigint and current_setting('t.books')::int > 0, '이번 주에 적은 가계부 수');
reset role;
alter table transactions disable trigger user;
update transactions set recurring_key = 'auto-' || id;
set role authenticated;
select pg_temp.expect((select books from admin_weekly_active(1)) = 0, '자동 기록만 있는 가계부는 빼기');
reset role;
rollback;
\echo ALL STATS TESTS PASSED
