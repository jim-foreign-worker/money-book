#!/bin/bash
# 개발 Supabase 에 마이그레이션·설정을 반영한다. 운영 연결(supabase/.temp)은 건드리지 않는다.
#
#   tool/supabase-dev.sh config diff          # 개발 서버와 무엇이 다른지
#   tool/supabase-dev.sh config push --yes    # 설정·메일 문구 반영
#   tool/supabase-dev.sh db push              # 마이그레이션 반영
#
# - supabase 폴더를 작업 폴더(기본 ~/.cache/money-book-supabase-dev)에 복사해 그쪽을 개발 서버에 연결한다.
# - 개발 서버 주소는 flutter_app/cloud.dev.json 에서 읽는다(저장소에 올리지 않는다, docs/SERVER_SETUP.md).
# - 복사본에만 개발용 앱 로그인 주소를 더한다. 운영 설정(supabase/config.jsonc)에는 넣지 않는다:
#   운영 서버가 개발용 앱 주소로 로그인 링크를 보내지 않게.
set -euo pipefail

cd "$(dirname "$0")/.."
config=flutter_app/cloud.dev.json
[ -f "$config" ] || { echo "$config 이 없습니다(docs/SERVER_SETUP.md)." >&2; exit 66; }
[ $# -gt 0 ] || { echo "사용법: tool/supabase-dev.sh <supabase 명령…>" >&2; exit 64; }

ref=$(python3 -c '
import json, sys, urllib.parse
host = urllib.parse.urlparse(json.load(open(sys.argv[1]))["MB_SUPABASE_URL"]).hostname or ""
print(host.split(".")[0] if host.endswith(".supabase.co") else "")
' "$config")
[ -n "$ref" ] || { echo "$config 의 MB_SUPABASE_URL 이 Supabase 주소가 아닙니다." >&2; exit 65; }

work="${MB_SUPABASE_DEV_WORKDIR:-$HOME/.cache/money-book-supabase-dev}"
mkdir -p "$work/supabase"
# .temp(연결 정보)·.branches 는 복사본 것을 그대로 둔다.
rsync -a --delete --exclude .temp --exclude .branches supabase/ "$work/supabase/"

python3 - "$work/supabase/config.jsonc" <<'PY'
import sys
path = sys.argv[1]
s = open(path, encoding="utf-8").read()
prod = '"com.moneybookplus.app://login-callback",'
assert s.count(prod) == 1, "config.jsonc 에서 앱 로그인 주소를 찾지 못했습니다"
s = s.replace(prod, prod + '\n      "com.moneybookplus.app.dev://login-callback",')
open(path, "w", encoding="utf-8").write(s)
PY

if [ "$(cat "$work/supabase/.temp/project-ref" 2>/dev/null)" != "$ref" ]; then
  supabase link --project-ref "$ref" --workdir "$work"
fi
supabase "$@" --workdir "$work"
