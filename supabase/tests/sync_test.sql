-- 동기화 열(sync_*)과 private_viewers 테스트. 사용자: M(부모 owner, premium), N(자녀), O(다른 어른)
\set ON_ERROR_STOP on
insert into auth.users values
 ('12121212-0000-0000-0000-000000000000','m'),('13131313-0000-0000-0000-000000000000','n'),('14141414-0000-0000-0000-000000000000','o');
insert into entitlements values ('12121212-0000-0000-0000-000000000000','premium',null,'test');
create function pg_temp.as_user(u text) returns void language sql as
 $$ select set_config('request.jwt.claim.sub', u, false); $$;
create function pg_temp.expect(cond boolean, why text) returns void language plpgsql as $$
begin if not cond then raise exception 'FAIL: %', why; end if; raise notice 'OK: %', why; end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set role authenticated;
select pg_temp.as_user('12121212-0000-0000-0000-000000000000');
insert into households (id, name, owner_id) values ('55555555-0000-0000-0000-000000000000','M네','12121212-0000-0000-0000-000000000000');
insert into accounts (id, household_id, name, visibility) values
 ('5a000000-0000-0000-0000-000000000001','55555555-0000-0000-0000-000000000000','공동','shared'),
 ('5a000000-0000-0000-0000-000000000002','55555555-0000-0000-0000-000000000000','M 개인','private');
insert into transactions (household_id, account_id, day_number, kind, amount, content) values
 ('55555555-0000-0000-0000-000000000000','5a000000-0000-0000-0000-000000000001',1,'expense',1,'공동 지출'),
 ('55555555-0000-0000-0000-000000000000','5a000000-0000-0000-0000-000000000002',1,'expense',1,'개인 지출');
insert into transactions (household_id, account_id, counter_account_id, day_number, kind, amount, content) values
 ('55555555-0000-0000-0000-000000000000','5a000000-0000-0000-0000-000000000002','5a000000-0000-0000-0000-000000000001',1,'transfer',1,'개인→공동');
insert into household_invites (code, household_id, created_by, role, guardian_consent) values ('KID2','55555555-0000-0000-0000-000000000000','12121212-0000-0000-0000-000000000000','child',true);
insert into household_invites (code, household_id, created_by) values ('ADULT2','55555555-0000-0000-0000-000000000000','12121212-0000-0000-0000-000000000000');
reset role;
select pg_temp.expect((select sync_shared from transactions where content = '공동 지출'), '공동 계좌 거래는 sync_shared');
select pg_temp.expect((select not sync_shared and sync_owner = '12121212-0000-0000-0000-000000000000' from transactions where content = '개인 지출'), '개인 계좌 거래는 주인에게만');
select pg_temp.expect((select sync_shared and sync_owner = '12121212-0000-0000-0000-000000000000' from transactions where content = '개인→공동'), '개인→공동 이체는 가족 모두 + 주인');

set role authenticated;
select pg_temp.as_user('13131313-0000-0000-0000-000000000000');
select accept_invite('KID2');
insert into accounts (id, household_id, name, visibility) values ('5a000000-0000-0000-0000-000000000003','55555555-0000-0000-0000-000000000000','N 용돈','private');
select pg_temp.as_user('14141414-0000-0000-0000-000000000000');
select accept_invite('ADULT2');
reset role;
select pg_temp.expect(exists (select 1 from private_viewers where owner_id = '13131313-0000-0000-0000-000000000000' and viewer_id = '12121212-0000-0000-0000-000000000000'), '부모는 자녀 개인 데이터를 받는다');
select pg_temp.expect(not exists (select 1 from private_viewers where owner_id = '13131313-0000-0000-0000-000000000000' and viewer_id = '14141414-0000-0000-0000-000000000000'), '다른 어른은 자녀 개인 데이터를 못 받는다');
select pg_temp.expect(not exists (select 1 from private_viewers where owner_id = '12121212-0000-0000-0000-000000000000' and viewer_id <> owner_id), '부모 개인 데이터는 본인만 받는다');

-- 공동 → 개인으로 바꾸면 거래가 가족 전체에서 빠진다
update accounts set visibility = 'private' where id = '5a000000-0000-0000-0000-000000000001';
select pg_temp.expect((select not sync_shared and sync_owner = '12121212-0000-0000-0000-000000000000' from transactions where content = '공동 지출'), '개인으로 바꾸면 sync 열이 바뀐다');
update accounts set visibility = 'shared' where id = '5a000000-0000-0000-0000-000000000001';

-- 자녀가 나가면 부모 열람도 빠진다
delete from household_members where user_id = '13131313-0000-0000-0000-000000000000';
select pg_temp.expect(not exists (select 1 from private_viewers where owner_id = '13131313-0000-0000-0000-000000000000'), '나간 자녀는 private_viewers 에서 빠진다');
-- 초대 코드 미리 확인
set role anon;
select pg_temp.as_user('');
select pg_temp.expect((select valid from invite_info('nope')) = false, '없는 코드는 무효');
reset role;
insert into household_invites (code, household_id, created_by, role, guardian_consent) values ('KID3','55555555-0000-0000-0000-000000000000','12121212-0000-0000-0000-000000000000','child',true);
set role anon;
select pg_temp.expect((select valid and role = 'child' from invite_info('KID3')), '자녀 코드는 child 로 보인다');
reset role;
insert into auth.users values ('15151515-0000-0000-0000-000000000000','minsu@example.com','{"full_name":"김민수"}'), ('16161616-0000-0000-0000-000000000000','jane@example.com', null);
select pg_temp.expect((select display_name from profiles where user_id = '15151515-0000-0000-0000-000000000000') = '김민수', '가입 이름은 로그인 서비스 이름');
select pg_temp.expect((select display_name from profiles where user_id = '16161616-0000-0000-0000-000000000000') = 'jane', '이름이 없으면 이메일 앞부분');
\echo ALL SYNC TESTS PASSED
