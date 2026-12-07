-- 쿠폰 관리 화면용 함수 테스트. coupon_test.sql 다음에 같은 DB 에서 돈다.
-- 사용자: A(관리자), N(일반)
\set ON_ERROR_STOP on
insert into auth.users (id, email) values
 ('a0a0a0a0-0000-0000-0000-000000000000','admin@example.com'),('c3c3c3c3-0000-0000-0000-000000000000','normal@example.com');
insert into app_admins (user_id) values ('a0a0a0a0-0000-0000-0000-000000000000');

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

set role authenticated;
select pg_temp.as_user('c3c3c3c3-0000-0000-0000-000000000000');
select pg_temp.expect(not is_app_admin(), '일반 사용자는 관리자 아님');
select pg_temp.expect_fail($$select * from admin_coupons()$$, '일반 사용자가 쿠폰 목록');
select pg_temp.expect_fail($$select * from admin_new_coupons(1)$$, '일반 사용자가 쿠폰 만들기');
select pg_temp.expect_fail($$select admin_stop_coupon('ONEMONTHTEST')$$, '일반 사용자가 쿠폰 막기');
select pg_temp.expect_fail($$select admin_give_premium('normal@example.com', 12)$$, '일반 사용자가 스스로 지급');
select pg_temp.expect_fail($$select * from admin_recent_grants()$$, '일반 사용자가 지급 내역');
select pg_temp.expect_fail($$select * from app_admins$$, '관리자 명단 읽기');
select pg_temp.expect_fail($$insert into app_admins values ('c3c3c3c3-0000-0000-0000-000000000000')$$, '스스로 관리자 되기');
select pg_temp.expect_fail($$select require_app_admin()$$, '내부 확인 함수 직접 부르기');

select pg_temp.as_user('a0a0a0a0-0000-0000-0000-000000000000');
select pg_temp.expect(is_app_admin(), '관리자');
create temp table made2 as select * from admin_new_coupons(2, 3, 1, 30, '관리 화면') c;
select pg_temp.expect((select count(*) from made2) = 3, '관리자가 쿠폰 3장');
select pg_temp.expect((select count(*) from admin_coupons() where note = '관리 화면' and months = 2 and code ~ '^.{4}-.{4}-.{4}$') = 3, '목록에 보임(XXXX-XXXX-XXXX)');
select admin_stop_coupon(lower((select c from made2 limit 1)));
select pg_temp.expect((select expires_at <= now() from admin_coupons() where code = (select c from made2 limit 1)), '쿠폰 막기');
select pg_temp.expect(admin_give_premium('NORMAL@example.com', 1, '보상') > now(), '관리자 직접 지급');
select pg_temp.expect((select count(*) from admin_recent_grants() where email = 'normal@example.com' and source = 'admin') = 1, '지급 내역에 이메일·출처');

select pg_temp.as_user('c3c3c3c3-0000-0000-0000-000000000000');
select pg_temp.expect_fail(format($$select redeem_coupon(%L)$$, (select c from made2 limit 1)), '막은 쿠폰은 못 씀');
reset role;
select 'ALL ADMIN TESTS PASSED';
