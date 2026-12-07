-- 머니북 초기 스키마: 가족 가계부(households), 공동/개인 계좌, 거래, 구독 권한.
-- 설계: docs/CROSS_PLATFORM.md
-- 원칙: 모든 테이블 RLS. 개인(private) 계좌와 그 거래는 소유자만 본다. 권한은 서버가 강제한다.

-- Supabase 는 확장 함수를 extensions 스키마에 둔다(로컬 테스트도 같게).
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

-- ───────────────────────── 회원·가족 ─────────────────────────

create table public.profiles (
  user_id      uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '',
  locale       text not null default 'ko',
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create table public.households (
  id            uuid primary key default gen_random_uuid(),
  name          text not null default '우리 가계부',
  base_currency text not null default 'KRW' check (base_currency ~ '^[A-Z]{3}$'),
  owner_id      uuid not null references auth.users (id),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create table public.household_members (
  household_id uuid not null references public.households (id) on delete cascade,
  user_id      uuid not null references auth.users (id) on delete cascade,
  role         text not null default 'member' check (role in ('owner', 'admin', 'member')),
  joined_at    timestamptz not null default now(),
  primary key (household_id, user_id)
);
create index on public.household_members (user_id);

create table public.household_invites (
  code         text primary key default encode(extensions.gen_random_bytes(9), 'base64'),
  household_id uuid not null references public.households (id) on delete cascade,
  created_by   uuid not null references auth.users (id),
  expires_at   timestamptz not null default now() + interval '7 days',
  max_uses     int not null default 1 check (max_uses between 1 and 20),
  used_count   int not null default 0,
  created_at   timestamptz not null default now()
);

-- 구독 권한. RevenueCat 웹훅(service_role)만 쓴다.
create table public.entitlements (
  user_id     uuid not null references auth.users (id) on delete cascade,
  entitlement text not null,               -- 예: 'premium'
  expires_at  timestamptz,                 -- null = 평생
  store       text not null default '',    -- app_store / play_store / stripe ...
  updated_at  timestamptz not null default now(),
  primary key (user_id, entitlement)
);

-- ───────────────────────── 권한 판단 함수 ─────────────────────────
-- security definer: RLS가 걸린 테이블을 정책 안에서 다시 읽을 때 재귀를 피한다.
-- search_path 고정으로 함수 탈취를 막는다.

create function public.is_member(h uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from household_members where household_id = h and user_id = auth.uid());
$$;

create function public.member_role(h uuid) returns text
language sql stable security definer set search_path = public as $$
  select role from household_members where household_id = h and user_id = auth.uid();
$$;

create function public.has_entitlement(u uuid, e text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from entitlements
                 where user_id = u and entitlement = e and (expires_at is null or expires_at > now()));
$$;

-- ───────────────────────── 가계부 데이터 ─────────────────────────

create table public.account_groups (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households (id) on delete cascade,
  name         text not null default '',
  sort_order   int not null default 0,
  updated_at   timestamptz not null default now()
);

create table public.accounts (
  id              uuid primary key default gen_random_uuid(),
  household_id    uuid not null references public.households (id) on delete cascade,
  group_id        uuid references public.account_groups (id) on delete set null,
  name            text not null default '',
  kind            text not null default 'bank' check (kind in
                    ('cash','bank','checkCard','creditCard','savings','investment','insurance','loan','realEstate','other')),
  currency        text not null default 'KRW' check (currency ~ '^[A-Z]{3}$'),
  opening_balance numeric(24, 6) not null default 0,
  visibility      text not null default 'shared' check (visibility in ('shared', 'private')),
  owner_id        uuid not null default auth.uid() references auth.users (id),
  is_hidden       boolean not null default false,
  sort_order      int not null default 0,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create index on public.accounts (household_id);

-- 계좌를 볼 수 있는가: 가족 멤버 + (공동이거나 내 개인 계좌).
create function public.can_see_account(a uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from accounts x
    join household_members m on m.household_id = x.household_id and m.user_id = auth.uid()
    where x.id = a and (x.visibility = 'shared' or x.owner_id = auth.uid()));
$$;

create table public.categories (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households (id) on delete cascade,
  parent_id    uuid references public.categories (id) on delete cascade,
  name         text not null default '',
  kind         text not null default 'expense' check (kind in ('expense', 'income', 'transfer')),
  sort_order   int not null default 0,
  updated_at   timestamptz not null default now()
);
create index on public.categories (household_id);

create table public.import_batches (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households (id) on delete cascade,
  file_name    text not null default '',
  row_count    int not null default 0,
  created_by   uuid not null default auth.uid() references auth.users (id),
  created_at   timestamptz not null default now()
);

create table public.recurring_rules (
  id                         uuid primary key default gen_random_uuid(),
  household_id               uuid not null references public.households (id) on delete cascade,
  account_id                 uuid references public.accounts (id) on delete cascade,
  category_id                uuid references public.categories (id) on delete set null,
  content                    text not null default '',
  kind                       text not null default 'expense' check (kind in ('expense', 'income')),
  amount                     numeric(24, 6) not null default 0,
  day_of_month               int not null default 1 check (day_of_month between 1 and 31),
  start_day_number           int not null default 0,
  end_day_number             int,
  last_generated_day_number  int not null default 0,
  is_active                  boolean not null default true,
  memo                       text not null default '',
  created_at                 timestamptz not null default now(),
  updated_at                 timestamptz not null default now()
);

create table public.transactions (
  id                     uuid primary key default gen_random_uuid(),
  household_id           uuid not null references public.households (id) on delete cascade,
  account_id             uuid not null references public.accounts (id) on delete cascade,
  counter_account_id     uuid references public.accounts (id) on delete set null,
  category_id            uuid references public.categories (id) on delete set null,
  import_batch_id        uuid references public.import_batches (id) on delete set null,
  day_number             int not null,
  kind                   text not null check (kind in ('expense', 'income', 'transfer')),
  amount                 numeric(24, 6) not null,
  incoming_amount        numeric(24, 6),
  content                text not null default '',
  memo                   text not null default '',
  tags                   text not null default '',
  recurring_key          text,
  source_message         text not null default '',
  pending_cancel_message text not null default '',
  created_by             uuid not null default auth.uid() references auth.users (id),
  created_at             timestamptz not null default now(),
  updated_at             timestamptz not null default now(),
  check (kind <> 'transfer' or counter_account_id is not null),
  check (counter_account_id is null or counter_account_id <> account_id)
);
create index on public.transactions (household_id, day_number);
create index on public.transactions (account_id);
create index on public.transactions (counter_account_id);
-- 고정 지출을 두 기기가 같은 날 동시에 만들어도 하나만 남는다.
create unique index transactions_recurring_key on public.transactions (household_id, recurring_key)
  where recurring_key is not null;

-- 거래를 볼 수 있는가: 출금 또는 입금 계좌 중 하나라도 볼 수 있으면.
create function public.can_see_transaction(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from transactions x
                 where x.id = t and (can_see_account(x.account_id)
                                     or (x.counter_account_id is not null and can_see_account(x.counter_account_id))));
$$;

create table public.attachments (
  id             uuid primary key default gen_random_uuid(),
  household_id   uuid not null references public.households (id) on delete cascade,
  transaction_id uuid not null references public.transactions (id) on delete cascade,
  storage_path   text not null,  -- {household_id}/{transaction_id}/{id}.jpg
  thumb_path     text not null default '',
  is_receipt     boolean not null default false,
  sort_order     int not null default 0,
  created_at     timestamptz not null default now()
);
create index on public.attachments (transaction_id);

create table public.budgets (
  id             uuid primary key default gen_random_uuid(),
  household_id   uuid not null references public.households (id) on delete cascade,
  category_id    uuid references public.categories (id) on delete cascade,
  year_month_key int not null default 0, -- 0 = 매월, yyyymm = 그달만
  amount         numeric(24, 6) not null default 0,
  updated_at     timestamptz not null default now()
);

-- 환율: household_id null = 서버가 수집한 공통 환율(읽기 전용), 값이 있으면 그 가족의 수동 환율.
create table public.exchange_rates (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid references public.households (id) on delete cascade,
  day_number   int not null,
  base         text not null check (base ~ '^[A-Z]{3}$'),
  quote        text not null check (quote ~ '^[A-Z]{3}$'),
  rate         numeric(24, 10) not null check (rate > 0),
  source       text not null default '',
  fetched_at   timestamptz not null default now()
);
create unique index exchange_rates_key on public.exchange_rates
  (coalesce(household_id, '00000000-0000-0000-0000-000000000000'::uuid), day_number, base, quote);

-- ───────────────────────── 무결성 트리거 ─────────────────────────

-- 거래·고정 지출의 계좌·분류는 같은 가계부 것이어야 한다(다른 가족의 id를 끼워 넣지 못하게).
create function public.check_same_household() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.account_id is not null and not exists
     (select 1 from accounts where id = new.account_id and household_id = new.household_id) then
    raise exception 'account belongs to another household';
  end if;
  if tg_table_name = 'transactions' then
    if new.counter_account_id is not null and not exists
       (select 1 from accounts where id = new.counter_account_id and household_id = new.household_id) then
      raise exception 'counter account belongs to another household';
    end if;
  end if;
  if new.category_id is not null and not exists
     (select 1 from categories where id = new.category_id and household_id = new.household_id) then
    raise exception 'category belongs to another household';
  end if;
  return new;
end $$;

create trigger transactions_same_household before insert or update on public.transactions
  for each row execute function public.check_same_household();
create trigger recurring_same_household before insert or update on public.recurring_rules
  for each row execute function public.check_same_household();

-- 첨부는 거래와 같은 가계부, 경로는 {household_id}/{transaction_id}/ 로 시작해야 한다.
create function public.check_attachment() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from transactions where id = new.transaction_id and household_id = new.household_id) then
    raise exception 'transaction belongs to another household';
  end if;
  if new.storage_path not like new.household_id::text || '/' || new.transaction_id::text || '/%' then
    raise exception 'invalid storage path';
  end if;
  return new;
end $$;
create trigger attachments_check before insert or update on public.attachments
  for each row execute function public.check_attachment();

-- 계좌 주인·가계부는 바꿀 수 없다(개인 계좌를 남의 것으로 돌리거나 다른 가족으로 옮기기 금지).
create function public.protect_account() returns trigger
language plpgsql as $$
begin
  if new.owner_id <> old.owner_id or new.household_id <> old.household_id then
    raise exception 'owner_id and household_id cannot change';
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger accounts_protect before update on public.accounts
  for each row execute function public.protect_account();

-- 거래의 가계부·작성자는 바꿀 수 없다.
create function public.protect_transaction() returns trigger
language plpgsql as $$
begin
  if new.household_id <> old.household_id or new.created_by <> old.created_by then
    raise exception 'household_id and created_by cannot change';
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger transactions_protect before update on public.transactions
  for each row execute function public.protect_transaction();

-- 새 가계부를 만들면 만든 사람이 owner 멤버가 된다.
create function public.add_owner_member() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into household_members (household_id, user_id, role) values (new.id, new.owner_id, 'owner');
  return new;
end $$;
create trigger households_owner after insert on public.households
  for each row execute function public.add_owner_member();

-- 가입하면 프로필 생성.
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (user_id) values (new.id) on conflict do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ───────────────────────── 초대 ─────────────────────────

-- 초대 코드로 가족 가계부에 들어간다. 가계부 owner에게 premium이 있어야 한다(무료는 혼자 사용).
create function public.accept_invite(invite_code text) returns uuid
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
  insert into household_members (household_id, user_id, role)
    values (inv.household_id, auth.uid(), 'member') on conflict do nothing;
  update household_invites set used_count = used_count + 1 where code = invite_code;
  return inv.household_id;
end $$;
revoke all on function public.accept_invite(text) from public;
grant execute on function public.accept_invite(text) to authenticated;

-- ───────────────────────── RLS ─────────────────────────

alter table public.profiles          enable row level security;
alter table public.households        enable row level security;
alter table public.household_members enable row level security;
alter table public.household_invites enable row level security;
alter table public.entitlements      enable row level security;
alter table public.account_groups    enable row level security;
alter table public.accounts          enable row level security;
alter table public.categories        enable row level security;
alter table public.import_batches    enable row level security;
alter table public.recurring_rules   enable row level security;
alter table public.transactions      enable row level security;
alter table public.attachments       enable row level security;
alter table public.budgets           enable row level security;
alter table public.exchange_rates    enable row level security;

-- 프로필: 나, 그리고 같은 가족 멤버의 이름만.
create policy profiles_select on public.profiles for select using (
  user_id = auth.uid() or exists (
    select 1 from household_members a join household_members b on a.household_id = b.household_id
    where a.user_id = auth.uid() and b.user_id = profiles.user_id));
create policy profiles_update on public.profiles for update
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- 가계부
create policy households_select on public.households for select using (is_member(id));
create policy households_insert on public.households for insert with check (owner_id = auth.uid());
create policy households_update on public.households for update
  using (member_role(id) in ('owner', 'admin')) with check (member_role(id) in ('owner', 'admin'));
create policy households_delete on public.households for delete using (owner_id = auth.uid());

-- 멤버: 같은 가족은 서로 보인다. 추가는 owner 트리거·accept_invite로만.
create policy members_select on public.household_members for select using (is_member(household_id));
create policy members_update on public.household_members for update
  using (member_role(household_id) = 'owner' and role <> 'owner')
  with check (member_role(household_id) = 'owner' and role in ('admin', 'member'));
create policy members_delete on public.household_members for delete using (
  role <> 'owner' and (
    user_id = auth.uid()                                           -- 스스로 나가기
    or member_role(household_id) = 'owner'
    or (member_role(household_id) = 'admin' and role = 'member')));

-- 초대: owner·admin만 만들고 본다.
create policy invites_select on public.household_invites for select
  using (member_role(household_id) in ('owner', 'admin'));
create policy invites_insert on public.household_invites for insert with check (
  member_role(household_id) in ('owner', 'admin') and created_by = auth.uid() and used_count = 0);
create policy invites_delete on public.household_invites for delete
  using (member_role(household_id) in ('owner', 'admin'));

-- 권한: 내 것 읽기만. 쓰기 정책 없음 = service_role(웹훅)만.
create policy entitlements_select on public.entitlements for select using (user_id = auth.uid());

-- 가족 공통 테이블: 멤버면 읽고 쓴다.
create policy groups_all on public.account_groups for all
  using (is_member(household_id)) with check (is_member(household_id));
create policy categories_all on public.categories for all
  using (is_member(household_id)) with check (is_member(household_id));
create policy budgets_all on public.budgets for all
  using (is_member(household_id)) with check (is_member(household_id));
create policy batches_all on public.import_batches for all
  using (is_member(household_id)) with check (is_member(household_id));

-- 계좌: 공동이거나 내 개인 계좌. 새 개인 계좌는 내 것으로만 만든다.
create policy accounts_select on public.accounts for select using (
  is_member(household_id) and (visibility = 'shared' or owner_id = auth.uid()));
create policy accounts_insert on public.accounts for insert with check (
  is_member(household_id) and owner_id = auth.uid());
create policy accounts_update on public.accounts for update
  using (is_member(household_id) and (visibility = 'shared' or owner_id = auth.uid()))
  -- 공동 → 개인 전환은 계좌 주인만(남이 만든 공동 계좌를 숨기지 못하게).
  with check (is_member(household_id) and (visibility = 'shared' or owner_id = auth.uid()));
create policy accounts_delete on public.accounts for delete using (
  is_member(household_id) and (owner_id = auth.uid() or (visibility = 'shared' and member_role(household_id) in ('owner', 'admin'))));

-- 거래: 보기는 출금/입금 계좌 중 하나라도 보이면, 쓰기는 출금 계좌가 보여야.
create policy transactions_select on public.transactions for select using (
  is_member(household_id) and (can_see_account(account_id)
    or (counter_account_id is not null and can_see_account(counter_account_id))));
create policy transactions_insert on public.transactions for insert with check (
  is_member(household_id) and can_see_account(account_id) and created_by = auth.uid()
  and (counter_account_id is null or can_see_account(counter_account_id)));
create policy transactions_update on public.transactions for update
  using (is_member(household_id) and can_see_account(account_id))
  with check (is_member(household_id) and can_see_account(account_id)
    and (counter_account_id is null or can_see_account(counter_account_id)));
create policy transactions_delete on public.transactions for delete using (
  is_member(household_id) and can_see_account(account_id));

-- 고정 지출: 계좌가 보여야.
create policy recurring_all on public.recurring_rules for all
  using (is_member(household_id) and (account_id is null or can_see_account(account_id)))
  with check (is_member(household_id) and (account_id is null or can_see_account(account_id)));

-- 첨부: 거래가 보이면 보고, 거래를 고칠 수 있으면 쓴다.
create policy attachments_select on public.attachments for select using (can_see_transaction(transaction_id));
create policy attachments_write on public.attachments for insert with check (
  is_member(household_id) and exists (select 1 from transactions t where t.id = transaction_id and can_see_account(t.account_id)));
create policy attachments_delete on public.attachments for delete using (
  exists (select 1 from transactions t where t.id = transaction_id and can_see_account(t.account_id)));

-- 환율: 공통은 모두 읽기(쓰기는 service_role), 수동 환율은 그 가족만.
create policy rates_select on public.exchange_rates for select using (household_id is null or is_member(household_id));
create policy rates_write on public.exchange_rates for insert with check (household_id is not null and is_member(household_id));
create policy rates_update on public.exchange_rates for update
  using (household_id is not null and is_member(household_id)) with check (household_id is not null and is_member(household_id));
create policy rates_delete on public.exchange_rates for delete using (household_id is not null and is_member(household_id));
