-- 한 시간마다 RevenueCat 고객 정보 삭제 함수를 부른다(call_storage_cleanup 과 같은 방식, 주소는 Vault 의 project_url).
-- 구독을 켜기 전에는 RevenueCat 에 보낸 정보가 없어 지울 것도 없다. 그래도 회원 번호가 쌓이지 않게 30일이 지난 줄은 버린다.
create function public.call_revenuecat_cleanup() returns void
language plpgsql security definer set search_path = public as $$
declare
  base text;
begin
  delete from rc_delete_queue where queued_at < now() - interval '30 days';
  if not exists (select 1 from rc_delete_queue) then return; end if;
  select decrypted_secret into base from vault.decrypted_secrets where name = 'project_url';
  if base is null then return; end if;
  perform net.http_post(url := base || '/functions/v1/revenuecat-cleanup', body := '{}'::jsonb,
                        headers := '{"Content-Type": "application/json"}'::jsonb);
end $$;
revoke execute on function public.call_revenuecat_cleanup() from public, anon, authenticated;

select cron.schedule('revenuecat-cleanup', '27 * * * *', 'select public.call_revenuecat_cleanup()');
