-- 첨부 사진 파일 정리.
-- 사진 행(attachments)이 지워지면(직접 삭제, 거래 삭제, 계좌·가계부 삭제, 회원 탈퇴의 cascade 모두) 파일 경로를
-- storage_trash 에 적어 두고, Edge Function(storage-cleanup)이 서버 키로 파일을 지운다.
-- 앱은 파일을 지우지 않는다(행이 먼저 지워지면 저장소 권한으로는 지울 수 없어서).

create table public.storage_trash (
  path        text primary key,
  deleted_at  timestamptz not null default now()
);
alter table public.storage_trash enable row level security;  -- 정책 없음: 서버 키만
revoke all on public.storage_trash from anon, authenticated;

create function public.trash_attachment_files() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into storage_trash (path)
    select p from unnest(array[old.storage_path, old.thumb_path]) p where coalesce(p, '') <> ''
    on conflict (path) do nothing;
  return old;
end $$;
revoke execute on function public.trash_attachment_files() from public, anon, authenticated;

create trigger attachments_trash after delete on public.attachments
  for each row execute function public.trash_attachment_files();

-- 경로를 정확히 정한다: {household_id}/{transaction_id}/{id}.jpg, 썸네일은 {id}_thumb.jpg(또는 없음).
-- 전에는 사진 경로의 앞부분만 보고 썸네일 경로는 보지 않았다 → 남의 파일 경로를 적어 두면
-- 그 파일을 읽거나(저장소 권한) 정리 작업으로 지우게 할 수 있었다.
create or replace function public.check_attachment() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  base text := new.household_id::text || '/' || new.transaction_id::text || '/' || new.id::text;
begin
  if not exists (select 1 from transactions where id = new.transaction_id and household_id = new.household_id) then
    raise exception 'transaction belongs to another household';
  end if;
  if new.storage_path <> base || '.jpg' or coalesce(new.thumb_path, '') not in ('', base || '_thumb.jpg') then
    raise exception 'invalid storage path';
  end if;
  return new;
end $$;
