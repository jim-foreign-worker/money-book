-- 이체(환전)의 은행 고시 환율과 수수료.
-- - quoted_rate·quoted_rate_unit: 은행이 고시한 환율(기록용). "1 quoted_rate_unit = quoted_rate (다른 쪽 통화)".
--   실제 계좌 잔액은 amount·incoming_amount 로만 정해지고, 이 값은 비교·표시에만 쓴다.
-- - fee_for: 수수료 지출이 어느 이체에 딸린 것인지. 수수료는 보통 지출 거래로 남아 잔액·통계에 그대로 잡히고,
--   이체를 지우면 함께 지워진다.
alter table public.transactions
  add column quoted_rate numeric(24, 10) check (quoted_rate is null or quoted_rate > 0),
  add column quoted_rate_unit text,
  add column fee_for uuid references public.transactions (id) on delete cascade,
  add constraint transactions_fee_not_self check (fee_for is null or fee_for <> id),
  add constraint transactions_rate_pair check ((quoted_rate is null) = (quoted_rate_unit is null));

create index on public.transactions (fee_for);

-- 다른 가계부의 거래에 수수료를 붙이지 못하게 한다.
create function public.check_fee_link() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.fee_for is not null and not exists
     (select 1 from transactions where id = new.fee_for and household_id = new.household_id) then
    raise exception 'fee belongs to a transaction of another household';
  end if;
  return new;
end $$;
revoke execute on function public.check_fee_link() from public, anon, authenticated;

create trigger transactions_fee_link before insert or update of fee_for, household_id on public.transactions
  for each row execute function public.check_fee_link();
