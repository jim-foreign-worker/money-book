-- 자녀 역할·회원 탈퇴 테스트. rls_test.sql 다음에 같은 DB 에서 돈다(별도 사용자·가계부).
-- 사용자: P(부모 owner, premium), Q(다른 어른 member), K(자녀)
\set ON_ERROR_STOP on
insert into auth.users values
 ('dddddddd-0000-0000-0000-000000000000','p'),('eeeeeeee-0000-0000-0000-000000000000','q'),('ffffffff-0000-0000-0000-000000000000','k');
insert into entitlements values ('dddddddd-0000-0000-0000-000000000000','premium',null,'test');

create function pg_temp.as_user(u text) returns void language sql as
 $$ select set_config('request.jwt.claim.sub', u, false); $$;
create function pg_temp.expect_fail(q text, why text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK (거부됨): %', why; return; end;
  raise exception 'FAIL: 허용되면 안 됨: %', why;
end $$;
create function pg_temp.expect(cond boolean, why text) returns void language plpgsql as $$
begin if not cond then raise exception 'FAIL: %', why; end if; raise notice 'OK: %', why; end $$;
grant execute on all functions in schema pg_temp to authenticated;

set role authenticated;
select pg_temp.as_user('dddddddd-0000-0000-0000-000000000000');
insert into households (id, name, owner_id) values ('44444444-0000-0000-0000-000000000000','P네','dddddddd-0000-0000-0000-000000000000');
insert into accounts (id, household_id, name, visibility) values
 ('d0000000-0000-0000-0000-00000000000d','44444444-0000-0000-0000-000000000000','공동','shared'),
 ('d0000000-0000-0000-0000-0000000000d1','44444444-0000-0000-0000-000000000000','P 비상금','private');
insert into transactions (household_id, account_id, day_number, kind, amount, content) values
 ('44444444-0000-0000-0000-000000000000','d0000000-0000-0000-0000-00000000000d',20000,'expense',1000,'P 공동 지출'),
 ('44444444-0000-0000-0000-000000000000','d0000000-0000-0000-0000-0000000000d1',20000,'expense',2000,'P 비밀');
insert into transactions (household_id, account_id, counter_account_id, day_number, kind, amount) values
 ('44444444-0000-0000-0000-000000000000','d0000000-0000-0000-0000-0000000000d1','d0000000-0000-0000-0000-00000000000d',20001,'transfer',50000),
 ('44444444-0000-0000-0000-000000000000','d0000000-0000-0000-0000-00000000000d','d0000000-0000-0000-0000-0000000000d1',20002,'transfer',7000);
select pg_temp.expect_fail($$insert into household_invites (household_id, created_by, role) values ('44444444-0000-0000-0000-000000000000','dddddddd-0000-0000-0000-000000000000','child')$$, '동의 없는 자녀 초대');
insert into household_invites (code, household_id, created_by, role, guardian_consent) values ('KID1','44444444-0000-0000-0000-000000000000','dddddddd-0000-0000-0000-000000000000','child',true);
insert into household_invites (code, household_id, created_by) values ('ADULT1','44444444-0000-0000-0000-000000000000','dddddddd-0000-0000-0000-000000000000');
insert into household_invites (household_id, created_by) values ('44444444-0000-0000-0000-000000000000','dddddddd-0000-0000-0000-000000000000');
select pg_temp.expect((select bool_and(code !~ '[+/]') from household_invites where household_id = '44444444-0000-0000-0000-000000000000'), '기본 초대 코드에 +, / 없음');

select pg_temp.as_user('ffffffff-0000-0000-0000-000000000000');
select accept_invite('KID1');
select pg_temp.expect((select role from household_members where user_id = auth.uid()) = 'child', 'K는 자녀로 들어온다');
insert into accounts (id, household_id, name, visibility) values ('f0000000-0000-0000-0000-0000000000f1','44444444-0000-0000-0000-000000000000','K 용돈','private');
insert into transactions (household_id, account_id, day_number, kind, amount, content) values
 ('44444444-0000-0000-0000-000000000000','f0000000-0000-0000-0000-0000000000f1',20003,'expense',500,'K 과자');
select pg_temp.expect(not exists (select 1 from accounts where name = 'P 비상금'), 'K는 부모 개인 계좌를 못 본다');
select pg_temp.expect(exists (select 1 from accounts where name = '공동'), 'K는 공동 계좌를 본다');
select pg_temp.expect_fail($$insert into household_invites (household_id, created_by) values ('44444444-0000-0000-0000-000000000000','ffffffff-0000-0000-0000-000000000000')$$, '자녀는 초대 코드 못 만듦');

select pg_temp.as_user('eeeeeeee-0000-0000-0000-000000000000');
select accept_invite('ADULT1');
select pg_temp.expect((select role from household_members where user_id = auth.uid()) = 'member', 'Q는 member로 들어온다');
select pg_temp.expect(not exists (select 1 from accounts where name = 'K 용돈'), 'member Q는 자녀 개인 계좌를 못 본다');
insert into accounts (id, household_id, name, visibility) values ('e0000000-0000-0000-0000-0000000000e1','44444444-0000-0000-0000-000000000000','Q 개인','private');

select pg_temp.as_user('dddddddd-0000-0000-0000-000000000000');
select pg_temp.expect(exists (select 1 from accounts where name = 'K 용돈'), '부모는 자녀 개인 계좌를 본다');
select pg_temp.expect(exists (select 1 from transactions where content = 'K 과자'), '부모는 자녀 거래를 본다');
select pg_temp.expect(not exists (select 1 from accounts where name = 'Q 개인'), '부모도 다른 어른 개인 계좌는 못 본다');
update transactions set amount = 1 where content = 'K 과자';
select pg_temp.expect((select amount from transactions where content = 'K 과자') = 500, '부모는 자녀 거래를 고치지 못한다');
select pg_temp.expect_fail($$insert into transactions (household_id, account_id, day_number, kind, amount) values ('44444444-0000-0000-0000-000000000000','f0000000-0000-0000-0000-0000000000f1',1,'expense',1)$$, '부모가 자녀 계좌에 거래 추가');
select pg_temp.expect_fail($$update household_members set role = 'child' where user_id = 'eeeeeeee-0000-0000-0000-000000000000'$$, '어른을 자녀로 바꾸기');
-- 자녀 → 어른은 주인만(20261210000000_promote_child). 구성원(Q)은 못 바꾼다.
select pg_temp.as_user('eeeeeeee-0000-0000-0000-000000000000');
update household_members set role = 'member' where user_id = 'ffffffff-0000-0000-0000-000000000000';
select pg_temp.as_user('dddddddd-0000-0000-0000-000000000000');
select pg_temp.expect((select role from household_members where user_id = 'ffffffff-0000-0000-0000-000000000000') = 'child', '구성원은 자녀를 어른으로 바꿀 수 없다');
update household_members set role = 'member' where user_id = 'ffffffff-0000-0000-0000-000000000000';
select pg_temp.expect((select role from household_members where user_id = 'ffffffff-0000-0000-0000-000000000000') = 'member', '주인은 자녀를 어른 구성원으로 바꿀 수 있다');
-- 아래 탈퇴 시험은 K 가 자녀인 상태를 전제로 하므로 되돌린다.
reset role;
update household_members set role = 'child' where user_id = 'ffffffff-0000-0000-0000-000000000000';
set role authenticated;

-- P 탈퇴: Q가 주인이 되고, P 개인 계좌는 지워지며 공동 계좌 잔액은 그대로
select pg_temp.as_user('');
select pg_temp.expect_fail($$select delete_my_account()$$, '로그인 안 하고 탈퇴');
select pg_temp.as_user('dddddddd-0000-0000-0000-000000000000');
select delete_my_account();
reset role;
select pg_temp.expect(not exists (select 1 from auth.users where id = 'dddddddd-0000-0000-0000-000000000000'), 'P 계정이 지워졌다');
select pg_temp.expect((select owner_id from households where id = '44444444-0000-0000-0000-000000000000') = 'eeeeeeee-0000-0000-0000-000000000000', 'Q가 새 주인');
select pg_temp.expect((select role from household_members where user_id = 'eeeeeeee-0000-0000-0000-000000000000') = 'owner', 'Q 역할이 owner');
select pg_temp.expect(not exists (select 1 from accounts where name = 'P 비상금'), 'P 개인 계좌는 지워졌다');
select pg_temp.expect(not exists (select 1 from transactions where content = 'P 비밀'), 'P 개인 거래는 지워졌다');
select pg_temp.expect((select owner_id from accounts where name = '공동') = 'eeeeeeee-0000-0000-0000-000000000000', '공동 계좌는 Q 명의로 남는다');
select pg_temp.expect((select created_by from transactions where content = 'P 공동 지출') = 'eeeeeeee-0000-0000-0000-000000000000', 'P가 쓴 공동 거래는 Q 명의로 남는다');
select pg_temp.expect(exists (select 1 from transactions where account_id = 'd0000000-0000-0000-0000-00000000000d' and kind = 'income' and amount = 50000), 'P 개인→공동 이체는 공동 계좌 수입으로 남는다');
select pg_temp.expect(exists (select 1 from transactions where account_id = 'd0000000-0000-0000-0000-00000000000d' and kind = 'expense' and amount = 7000 and counter_account_id is null), '공동→P 개인 이체는 지출로 남는다');
select pg_temp.expect(exists (select 1 from transactions where content = 'K 과자'), '자녀 기록은 남는다');

-- Q 탈퇴: 남은 어른이 없으니 가계부가 통째로 지워진다
set role authenticated;
select pg_temp.as_user('eeeeeeee-0000-0000-0000-000000000000');
select delete_my_account();
reset role;
select pg_temp.expect(not exists (select 1 from households where id = '44444444-0000-0000-0000-000000000000'), '어른이 없으면 가계부를 지운다');
select pg_temp.expect(exists (select 1 from auth.users where id = 'ffffffff-0000-0000-0000-000000000000'), '자녀 계정은 남는다');
\echo ALL FAMILY TESTS PASSED
