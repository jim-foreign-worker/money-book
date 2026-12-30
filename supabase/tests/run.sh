#!/bin/sh
# 로컬 Postgres(도커)에 마이그레이션을 적용하고 권한(RLS) 테스트를 돌린다. 끝나면 컨테이너를 지운다.
# 사용: sh supabase/tests/run.sh
set -e
cd "$(dirname "$0")/.."
NAME=moneybook-rls-test
docker rm -f $NAME >/dev/null 2>&1 || true
docker run -d --rm --name $NAME -e POSTGRES_PASSWORD=test postgres:16-alpine >/dev/null
trap 'docker rm -f $NAME >/dev/null 2>&1' EXIT
until docker exec $NAME pg_isready -U postgres -q 2>/dev/null; do sleep 1; done
sleep 1
run() { docker exec -i $NAME psql -U postgres -q -v ON_ERROR_STOP=1 < "$1"; }
run tests/stub_auth.sql
# 저장소(storage)·예약 작업(cron) 마이그레이션은 Supabase 의 storage 스키마·pg_cron 이 있어야 해서 여기서는 건너뛴다.
for f in migrations/*.sql; do
  case "$f" in *_storage.sql|*_cron.sql) continue ;; esac
  run "$f"
done
run tests/rls_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
run tests/family_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
run tests/sync_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
run tests/coupon_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
run tests/admin_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
run tests/no_ads_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
run tests/analytics_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
run tests/stats_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
run tests/stats_export_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
run tests/revenuecat_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
run tests/photo_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
run tests/card_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
# Edge Function 계산 부분(도커 필요 없음).
node --test tests/*_test.ts 2>&1 | grep -E 'ℹ (pass|fail)'
