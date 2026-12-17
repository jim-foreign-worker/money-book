-- 환급 예정.
-- 돈이 먼저 나갔지만 나중에 돌려받을 지출(결제 취소가 늦게 처리되는 교통비 등)에 표시한다.
-- 돌려받으면 사용자가 원래 지출을 지워 잔액을 맞추고, 돌려받지 못하면 표시만 푼다.
-- 앱은 지출에서만 이 표시를 쓴다. 구분 검사(check)는 걸지 않는다: 이 칸을 모르는 이전 앱이
-- 표시된 지출을 수입으로 바꾸면 그 변경이 거부되어 되돌아가기 때문이다. 이전 앱이 넣는 행은 기본값 false.

alter table public.transactions
  add column refund_pending boolean not null default false;
