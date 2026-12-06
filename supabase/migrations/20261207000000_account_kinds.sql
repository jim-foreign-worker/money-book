-- 자산 기본 그룹 세분화: 선불카드(prepaidCard)·마이너스 통장(overdraft) 추가.
-- 'realEstate' 는 앱이 더는 만들지 않지만(기타로 읽음) 예전 데이터를 위해 허용해 둔다.
alter table public.accounts drop constraint if exists accounts_kind_check;
alter table public.accounts add constraint accounts_kind_check check (kind in
  ('cash','bank','creditCard','checkCard','prepaidCard','savings','investment','overdraft','loan','insurance','other','realEstate'));
