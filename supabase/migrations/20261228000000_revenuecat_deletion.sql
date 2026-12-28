-- 탈퇴하면 RevenueCat 의 고객 정보(사용자 식별자·구매 기록)도 지운다.
-- - 회원이 지워질 때 번호만 rc_delete_queue 에 적고, Edge Function(revenuecat-cleanup)이 RevenueCat 에서 지운 뒤 줄을 없앤다.
--   (storage_trash → storage-cleanup 과 같은 방식. RevenueCat 이 잠시 안 되어도 탈퇴는 바로 끝난다.)
-- - 스토어 구독 자체는 여기서 해지되지 않는다(스토어에서만 해지할 수 있다).
create table public.rc_delete_queue (
  user_id    uuid primary key,  -- 이미 지워진 회원이라 auth.users 를 참조하지 않는다
  queued_at  timestamptz not null default now()
);
alter table public.rc_delete_queue enable row level security;  -- 정책 없음: 서버 키만
revoke all on public.rc_delete_queue from anon, authenticated;
grant select, insert, delete on public.rc_delete_queue to service_role;

create function public.queue_rc_delete() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into rc_delete_queue (user_id) values (old.id) on conflict do nothing;
  return old;
end $$;
revoke execute on function public.queue_rc_delete() from public, anon, authenticated;

create trigger users_rc_delete after delete on auth.users
  for each row execute function public.queue_rc_delete();
