-- 초대 코드 미리 확인(로그인 전에도) + 가입할 때 표시 이름 채우기.

-- 코드가 쓸 수 있는지와 어떤 역할로 들어가는지만 알려 준다(가계부 이름 등은 알려 주지 않는다).
-- 만 14세 미만은 자녀 초대 코드가 있어야 가입할 수 있으므로, 앱이 로그인 전에 확인한다.
create function public.invite_info(invite_code text, out valid boolean, out role text)
language sql stable security definer set search_path = public as $$
  select coalesce(bool_or(i.expires_at > now() and i.used_count < i.max_uses), false), max(i.role)
  from household_invites i where i.code = invite_code;
$$;
revoke all on function public.invite_info(text) from public;
grant execute on function public.invite_info(text) to anon, authenticated;

-- 가족에게 보이는 이름: 로그인 서비스가 준 이름, 없으면 이메일 @ 앞부분. 앱에서 바꿀 수 있다.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (user_id, display_name) values (new.id, left(coalesce(
    nullif(new.raw_user_meta_data ->> 'full_name', ''),
    nullif(new.raw_user_meta_data ->> 'name', ''),
    split_part(coalesce(new.email, ''), '@', 1)), 40))
  on conflict do nothing;
  return new;
end $$;
