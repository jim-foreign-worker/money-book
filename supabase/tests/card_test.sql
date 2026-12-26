-- 카드 선결제 열(결제 계좌·settled_by). 다른 테스트 다음에 같은 DB 에서 돈다.
\set ON_ERROR_STOP on
create function pg_temp.expect(cond boolean, why text) returns void language plpgsql as $$
begin if not cond then raise exception 'FAIL: %', why; end if; raise notice 'OK: %', why; end $$;
create function pg_temp.expect_fail(q text, why text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK (거부됨): %', why; return; end;
  raise exception 'FAIL: 허용되면 안 됨: %', why;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

insert into auth.users (id, email) values
 ('e5e5e5e5-0000-0000-0000-000000000000','card@example.com'),
 ('e6e6e6e6-0000-0000-0000-000000000000','other-card@example.com');
insert into households (id, name, owner_id) values
 ('88888888-0000-0000-0000-000000000000','카드집','e5e5e5e5-0000-0000-0000-000000000000'),
 ('99999999-0000-0000-0000-000000000000','남의집','e6e6e6e6-0000-0000-0000-000000000000');
insert into accounts (id, household_id, name, kind, visibility, owner_id) values
 ('a8000000-0000-0000-0000-000000000001','88888888-0000-0000-0000-000000000000','통장','bank','shared','e5e5e5e5-0000-0000-0000-000000000000'),
 ('a8000000-0000-0000-0000-000000000002','88888888-0000-0000-0000-000000000000','카드','creditCard','shared','e5e5e5e5-0000-0000-0000-000000000000'),
 ('a9000000-0000-0000-0000-000000000001','99999999-0000-0000-0000-000000000000','남의 통장','bank','shared','e6e6e6e6-0000-0000-0000-000000000000');
insert into transactions (id, household_id, account_id, day_number, kind, amount, created_by) values
 ('18000000-0000-0000-0000-000000000001','88888888-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000002',20000,'expense',1000,'e5e5e5e5-0000-0000-0000-000000000000'),
 ('19000000-0000-0000-0000-000000000001','99999999-0000-0000-0000-000000000000','a9000000-0000-0000-0000-000000000001',20000,'expense',5,'e6e6e6e6-0000-0000-0000-000000000000');

set role authenticated;
select set_config('request.jwt.claim.sub', 'e5e5e5e5-0000-0000-0000-000000000000', false);
update accounts set payment_account_id = 'a8000000-0000-0000-0000-000000000001' where id = 'a8000000-0000-0000-0000-000000000002';
select pg_temp.expect((select payment_account_id from accounts where id = 'a8000000-0000-0000-0000-000000000002') = 'a8000000-0000-0000-0000-000000000001', '카드의 결제 계좌를 정한다');
select pg_temp.expect_fail($$update accounts set payment_account_id = 'a9000000-0000-0000-0000-000000000001' where id = 'a8000000-0000-0000-0000-000000000002'$$, '남의 가계부 계좌를 결제 계좌로');
select pg_temp.expect_fail($$update accounts set payment_account_id = id where id = 'a8000000-0000-0000-0000-000000000002'$$, '자기 자신을 결제 계좌로');

insert into transactions (id, household_id, account_id, counter_account_id, day_number, kind, amount, created_by) values
 ('18000000-0000-0000-0000-000000000002','88888888-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000001','a8000000-0000-0000-0000-000000000002',20001,'transfer',1000,'e5e5e5e5-0000-0000-0000-000000000000');
update transactions set settled_by = '18000000-0000-0000-0000-000000000002' where id = '18000000-0000-0000-0000-000000000001';
select pg_temp.expect((select settled_by from transactions where id = '18000000-0000-0000-0000-000000000001') = '18000000-0000-0000-0000-000000000002', '선결제한 내역에 이체 id 를 적는다');
select pg_temp.expect_fail($$update transactions set settled_by = '19000000-0000-0000-0000-000000000001' where id = '18000000-0000-0000-0000-000000000001'$$, '남의 가계부 거래를 settled_by 로');

delete from transactions where id = '18000000-0000-0000-0000-000000000002';
select pg_temp.expect((select settled_by from transactions where id = '18000000-0000-0000-0000-000000000001') is null, '선결제 이체를 지우면 다시 안 갚은 내역');
reset role;
delete from accounts where id = 'a8000000-0000-0000-0000-000000000001';
select pg_temp.expect((select payment_account_id from accounts where id = 'a8000000-0000-0000-0000-000000000002') is null, '결제 계좌를 지우면 비워진다');
-- 환급 예정 표시: 이전 앱처럼 칸 없이 넣으면 false, 주인은 켜고 끌 수 있다.
select pg_temp.expect((select not refund_pending from transactions where id = '18000000-0000-0000-0000-000000000001'), '환급 예정 기본값은 false');
set role authenticated;
select set_config('request.jwt.claim.sub', 'e5e5e5e5-0000-0000-0000-000000000000', false);
update transactions set refund_pending = true where id = '18000000-0000-0000-0000-000000000001';
select pg_temp.expect((select refund_pending from transactions where id = '18000000-0000-0000-0000-000000000001'), '지출을 환급 예정으로 표시한다');
update transactions set refund_pending = true where id = '19000000-0000-0000-0000-000000000001';
reset role;
select pg_temp.expect((select not refund_pending from transactions where id = '19000000-0000-0000-0000-000000000001'), '남의 가계부 거래는 표시하지 못한다');
-- 해외 결제: 이전 앱처럼 칸 없이 넣으면 비어 있고, 금액과 통화는 함께 있어야 한다.
select pg_temp.expect((select original_amount is null and not billing_pending from transactions where id = '18000000-0000-0000-0000-000000000001'), '해외 결제 기본값은 없음');
set role authenticated;
select set_config('request.jwt.claim.sub', 'e5e5e5e5-0000-0000-0000-000000000000', false);
update transactions set original_amount = 50, original_currency = 'USD', billing_pending = true where id = '18000000-0000-0000-0000-000000000001';
select pg_temp.expect((select original_amount = 50 and billing_pending from transactions where id = '18000000-0000-0000-0000-000000000001'), '외화 금액과 청구 전 표시를 적는다');
select pg_temp.expect_fail($$update transactions set original_currency = null where id = '18000000-0000-0000-0000-000000000001'$$, '외화 금액만 있고 통화가 없음');
reset role;
select 'ALL CARD TESTS PASSED';
