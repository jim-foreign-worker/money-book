-- 회원 탈퇴(앱 안 계정 삭제)와 자녀(child) 역할.
-- 설계: docs/CROSS_PLATFORM.md §0(자녀), §6(회원)

-- ───────────────────────── 자녀 역할 ─────────────────────────
-- 자녀는 부모(owner·admin)의 초대로만 들어온다. 부모는 자녀의 개인 계좌·거래를 볼 수 있지만 고치지는 못한다.
-- 자녀는 부모의 개인 계좌를 볼 수 없다(기존 규칙 그대로).

alter table public.household_members drop constraint if exists household_members_role_check;
alter table public.household_members add constraint household_members_role_check
  check (role in ('owner', 'admin', 'member', 'child'));

-- 초대 코드: 자녀 초대는 법정대리인(부모)의 동의 표시가 있어야 만들 수 있다.
alter table public.household_invites
  add column role text not null default 'member' check (role in ('member', 'child')),
  add column guardian_consent boolean not null default false,
  add constraint household_invites_child_consent check (role <> 'child' or guardian_consent);
-- 메시지로 보내기 쉬운 코드(+, / 없음).
alter table public.household_invites
  alter column code set default translate(encode(extensions.gen_random_bytes(9), 'base64'), '+/', 'KM');

-- 고칠 수 있는 계좌: 가족 멤버 + (공동이거나 내 개인 계좌). 예전 can_see_account 의 뜻.
create function public.can_edit_account(a uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from accounts x
    join household_members m on m.household_id = x.household_id and m.user_id = auth.uid()
    where x.id = a and (x.visibility = 'shared' or x.owner_id = auth.uid()));
$$;

-- 볼 수 있는 계좌: 고칠 수 있는 계좌 + (내가 owner·admin 이면) 자녀의 개인 계좌.
create or replace function public.can_see_account(a uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select can_edit_account(a) or exists (
    select 1 from accounts x
    join household_members me on me.household_id = x.household_id and me.user_id = auth.uid()
    join household_members kid on kid.household_id = x.household_id and kid.user_id = x.owner_id
    where x.id = a and me.role in ('owner', 'admin') and kid.role = 'child');
$$;

drop policy accounts_select on public.accounts;
create policy accounts_select on public.accounts for select using (can_see_account(id));

-- 쓰기는 can_edit_account 로(부모가 자녀 계좌를 보기만 하도록).
drop policy transactions_insert on public.transactions;
drop policy transactions_update on public.transactions;
drop policy transactions_delete on public.transactions;
create policy transactions_insert on public.transactions for insert with check (
  is_member(household_id) and can_edit_account(account_id) and created_by = auth.uid()
  and (counter_account_id is null or can_edit_account(counter_account_id)));
create policy transactions_update on public.transactions for update
  using (is_member(household_id) and can_edit_account(account_id))
  with check (is_member(household_id) and can_edit_account(account_id)
    and (counter_account_id is null or can_edit_account(counter_account_id)));
create policy transactions_delete on public.transactions for delete using (
  is_member(household_id) and can_edit_account(account_id));

drop policy recurring_all on public.recurring_rules;
create policy recurring_select on public.recurring_rules for select
  using (is_member(household_id) and (account_id is null or can_see_account(account_id)));
create policy recurring_write on public.recurring_rules for insert
  with check (is_member(household_id) and (account_id is null or can_edit_account(account_id)));
create policy recurring_update on public.recurring_rules for update
  using (is_member(household_id) and (account_id is null or can_edit_account(account_id)))
  with check (is_member(household_id) and (account_id is null or can_edit_account(account_id)));
create policy recurring_delete on public.recurring_rules for delete
  using (is_member(household_id) and (account_id is null or can_edit_account(account_id)));

drop policy attachments_write on public.attachments;
drop policy attachments_delete on public.attachments;
create policy attachments_write on public.attachments for insert with check (
  is_member(household_id) and exists (select 1 from transactions t where t.id = transaction_id and can_edit_account(t.account_id)));
create policy attachments_delete on public.attachments for delete using (
  exists (select 1 from transactions t where t.id = transaction_id and can_edit_account(t.account_id)));

-- 역할 바꾸기: owner 가 admin ↔ member 만. 자녀로 바꾸거나(개인 계좌가 부모에게 보이게 됨) 자녀를 바꾸지 못한다.
drop policy members_update on public.household_members;
create policy members_update on public.household_members for update
  using (member_role(household_id) = 'owner' and role in ('admin', 'member'))
  with check (member_role(household_id) = 'owner' and role in ('admin', 'member'));
-- 내보내기: 스스로 나가기, owner 는 누구나(owner 제외), admin 은 member·자녀.
drop policy members_delete on public.household_members;
create policy members_delete on public.household_members for delete using (
  role <> 'owner' and (
    user_id = auth.uid()
    or member_role(household_id) = 'owner'
    or (member_role(household_id) = 'admin' and role in ('member', 'child'))));

-- 초대 수락: 초대에 적힌 역할로 들어온다.
create or replace function public.accept_invite(invite_code text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  inv household_invites;
  owner uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select * into inv from household_invites where code = invite_code for update;
  if not found or inv.expires_at < now() or inv.used_count >= inv.max_uses then
    raise exception 'invite is invalid or expired';
  end if;
  select owner_id into owner from households where id = inv.household_id;
  if not has_entitlement(owner, 'premium') then
    raise exception 'family sharing requires premium';
  end if;
  if exists (select 1 from household_members where household_id = inv.household_id and user_id = auth.uid()) then
    return inv.household_id;  -- 이미 멤버: 역할을 바꾸지 않고 코드도 쓰지 않는다
  end if;
  insert into household_members (household_id, user_id, role) values (inv.household_id, auth.uid(), inv.role);
  update household_invites set used_count = used_count + 1 where code = invite_code;
  return inv.household_id;
end $$;
revoke all on function public.accept_invite(text) from public;
grant execute on function public.accept_invite(text) to authenticated;

-- ───────────────────────── 회원 탈퇴 ─────────────────────────
-- 주인·작성자 보호 트리거는 앱 사용자(authenticated·anon)에게만 건다.
-- 서버 함수(security definer)가 탈퇴 처리로 주인을 넘길 때는 통과시킨다.

create or replace function public.protect_account() returns trigger
language plpgsql as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.owner_id <> old.owner_id or new.household_id <> old.household_id) then
    raise exception 'owner_id and household_id cannot change';
  end if;
  new.updated_at := now();
  return new;
end $$;

create or replace function public.protect_transaction() returns trigger
language plpgsql as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.household_id <> old.household_id or new.created_by <> old.created_by) then
    raise exception 'household_id and created_by cannot change';
  end if;
  new.updated_at := now();
  return new;
end $$;

-- 내 계정과 내 데이터를 지운다.
-- - 내가 주인인 가계부: 다른 어른 멤버(admin 먼저, 그다음 먼저 들어온 순)가 있으면 그 사람에게 넘기고,
--   없으면 가계부를 통째로 지운다(남은 자녀 기록 포함).
-- - 남는 가계부에서 내 개인 계좌(와 그 거래)는 지운다. 내가 만든 공동 계좌·거래는 가계부 주인 명의로 남는다.
-- - 첨부 사진 파일(storage)은 여기서 지우지 못한다 → 행이 사라진 파일은 정리 작업이 지운다(남은 할 일).
create function public.delete_my_account() returns void
language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  h record;
  heir uuid;
begin
  if me is null then raise exception 'not signed in'; end if;

  for h in select id from households where owner_id = me loop
    select user_id into heir from household_members
      where household_id = h.id and user_id <> me and role in ('admin', 'member')
      order by (role = 'admin') desc, joined_at limit 1;
    if heir is null then
      delete from households where id = h.id;
    else
      update households set owner_id = heir, updated_at = now() where id = h.id;
      update household_members set role = 'owner' where household_id = h.id and user_id = heir;
    end if;
  end loop;

  -- 지울 개인 계좌와 공동 계좌 사이의 이체는 공동 계좌 쪽 잔액이 바뀌지 않도록 수입·지출로 바꿔 남긴다.
  update transactions t set kind = 'expense', counter_account_id = null, incoming_amount = null
    from accounts p
    where p.id = t.counter_account_id and p.owner_id = me and p.visibility = 'private'
      and t.kind = 'transfer'
      and t.account_id not in (select id from accounts where owner_id = me and visibility = 'private');
  update transactions t set account_id = t.counter_account_id, counter_account_id = null,
      amount = coalesce(t.incoming_amount, t.amount), incoming_amount = null, kind = 'income'
    from accounts p
    where p.id = t.account_id and p.owner_id = me and p.visibility = 'private'
      and t.kind = 'transfer'
      and t.counter_account_id not in (select id from accounts where owner_id = me and visibility = 'private');
  delete from accounts where owner_id = me and visibility = 'private';
  update accounts a set owner_id = x.owner_id
    from households x where x.id = a.household_id and a.owner_id = me;
  update transactions t set created_by = x.owner_id
    from households x where x.id = t.household_id and t.created_by = me;
  update import_batches b set created_by = x.owner_id
    from households x where x.id = b.household_id and b.created_by = me;
  delete from household_invites where created_by = me;

  delete from auth.users where id = me;  -- profiles·멤버·구독 권한은 cascade
end $$;
revoke all on function public.delete_my_account() from public;
grant execute on function public.delete_my_account() to authenticated;
