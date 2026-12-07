-- 첨부 사진 정리의 Supabase 전용 부분(저장소 권한·주기 실행). 로컬 SQL 테스트에서는 건너뛴다(*_storage.sql).
-- 기록 표와 트리거는 20261209000001_photo_cleanup.sql.

-- 파일 올리기·지우기 권한: 볼 수 있는 계좌가 아니라 고칠 수 있는 계좌(부모는 자녀 사진을 보기만).
drop policy if exists attachments_files_insert on storage.objects;
create policy attachments_files_insert on storage.objects for insert with check (
  bucket_id = 'attachments' and exists (
    select 1 from public.attachments a join public.transactions t on t.id = a.transaction_id
    where (a.storage_path = name or a.thumb_path = name) and public.can_edit_account(t.account_id)));

drop policy if exists attachments_files_delete on storage.objects;
create policy attachments_files_delete on storage.objects for delete using (
  bucket_id = 'attachments' and exists (
    select 1 from public.attachments a join public.transactions t on t.id = a.transaction_id
    where (a.storage_path = name or a.thumb_path = name) and public.can_edit_account(t.account_id)));

-- 한 시간마다 정리 함수를 부른다. 함수 주소는 Vault 의 'project_url' 비밀에서 읽는다(저장소에 프로젝트 주소를 적지 않는다).
--   select vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
-- 정리 함수는 storage_trash 에 적힌 경로만 지우므로 누가 불러도 해가 없다(그래서 따로 비밀 키를 두지 않는다).
create extension if not exists pg_cron;
create extension if not exists pg_net;

create function public.call_storage_cleanup() returns void
language plpgsql security definer set search_path = public as $$
declare
  base text;
begin
  if not exists (select 1 from storage_trash) then return; end if;
  select decrypted_secret into base from vault.decrypted_secrets where name = 'project_url';
  if base is null then return; end if;
  perform net.http_post(url := base || '/functions/v1/storage-cleanup', body := '{}'::jsonb,
                        headers := '{"Content-Type": "application/json"}'::jsonb);
end $$;
revoke execute on function public.call_storage_cleanup() from public, anon, authenticated;

select cron.schedule('storage-cleanup', '17 * * * *', 'select public.call_storage_cleanup()');
