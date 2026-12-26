-- 해외 결제: 계좌(카드)와 다른 통화로 결제한 거래.
-- - original_amount·original_currency: 실제로 결제한 외화 금액(기록용). 잔액·통계·예산은 지금처럼 amount(계좌 통화)로만 계산한다.
-- - billing_pending: amount 가 아직 환율로 계산한 예상 금액이다. 카드사 청구 금액이 나오면 amount 를 고치고 끈다.
-- 앱은 지출·수입에서만 쓴다. 구분 검사(check)는 걸지 않는다: 이 칸을 모르는 이전 앱이 이체로 바꾸면
-- 그 변경이 거부되어 되돌아가기 때문이다(환급 예정과 같다). 이전 앱이 넣는 행은 null·false.
alter table public.transactions
  add column original_amount numeric(24, 6) check (original_amount is null or original_amount > 0),
  add column original_currency text,
  add column billing_pending boolean not null default false,
  add constraint transactions_original_pair check ((original_amount is null) = (original_currency is null));
