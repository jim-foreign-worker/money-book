-- 첨부 사진 저장소: 비공개 버킷. 경로 = {household_id}/{transaction_id}/{attachment_id}.jpg
-- attachments 행을 먼저 만들고(그 행의 RLS·트리거가 경로를 검증) 파일을 올린다.

insert into storage.buckets (id, name, public) values ('attachments', 'attachments', false)
  on conflict (id) do nothing;

create policy attachments_files_select on storage.objects for select using (
  bucket_id = 'attachments' and exists (
    select 1 from public.attachments a
    where (a.storage_path = name or a.thumb_path = name) and public.can_see_transaction(a.transaction_id)));

create policy attachments_files_insert on storage.objects for insert with check (
  bucket_id = 'attachments' and exists (
    select 1 from public.attachments a join public.transactions t on t.id = a.transaction_id
    where (a.storage_path = name or a.thumb_path = name) and public.can_see_account(t.account_id)));

create policy attachments_files_delete on storage.objects for delete using (
  bucket_id = 'attachments' and exists (
    select 1 from public.attachments a join public.transactions t on t.id = a.transaction_id
    where (a.storage_path = name or a.thumb_path = name) and public.can_see_account(t.account_id)));
