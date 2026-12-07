-- 사진 행이 지워지면 파일 경로가 storage_trash 에 남는지. 다른 테스트 다음에 같은 DB 에서 돈다.
\set ON_ERROR_STOP on
create function pg_temp.expect(cond boolean, why text) returns void language plpgsql as $$
begin if not cond then raise exception 'FAIL: %', why; end if; raise notice 'OK: %', why; end $$;
create function pg_temp.expect_fail(q text, why text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK (거부됨): %', why; return; end;
  raise exception 'FAIL: 허용되면 안 됨: %', why;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

insert into auth.users (id, email) values ('d4d4d4d4-0000-0000-0000-000000000000','photo@example.com');
insert into households (id, name, owner_id) values ('77777777-0000-0000-0000-000000000000','사진집','d4d4d4d4-0000-0000-0000-000000000000');
insert into accounts (id, household_id, name, visibility, owner_id) values
 ('a7000000-0000-0000-0000-000000000001','77777777-0000-0000-0000-000000000000','현금','shared','d4d4d4d4-0000-0000-0000-000000000000');
insert into transactions (id, household_id, account_id, day_number, kind, amount, created_by) values
 ('17000000-0000-0000-0000-000000000001','77777777-0000-0000-0000-000000000000','a7000000-0000-0000-0000-000000000001',20000,'expense',1000,'d4d4d4d4-0000-0000-0000-000000000000'),
 ('17000000-0000-0000-0000-000000000002','77777777-0000-0000-0000-000000000000','a7000000-0000-0000-0000-000000000001',20000,'expense',2000,'d4d4d4d4-0000-0000-0000-000000000000');
insert into attachments (id, household_id, transaction_id, storage_path, thumb_path) values
 ('b7000000-0000-0000-0000-000000000001','77777777-0000-0000-0000-000000000000','17000000-0000-0000-0000-000000000001','77777777-0000-0000-0000-000000000000/17000000-0000-0000-0000-000000000001/b7000000-0000-0000-0000-000000000001.jpg','77777777-0000-0000-0000-000000000000/17000000-0000-0000-0000-000000000001/b7000000-0000-0000-0000-000000000001_thumb.jpg'),
 ('b7000000-0000-0000-0000-000000000002','77777777-0000-0000-0000-000000000000','17000000-0000-0000-0000-000000000002','77777777-0000-0000-0000-000000000000/17000000-0000-0000-0000-000000000002/b7000000-0000-0000-0000-000000000002.jpg','');

select pg_temp.expect_fail($$insert into attachments (id, household_id, transaction_id, storage_path, thumb_path) values
 ('b7000000-0000-0000-0000-000000000003','77777777-0000-0000-0000-000000000000','17000000-0000-0000-0000-000000000001','77777777-0000-0000-0000-000000000000/17000000-0000-0000-0000-000000000001/b7000000-0000-0000-0000-000000000003.jpg','other-household/x/y_thumb.jpg')$$, '썸네일에 남의 경로');
select pg_temp.expect_fail($$insert into attachments (id, household_id, transaction_id, storage_path) values
 ('b7000000-0000-0000-0000-000000000004','77777777-0000-0000-0000-000000000000','17000000-0000-0000-0000-000000000001','77777777-0000-0000-0000-000000000000/17000000-0000-0000-0000-000000000001/b7000000-0000-0000-0000-000000000001.jpg')$$, '다른 사진과 같은 경로(내 id 가 아닌 경로)');
delete from attachments where id = 'b7000000-0000-0000-0000-000000000001';
select pg_temp.expect((select count(*) from storage_trash where path like '%b7000000-0000-0000-0000-000000000001%') = 2, '사진을 지우면 사진·썸네일 경로가 남는다');
delete from transactions where id = '17000000-0000-0000-0000-000000000002';
select pg_temp.expect((select count(*) from storage_trash where path like '%b7000000-0000-0000-0000-000000000002.jpg') = 1, '거래를 지워 사진이 함께 지워져도 남는다');
select pg_temp.expect(not exists (select 1 from storage_trash where path = ''), '빈 경로는 남기지 않는다');

set role authenticated;
select set_config('request.jwt.claim.sub', 'd4d4d4d4-0000-0000-0000-000000000000', false);
select pg_temp.expect_fail($$select * from storage_trash$$, '사용자가 정리 목록 읽기');
select pg_temp.expect_fail($$delete from storage_trash$$, '사용자가 정리 목록 지우기');
reset role;
select 'ALL PHOTO TESTS PASSED';
