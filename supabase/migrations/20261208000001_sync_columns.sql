-- PowerSync 동기화용 열·표. 동기화 규칙(supabase/powersync/sync-rules.yaml)은 조인을 못 하므로
-- "누가 이 행을 받아야 하나"를 서버가 행마다 미리 적어 둔다. 앱은 이 열을 쓰지 않는다(트리거가 채운다).
--
--   sync_shared        공동 계좌가 걸려 있다 → 가족 모두가 받는다
--   sync_owner         출금(또는 유일한) 계좌가 개인 계좌면 그 주인
--   sync_counter_owner 입금 계좌가 개인 계좌면 그 주인
--
-- 개인 계좌 데이터는 private_viewers(가계부, 주인, 볼 수 있는 사람)로 나눠 보낸다:
-- 본인 + (주인이 자녀면) 그 가계부의 owner·admin. RLS 의 can_see_account 와 같은 뜻이다.

alter table public.transactions
  add column sync_shared boolean not null default false,
  add column sync_owner uuid,
  add column sync_counter_owner uuid;
alter table public.recurring_rules
  add column sync_shared boolean not null default true,
  add column sync_owner uuid;
alter table public.attachments
  add column sync_shared boolean not null default false,
  add column sync_owner uuid,
  add column sync_counter_owner uuid;

-- 계좌 하나의 (공동인가, 개인이면 주인)
create function public.account_sync(a uuid, out shared boolean, out owner uuid)
language sql stable security definer set search_path = public as $$
  select coalesce(x.visibility = 'shared', false), case when x.visibility = 'private' then x.owner_id end
  from (select 1) one left join accounts x on x.id = a;
$$;

create function public.set_sync_columns() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  a record;
  c record;
begin
  if tg_table_name = 'attachments' then
    select t.sync_shared, t.sync_owner, t.sync_counter_owner
      into new.sync_shared, new.sync_owner, new.sync_counter_owner
      from transactions t where t.id = new.transaction_id;
    return new;
  end if;
  if new.account_id is null then  -- 계좌 없는 고정 지출: 가족 공통
    new.sync_shared := true; new.sync_owner := null;
    return new;
  end if;
  select * into a from account_sync(new.account_id);
  if tg_table_name = 'transactions' then
    select * into c from account_sync(new.counter_account_id);
    new.sync_shared := a.shared or (new.counter_account_id is not null and c.shared);
    new.sync_owner := a.owner;
    new.sync_counter_owner := c.owner;
  else
    new.sync_shared := a.shared;
    new.sync_owner := a.owner;
  end if;
  return new;
end $$;

create trigger transactions_sync before insert or update of account_id, counter_account_id on public.transactions
  for each row execute function public.set_sync_columns();
create trigger recurring_sync before insert or update of account_id on public.recurring_rules
  for each row execute function public.set_sync_columns();
create trigger attachments_sync before insert or update of transaction_id on public.attachments
  for each row execute function public.set_sync_columns();

-- 계좌가 공동 ↔ 개인으로 바뀌면 걸린 행을 다시 계산한다.
create function public.refresh_sync_for_account() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.visibility is distinct from old.visibility or new.owner_id is distinct from old.owner_id then
    update transactions set account_id = account_id where account_id = new.id or counter_account_id = new.id;
    update recurring_rules set account_id = account_id where account_id = new.id;
    update attachments a set transaction_id = a.transaction_id
      from transactions t where t.id = a.transaction_id and (t.account_id = new.id or t.counter_account_id = new.id);
  end if;
  return null;
end $$;
create trigger accounts_sync after update on public.accounts
  for each row execute function public.refresh_sync_for_account();

-- 개인 데이터를 볼 수 있는 사람
create table public.private_viewers (
  household_id uuid not null references public.households (id) on delete cascade,
  owner_id     uuid not null references auth.users (id) on delete cascade,
  viewer_id    uuid not null references auth.users (id) on delete cascade,
  primary key (household_id, owner_id, viewer_id)
);
create index on public.private_viewers (viewer_id);
alter table public.private_viewers enable row level security;
create policy private_viewers_select on public.private_viewers for select using (viewer_id = auth.uid());

create function public.refresh_private_viewers(h uuid) returns void
language sql security definer set search_path = public as $$
  delete from private_viewers where household_id = h;
  insert into private_viewers (household_id, owner_id, viewer_id)
    select household_id, user_id, user_id from household_members where household_id = h
    union
    select kid.household_id, kid.user_id, parent.user_id
      from household_members kid
      join household_members parent on parent.household_id = kid.household_id and parent.role in ('owner', 'admin')
      where kid.household_id = h and kid.role = 'child';
$$;

create function public.members_changed() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if exists (select 1 from households where id = old.household_id) then
      perform refresh_private_viewers(old.household_id);
    end if;
  else
    perform refresh_private_viewers(new.household_id);
  end if;
  return null;
end $$;
create trigger members_private_viewers after insert or update or delete on public.household_members
  for each row execute function public.members_changed();

-- 이미 있는 행 채우기
update transactions set account_id = account_id;
update recurring_rules set account_id = account_id;
update attachments set transaction_id = transaction_id;
select refresh_private_viewers(id) from households;

-- PowerSync 가 읽는 변경 기록(publication). 동기화할 표만.
do $$ begin
  if not exists (select 1 from pg_publication where pubname = 'powersync') then
    create publication powersync for table
      public.households, public.household_members, public.profiles, public.private_viewers,
      public.account_groups, public.accounts, public.categories, public.import_batches,
      public.recurring_rules, public.transactions, public.attachments, public.budgets, public.exchange_rates;
  end if;
end $$;
