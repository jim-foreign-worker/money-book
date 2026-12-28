-- 삭제에 오래 실패한 번호를 버리지 않는다. 전에는 30일이 지난 줄을 무조건 지워, 구독을 켠 뒤 비밀 키가 잘못돼 있으면
-- 탈퇴한 회원의 정보가 RevenueCat 에 영영 남을 수 있었다. 구독을 켜기 전의 30일 정리는 revenuecat-cleanup 함수가 한다
-- (비밀 키가 없을 때만).
create or replace function public.call_revenuecat_cleanup() returns void
language plpgsql security definer set search_path = public as $$
declare
  base text;
begin
  if not exists (select 1 from rc_delete_queue) then return; end if;
  select decrypted_secret into base from vault.decrypted_secrets where name = 'project_url';
  if base is null then return; end if;
  perform net.http_post(url := base || '/functions/v1/revenuecat-cleanup', body := '{}'::jsonb,
                        headers := '{"Content-Type": "application/json"}'::jsonb);
end $$;
revoke execute on function public.call_revenuecat_cleanup() from public, anon, authenticated;
