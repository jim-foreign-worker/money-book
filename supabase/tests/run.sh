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
run migrations/20261206000000_init.sql
run tests/rls_test.sql 2>&1 | grep -E 'NOTICE|ERROR|PASSED'
