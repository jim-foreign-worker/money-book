-- 카드 결제일.
-- pay_day: 결제일(1~31), close_day: 이용 기간 마감일(1~31). 그달에 없는 날은 그달 말일로 본다.
-- 마감일 다음에 처음 오는 결제일에 그 기간 대금을 낸다(앱이 계산한다).
-- auto_pay_after: 결제일 자동 기록이 켜져 있으면 이 날(day number) 뒤의 결제일부터 기록한다.
--   켤 때 오늘로 정하고, 기록할 때마다 그 결제일로 옮긴다(지운 기록을 다시 만들지 않게). null = 꺼짐.

alter table public.accounts
  add column pay_day smallint check (pay_day between 1 and 31),
  add column close_day smallint check (close_day between 1 and 31),
  add column auto_pay_after integer;
