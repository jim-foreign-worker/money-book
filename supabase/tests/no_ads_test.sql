-- 광고 없음 권한 테스트. admin_test.sql 다음에 같은 DB 에서 돈다(A=관리자, N=일반).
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

set role authenticated;
select pg_temp.as_user('c3c3c3c3-0000-0000-0000-000000000000');
select pg_temp.expect(not my_no_ads(), '처음엔 광고 있음');
select pg_temp.expect_fail($$select admin_set_no_ads('normal@example.com', true)$$, '일반 사용자가 스스로 광고 끄기');
select pg_temp.expect_fail($$select * from admin_no_ads_list()$$, '일반 사용자가 목록');
select pg_temp.expect_fail($$insert into entitlements (user_id, entitlement) values ('c3c3c3c3-0000-0000-0000-000000000000', 'no_ads')$$, '권한 표에 직접 쓰기');

select pg_temp.as_user('a0a0a0a0-0000-0000-0000-000000000000');
select pg_temp.expect(admin_set_no_ads(' Normal@Example.com ', true), '관리자가 켜기(대소문자·공백 무시)');
select pg_temp.expect(admin_set_no_ads('normal@example.com', true), '두 번 켜도 됨');
select pg_temp.expect((select count(*) from admin_no_ads_list() where email = 'normal@example.com' and store = 'admin') = 1, '목록에 보임');
select pg_temp.expect_fail($$select admin_set_no_ads('nobody@example.com', true)$$, '없는 이메일');

select pg_temp.as_user('c3c3c3c3-0000-0000-0000-000000000000');
select pg_temp.expect(my_no_ads(), '켠 뒤 광고 없음');

select pg_temp.as_user('a0a0a0a0-0000-0000-0000-000000000000');
select pg_temp.expect(not admin_set_no_ads('normal@example.com', false), '관리자가 끄기');
select pg_temp.as_user('c3c3c3c3-0000-0000-0000-000000000000');
select pg_temp.expect(not my_no_ads(), '끈 뒤 광고 있음');

-- 산 구독(스토어 행)은 관리자가 끄지 못한다.
reset role;
insert into entitlements (user_id, entitlement, expires_at, store)
  values ('c3c3c3c3-0000-0000-0000-000000000000', 'no_ads', now() + interval '30 days', 'app_store');
set role authenticated;
select pg_temp.as_user('a0a0a0a0-0000-0000-0000-000000000000');
select pg_temp.expect(admin_set_no_ads('normal@example.com', false), '관리자가 꺼도 산 구독은 그대로');
select pg_temp.expect(admin_set_no_ads('normal@example.com', true), '산 구독 위에 켜기는 그대로 둠');
select pg_temp.expect((select store from admin_no_ads_list() where email = 'normal@example.com') = 'app_store', '구독 행이 관리자 행으로 바뀌지 않음');
reset role;
select 'ALL NO_ADS TESTS PASSED';
