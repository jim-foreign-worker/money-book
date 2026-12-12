-- 가족 초대를 무료로 연다. 첫 출시에는 구독이 없어서, 주인에게 premium 을 요구하면 아무도 초대를 쓸 수 없다.
-- 나머지(만료·사용 횟수·이미 멤버면 그대로)는 20261208000000 과 같다.
create or replace function public.accept_invite(invite_code text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  inv household_invites;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select * into inv from household_invites where code = invite_code for update;
  if not found or inv.expires_at < now() or inv.used_count >= inv.max_uses then
    raise exception 'invite is invalid or expired';
  end if;
  if exists (select 1 from household_members where household_id = inv.household_id and user_id = auth.uid()) then
    return inv.household_id;  -- 이미 멤버: 역할을 바꾸지 않고 코드도 쓰지 않는다
  end if;
  insert into household_members (household_id, user_id, role) values (inv.household_id, auth.uid(), inv.role);
  update household_invites set used_count = used_count + 1 where code = invite_code;
  return inv.household_id;
end $$;
revoke all on function public.accept_invite(text) from public, anon;
grant execute on function public.accept_invite(text) to authenticated;
