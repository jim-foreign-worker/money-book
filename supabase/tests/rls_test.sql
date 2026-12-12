-- 권한 테스트. 실패하면 예외로 멈춘다.
-- 사용자: A(owner, premium), B(가족 멤버), C(남)
\set ON_ERROR_STOP on
insert into auth.users values
 ('aaaaaaaa-0000-0000-0000-000000000000','a'),('bbbbbbbb-0000-0000-0000-000000000000','b'),('cccccccc-0000-0000-0000-000000000000','c');
insert into entitlements values ('aaaaaaaa-0000-0000-0000-000000000000','premium',null,'test');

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
select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000000');
insert into households (id, name, owner_id) values ('11111111-0000-0000-0000-000000000000','A네','aaaaaaaa-0000-0000-0000-000000000000');
insert into accounts (id, household_id, name, visibility) values
 ('a0000000-0000-0000-0000-00000000000a','11111111-0000-0000-0000-000000000000','공동 생활비','shared'),
 ('a0000000-0000-0000-0000-0000000000a1','11111111-0000-0000-0000-000000000000','A 비상금','private');
insert into transactions (household_id, account_id, day_number, kind, amount, content) values
 ('11111111-0000-0000-0000-000000000000','a0000000-0000-0000-0000-00000000000a',20000,'expense',8500,'김밥'),
 ('11111111-0000-0000-0000-000000000000','a0000000-0000-0000-0000-0000000000a1',20000,'expense',99000,'비밀 선물');
-- 개인 → 공동 이체
insert into transactions (household_id, account_id, counter_account_id, day_number, kind, amount) values
 ('11111111-0000-0000-0000-000000000000','a0000000-0000-0000-0000-0000000000a1','a0000000-0000-0000-0000-00000000000a',20001,'transfer',500000);
insert into household_invites (code, household_id, created_by) values ('JOIN1','11111111-0000-0000-0000-000000000000','aaaaaaaa-0000-0000-0000-000000000000');

-- C(남): 아무것도 못 본다, 끼어들 수 없다
select pg_temp.as_user('cccccccc-0000-0000-0000-000000000000');
select pg_temp.expect((select count(*) from transactions) = 0, 'C는 거래를 못 본다');
select pg_temp.expect((select count(*) from accounts) = 0, 'C는 계좌를 못 본다');
select pg_temp.expect_fail($$insert into transactions (household_id, account_id, day_number, kind, amount) values
 ('11111111-0000-0000-0000-000000000000','a0000000-0000-0000-0000-00000000000a',1,'expense',1)$$, 'C가 남의 가계부에 거래 추가');
select pg_temp.expect_fail($$insert into household_members values ('11111111-0000-0000-0000-000000000000','cccccccc-0000-0000-0000-000000000000','owner')$$, 'C가 스스로 멤버 추가');
select pg_temp.expect_fail($$insert into entitlements values ('cccccccc-0000-0000-0000-000000000000','premium',null,'x')$$, 'C가 스스로 premium 부여');
-- C가 자기 가계부에 A의 계좌 id를 끼워 넣기
insert into households (id, name, owner_id) values ('33333333-0000-0000-0000-000000000000','C네','cccccccc-0000-0000-0000-000000000000');
select pg_temp.expect_fail($$insert into transactions (household_id, account_id, day_number, kind, amount) values
 ('33333333-0000-0000-0000-000000000000','a0000000-0000-0000-0000-00000000000a',1,'expense',1)$$, 'C가 다른 가족 계좌 id 사용');

-- B 가입
select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000000');
select pg_temp.expect_fail($$select accept_invite('WRONG')$$, '틀린 초대 코드');
select accept_invite('JOIN1');
select pg_temp.expect_fail($$select accept_invite('JOIN1')$$, '1회용 초대 코드 재사용');
select pg_temp.expect((select count(*) from accounts) = 1, 'B는 공동 계좌 1개만 본다');
select pg_temp.expect(not exists (select 1 from transactions where content = '비밀 선물'), 'B는 A 개인 계좌 거래를 못 본다');
select pg_temp.expect(exists (select 1 from transactions where kind = 'transfer'), 'B는 공동 계좌로 들어온 이체를 본다');
-- update는 RLS로 0행이 된다
update transactions set amount = 1 where kind = 'transfer';
select pg_temp.expect((select amount from transactions where kind = 'transfer') = 500000, 'B는 A 개인 계좌의 이체를 못 고친다');
select pg_temp.expect_fail($$update accounts set visibility = 'private' where id = 'a0000000-0000-0000-0000-00000000000a'$$, 'B가 A의 공동 계좌를 개인으로 숨기기');
select pg_temp.expect_fail($$update accounts set owner_id = 'bbbbbbbb-0000-0000-0000-000000000000'$$, 'B가 계좌 주인 바꾸기');
update household_members set role = 'owner' where user_id = auth.uid();
update household_members set role = 'admin' where user_id = auth.uid();
select pg_temp.expect((select role from household_members where user_id = auth.uid()) = 'member', 'B가 스스로 owner·admin 승격 불가');
select pg_temp.expect_fail($$insert into household_invites (code, household_id, created_by) values ('B1','11111111-0000-0000-0000-000000000000','bbbbbbbb-0000-0000-0000-000000000000')$$, 'member는 초대 코드 못 만듦');
insert into accounts (id, household_id, name, visibility) values ('b0000000-0000-0000-0000-0000000000b1','11111111-0000-0000-0000-000000000000','B 용돈','private');
select pg_temp.expect_fail($$insert into accounts (household_id, name, visibility, owner_id) values ('11111111-0000-0000-0000-000000000000','가짜','private','aaaaaaaa-0000-0000-0000-000000000000')$$, 'B가 A 명의 개인 계좌 생성');
insert into transactions (household_id, account_id, day_number, kind, amount) values ('11111111-0000-0000-0000-000000000000','a0000000-0000-0000-0000-00000000000a',20002,'expense',3000);
select pg_temp.expect_fail($$insert into transactions (household_id, account_id, day_number, kind, amount, created_by) values ('11111111-0000-0000-0000-000000000000','a0000000-0000-0000-0000-00000000000a',20002,'expense',3000,'aaaaaaaa-0000-0000-0000-000000000000')$$, 'B가 A 이름으로 거래 작성');

-- A는 B 개인 계좌를 못 본다
select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000000');
select pg_temp.expect(not exists (select 1 from accounts where name = 'B 용돈'), 'A도 B 개인 계좌를 못 본다');
select pg_temp.expect((select count(*) from transactions) = 4, 'A는 자기 거래 3 + B의 공동 거래 1');
-- 고정 지출 중복 방지
insert into transactions (household_id, account_id, day_number, kind, amount, recurring_key) values ('11111111-0000-0000-0000-000000000000','a0000000-0000-0000-0000-00000000000a',20003,'expense',1,'r1:20003');
select pg_temp.expect_fail($$insert into transactions (household_id, account_id, day_number, kind, amount, recurring_key) values ('11111111-0000-0000-0000-000000000000','a0000000-0000-0000-0000-00000000000a',20003,'expense',1,'r1:20003')$$, '같은 고정 지출 두 번 생성');
-- 무료 owner 가계부에도 초대로 들어올 수 있다(첫 출시는 가족 공유 무료, 20261212000001_family_free).
select pg_temp.as_user('cccccccc-0000-0000-0000-000000000000');
insert into household_invites (code, household_id, created_by) values ('CJOIN','33333333-0000-0000-0000-000000000000','cccccccc-0000-0000-0000-000000000000');
select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000000');
select pg_temp.expect(accept_invite('CJOIN') = '33333333-0000-0000-0000-000000000000', '무료 owner 가계부 초대 수락');
select pg_temp.expect(exists (select 1 from household_members where household_id = '33333333-0000-0000-0000-000000000000' and user_id = auth.uid()), '초대로 들어온 구성원이 생김');
-- 로그인 안 함
select pg_temp.as_user('');
select pg_temp.expect((select count(*) from transactions) = 0, '로그인 안 하면 아무것도 안 보인다');
reset role;
-- RLS가 꺼진 public 테이블이 없어야 한다
select pg_temp.expect(not exists (select 1 from pg_tables where schemaname = 'public' and not rowsecurity), '모든 public 테이블 RLS 켜짐');
\echo ALL RLS TESTS PASSED
