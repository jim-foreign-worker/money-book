-- 카드 선결제.
-- 카드 계좌마다 결제 계좌(대금이 빠져나가는 은행 계좌)를 정해 두고, 카드 사용 내역을 골라 미리 갚으면
-- 앱이 결제 계좌 → 카드 이체 거래를 하나 만들고, 고른 내역에 그 이체 id(settled_by)를 적는다.
-- 이체를 지우면 settled_by 가 비어 다시 "안 갚은 내역"이 된다. 실제 돈을 옮기지는 않는다(기록만).

alter table public.accounts
  add column payment_account_id uuid references public.accounts (id) on delete set null,
  add constraint accounts_payment_not_self check (payment_account_id is null or payment_account_id <> id);

alter table public.transactions
  add column settled_by uuid references public.transactions (id) on delete set null,
  add constraint transactions_settled_not_self check (settled_by is null or settled_by <> id);

create index on public.transactions (settled_by);

-- 다른 가계부의 계좌·거래를 가리키지 못하게 한다.
create function public.check_card_links() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'accounts' then
    if new.payment_account_id is not null and not exists
       (select 1 from accounts where id = new.payment_account_id and household_id = new.household_id) then
      raise exception 'payment account belongs to another household';
    end if;
  elsif new.settled_by is not null and not exists
       (select 1 from transactions where id = new.settled_by and household_id = new.household_id) then
    raise exception 'settling transaction belongs to another household';
  end if;
  return new;
end $$;
revoke execute on function public.check_card_links() from public, anon, authenticated;

create trigger accounts_card_links before insert or update of payment_account_id, household_id on public.accounts
  for each row execute function public.check_card_links();
create trigger transactions_card_links before insert or update of settled_by, household_id on public.transactions
  for each row execute function public.check_card_links();
