-- 쿠폰·관리자 지급 테스트. 다른 테스트 다음에 같은 DB 에서 돈다(별도 사용자).
-- 사용자: X(쿠폰 쓰는 사람), Y(다른 사람)
\set ON_ERROR_STOP on
insert into auth.users (id, email) values
 ('a1a1a1a1-0000-0000-0000-000000000000','x@example.com'),('b2b2b2b2-0000-0000-0000-000000000000','y@example.com');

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

-- 관리자(postgres): 쿠폰 만들기
create temp table made as select * from admin_create_coupons(months => 3, how_many => 5, note => 'test') c;
grant select on made to authenticated;
select pg_temp.expect((select count(*) from made) = 5, '쿠폰 5개');
select pg_temp.expect((select bool_and(c ~ '^[A-HJKMNP-Z2-9]{4}-[A-HJKMNP-Z2-9]{4}-[A-HJKMNP-Z2-9]{4}$') from made), '코드 모양 XXXX-XXXX-XXXX, 헷갈리는 글자 없음');
insert into coupons (code, months, max_uses) values ('ONEMONTHTEST', 1, 100);
insert into coupons (code, months, expires_at) values ('EXPIREDCODE1', 1, now() - interval '1 day');

select pg_temp.expect(not has_entitlement('a1a1a1a1-0000-0000-0000-000000000000','premium'), '처음엔 Plus 아님');
set role authenticated;
select pg_temp.as_user('a1a1a1a1-0000-0000-0000-000000000000');
select pg_temp.expect_fail($$select has_entitlement('a1a1a1a1-0000-0000-0000-000000000000','premium')$$, '판단 함수 직접 부르기');
select pg_temp.expect_fail($$select * from coupons$$, '사용자가 쿠폰 목록 읽기');
select pg_temp.expect_fail($$select admin_create_coupons(12)$$, '사용자가 쿠폰 만들기');
select pg_temp.expect_fail($$select admin_grant_premium('x@example.com', 12)$$, '사용자가 스스로 지급');
select pg_temp.expect_fail($$select grant_premium_months('a1a1a1a1-0000-0000-0000-000000000000', 12, 'admin', null, '')$$, '내부 지급 함수 직접 부르기');
select pg_temp.expect_fail($$insert into premium_grants (user_id, source, months, starts_at, ends_at) values ('a1a1a1a1-0000-0000-0000-000000000000','admin',12,now(),now()+interval '1 year')$$, '기간 직접 넣기');
select pg_temp.expect_fail($$select redeem_coupon('NOPE-NOPE-NOPE')$$, '없는 쿠폰');
select pg_temp.expect_fail($$select redeem_coupon('EXPIREDCODE1')$$, '기한 지난 쿠폰');

-- 소문자·하이픈·빈칸 섞어 넣어도 된다
select redeem_coupon(lower(' ' || (select c from made limit 1) || ' '));
select pg_temp.expect((select ends_at::date from premium_grants where user_id = auth.uid()) = (now() + interval '3 months')::date, '3개월');
select pg_temp.expect_fail($$select redeem_coupon((select c from made limit 1))$$, '같은 쿠폰 두 번(1회용)');
do $$ begin perform redeem_coupon((select c from made limit 1)); exception when others then
  perform pg_temp.expect(sqlerrm = 'coupon already used', '1회용 쿠폰을 내가 다시 넣으면 "이미 쓴 쿠폰"'); return; end $$;
select redeem_coupon('onemonthtest');
select pg_temp.expect_fail($$select redeem_coupon('ONEMONTHTEST')$$, '여러 명 쿠폰도 한 사람은 한 번');
select pg_temp.expect((select max(ends_at)::date from premium_grants where user_id = auth.uid()) = (now() + interval '3 months' + interval '1 month')::date, '두 번째 쿠폰은 앞 기간 뒤에 이어 붙음');
select pg_temp.expect((select count(*) from premium_grants) = 2, '내 기간만 보인다');

select pg_temp.as_user('b2b2b2b2-0000-0000-0000-000000000000');
select pg_temp.expect((select count(*) from premium_grants) = 0, '남의 기간은 안 보인다');
select pg_temp.expect_fail($$select redeem_coupon((select c from made limit 1))$$, '남이 쓴 1회용 쿠폰');
do $$ begin perform redeem_coupon((select c from made limit 1)); exception when others then
  perform pg_temp.expect(sqlerrm = 'coupon is invalid or expired', '남이 쓴 1회용 쿠폰은 "맞지 않음"(누가 썼는지 알려 주지 않음)'); return; end $$;
select redeem_coupon('ONEMONTHTEST');
select pg_temp.expect((select count(*) from premium_grants) = 1, '여러 명 쿠폰은 다른 사람도 쓴다');

set role anon;
select pg_temp.as_user('');
select pg_temp.expect_fail($$select redeem_coupon('ONEMONTHTEST')$$, '로그인 안 하고 쿠폰');
select pg_temp.expect_fail($$select * from premium_grants$$, 'anon 이 기간 읽기');

reset role;
select pg_temp.expect(has_entitlement('a1a1a1a1-0000-0000-0000-000000000000','premium'), '쿠폰으로 Plus');
select pg_temp.expect(not has_entitlement('a1a1a1a1-0000-0000-0000-000000000000','family'), '쿠폰은 premium 에만');
select pg_temp.expect(admin_grant_premium('Y@example.com', 2, '보상')::date = (now() + interval '1 month' + interval '2 months')::date, '관리자 지급(이메일 대소문자 무시, 이어 붙임)');
select pg_temp.expect_fail($$select admin_grant_premium('nobody@example.com', 1)$$, '가입 안 한 이메일');
-- 스토어 구독이 끝나도 쿠폰 기간이 남으면 Plus
insert into entitlements values ('a1a1a1a1-0000-0000-0000-000000000000','premium',now() - interval '1 day','app_store');
select pg_temp.expect(has_entitlement('a1a1a1a1-0000-0000-0000-000000000000','premium'), '스토어 구독 끝나도 쿠폰 기간이면 Plus');
-- 탈퇴하면 기간도 지워진다
delete from auth.users where id = 'b2b2b2b2-0000-0000-0000-000000000000';
select pg_temp.expect((select count(*) from premium_grants where user_id = 'b2b2b2b2-0000-0000-0000-000000000000') = 0, '탈퇴하면 기간 삭제');
select 'ALL COUPON TESTS PASSED';
