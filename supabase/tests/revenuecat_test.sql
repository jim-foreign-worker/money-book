-- 스토어 구독(RevenueCat 웹훅) 테스트. no_ads_test.sql 다음에 같은 DB 에서 돈다(N=일반 사용자).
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
grant execute on all functions in schema pg_temp to authenticated, anon, service_role;

-- 앞 테스트가 남긴 행을 치운다.
delete from entitlements where user_id = 'c3c3c3c3-0000-0000-0000-000000000000';
delete from premium_grants where user_id = 'c3c3c3c3-0000-0000-0000-000000000000';

-- 앱(로그인 사용자)은 rc_apply 를 부를 수 없다.
set role authenticated;
select pg_temp.as_user('c3c3c3c3-0000-0000-0000-000000000000');
select pg_temp.expect_fail($$select rc_apply('c3c3c3c3-0000-0000-0000-000000000000', '[{"entitlement":"premium","expires_at":null,"store":"app_store"}]')$$, '사용자가 스스로 Plus 주기');
select pg_temp.expect((my_plus()->>'premium')::boolean = false, '처음엔 Plus 아님');
reset role;

set role anon;
select pg_temp.expect_fail($$select my_plus()$$, '로그인 안 한 사람은 my_plus 못 부름');
reset role;

set role service_role;
select pg_temp.expect(not rc_apply('99999999-0000-0000-0000-000000000000', '[]'), '없는 사람은 건너뜀');
select pg_temp.expect_fail($$select rc_apply('c3c3c3c3-0000-0000-0000-000000000000', '{}')$$, '배열이 아니면 거부');
select pg_temp.expect(rc_apply('c3c3c3c3-0000-0000-0000-000000000000',
  jsonb_build_array(jsonb_build_object('entitlement', 'premium', 'expires_at', now() + interval '30 days', 'store', 'app_store'),
                    jsonb_build_object('entitlement', 'gold', 'expires_at', null, 'store', 'app_store'))), '구독 반영');
reset role;
select pg_temp.expect(not exists (select 1 from entitlements where entitlement = 'gold'), '모르는 권한은 무시');

set role authenticated;
select pg_temp.as_user('c3c3c3c3-0000-0000-0000-000000000000');
select pg_temp.expect((my_plus()->>'premium')::boolean, '구독 후 Plus');
select pg_temp.expect(my_plus()->>'premium_store' = 'app_store', '어느 스토어인지');
select pg_temp.expect((my_plus()->>'premium_until')::timestamptz > now() + interval '29 days', '끝나는 날');
select pg_temp.expect((my_plus()->>'no_ads')::boolean = false, 'Plus 와 광고 제거는 따로');
reset role;

-- 같은 상태를 다시 보내도 그대로(웹훅 재시도).
set role service_role;
select rc_apply('c3c3c3c3-0000-0000-0000-000000000000',
  jsonb_build_array(jsonb_build_object('entitlement', 'premium', 'expires_at', now() + interval '30 days', 'store', 'app_store')));
reset role;
select pg_temp.expect((select count(*) from entitlements where user_id = 'c3c3c3c3-0000-0000-0000-000000000000') = 1, '다시 보내도 한 행');

-- 끝난 구독: 행은 남지만 Plus 아님.
set role service_role;
select rc_apply('c3c3c3c3-0000-0000-0000-000000000000',
  jsonb_build_array(jsonb_build_object('entitlement', 'premium', 'expires_at', now() - interval '1 day', 'store', 'app_store')));
reset role;
set role authenticated;
select pg_temp.expect((my_plus()->>'premium')::boolean = false, '끝난 구독은 Plus 아님');
select pg_temp.expect(my_plus()->>'premium_store' is null, '끝난 구독은 스토어 표시 안 함');
reset role;

-- 관리자가 켠 광고 없음은 웹훅이 지우지도 바꾸지도 않는다.
insert into entitlements (user_id, entitlement, expires_at, store)
  values ('c3c3c3c3-0000-0000-0000-000000000000', 'no_ads', null, 'admin');
set role service_role;
select rc_apply('c3c3c3c3-0000-0000-0000-000000000000', '[]');
select rc_apply('c3c3c3c3-0000-0000-0000-000000000000',
  jsonb_build_array(jsonb_build_object('entitlement', 'no_ads', 'expires_at', now() + interval '30 days', 'store', 'play_store')));
reset role;
select pg_temp.expect((select store from entitlements where user_id = 'c3c3c3c3-0000-0000-0000-000000000000' and entitlement = 'no_ads') = 'admin', '관리자 행은 그대로');
select pg_temp.expect(not exists (select 1 from entitlements where user_id = 'c3c3c3c3-0000-0000-0000-000000000000' and entitlement = 'premium'), 'RevenueCat 에서 사라진 권한은 지움(환불)');

-- 평생 구매와 쿠폰이 겹치면 늦은 쪽(평생).
insert into premium_grants (user_id, source, months, starts_at, ends_at)
  values ('c3c3c3c3-0000-0000-0000-000000000000', 'admin', 1, now() - interval '1 day', now() + interval '20 days');
set role authenticated;
select pg_temp.expect((my_plus()->>'premium')::boolean and my_plus()->>'premium_store' is null, '쿠폰 Plus 는 스토어 없음');
reset role;
set role service_role;
select rc_apply('c3c3c3c3-0000-0000-0000-000000000000',
  jsonb_build_array(jsonb_build_object('entitlement', 'premium', 'expires_at', null, 'store', 'play_store')));
reset role;
set role authenticated;
select pg_temp.expect(my_plus()->>'premium_until' = 'infinity', '평생 구매는 infinity');
reset role;

delete from entitlements where user_id = 'c3c3c3c3-0000-0000-0000-000000000000';
delete from premium_grants where user_id = 'c3c3c3c3-0000-0000-0000-000000000000';

-- 탈퇴하면 RevenueCat 에서 지울 번호가 적히고, 앱은 그 표를 볼 수 없다.
insert into auth.users (id, email) values ('d9d9d9d9-0000-0000-0000-000000000000', 'rc-delete@test');
set role authenticated;
select pg_temp.as_user('d9d9d9d9-0000-0000-0000-000000000000');
select delete_my_account();
select pg_temp.expect_fail($$select * from rc_delete_queue$$, '앱에서 삭제 대기 목록 보기');
reset role;
select pg_temp.expect(exists (select 1 from rc_delete_queue where user_id = 'd9d9d9d9-0000-0000-0000-000000000000'), '탈퇴한 번호가 삭제 대기 목록에 있음');
select 'ALL REVENUECAT TESTS PASSED';
