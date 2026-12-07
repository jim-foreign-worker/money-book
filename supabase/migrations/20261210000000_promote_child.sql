-- 자녀를 어른 구성원으로 바꾸기: 더 이상 부모가 볼 필요가 없을 때 주인이 자녀(child)를 구성원(member)으로 바꾼다.
-- 바꾸면 members_private_viewers 트리거가 private_viewers 를 다시 채워, 부모는 그 사람의 개인 계좌·거래를 더 이상 받지 못한다.
-- 거꾸로(어른 → 자녀)는 그 사람의 개인 기록을 부모에게 여는 일이라 막는다: 새 값은 admin·member 만.
drop policy members_update on public.household_members;
create policy members_update on public.household_members for update
  using (member_role(household_id) = 'owner' and role in ('admin', 'member', 'child'))
  with check (member_role(household_id) = 'owner' and role in ('admin', 'member'));
