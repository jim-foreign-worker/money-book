-- 가계부 주인 넘기기, 그리고 주인 칸을 앱이 직접 바꾸지 못하게 막기.
--
-- 1) 지금까지 households_update 정책은 owner·admin 모두에게 행 전체를 열어 두어, 관리자가 owner_id 를 자기로 바꾼 뒤
--    households_delete(owner_id = auth.uid())로 가계부를 통째로 지울 수 있었다. 주인은 이제 서버 함수로만 바뀐다.
--    (탈퇴 처리 delete_my_account 와 아래 transfer_household 는 security definer 라 트리거를 통과한다.)
create function public.protect_household() returns trigger
language plpgsql as $$
begin
  if current_user in ('authenticated', 'anon') and new.owner_id is distinct from old.owner_id then
    raise exception 'owner_id can only change through transfer_household';
  end if;
  return new;
end $$;
create trigger households_protect_owner before update on public.households
  for each row execute function public.protect_household();
revoke execute on function public.protect_household() from public, anon, authenticated;

-- 2) 주인 넘기기: 주인만, 같은 가계부의 어른 구성원(admin·member)에게만. 넘긴 사람은 관리자로 남는다(원하면 그다음에 나갈 수 있다).
--    역할이 바뀌면 members_private_viewers 트리거가 private_viewers 를 다시 채운다.
--    가족 초대는 주인의 머니북 Plus 로 열리므로, 새 주인이 Plus 가 없으면 새 초대만 막힌다(지금 구성원은 그대로).
create function public.transfer_household(h uuid, new_owner uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
begin
  if me is null then raise exception 'not signed in'; end if;
  perform 1 from households where id = h and owner_id = me for update;
  if not found then raise exception 'only the owner can transfer the household'; end if;
  if new_owner = me or not exists (
    select 1 from household_members where household_id = h and user_id = new_owner and role in ('admin', 'member')) then
    raise exception 'new owner must be an adult member';
  end if;
  update households set owner_id = new_owner, updated_at = now() where id = h;
  update household_members set role = 'admin' where household_id = h and user_id = me;
  update household_members set role = 'owner' where household_id = h and user_id = new_owner;
end $$;
revoke all on function public.transfer_household(uuid, uuid) from public, anon;
grant execute on function public.transfer_household(uuid, uuid) to authenticated;
