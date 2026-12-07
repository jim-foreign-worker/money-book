-- Supabase 는 새 함수를 anon 에게도 실행 가능하게 둔다. 로그인해야 쓰는 함수는 anon 에게서 뺀다.
-- (함수 안에서도 로그인을 확인하므로 위험은 없었지만, 문을 열어 두지 않는다.)
revoke execute on function public.accept_invite(text), public.delete_my_account() from anon;
