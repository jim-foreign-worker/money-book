#!/bin/sh
# 개발용 앱 자동 로그인(공용 테스트 계정)을 켠다: cloud.dev.json 에 MB_DEV_LOGIN_EMAIL·MB_DEV_LOGIN_CODE 를 넣는다.
# 계정은 개발 서버의 심사용 계정과 같다(서버 비밀값 REVIEW_EMAIL·REVIEW_CODE, docs/SERVER_SETUP.md 3-1).
# 값은 직접 입력한다(화면에 보이지 않고, 저장소에 들어가지 않는다: cloud.*.json 은 .gitignore).
# 끄기: sh tool/dev_login_setup.sh --off
# 서버 값도 같이 바꾸기: sh tool/dev_login_setup.sh --set-server  (개발 서버 REVIEW_EMAIL·REVIEW_CODE 를 입력한 값으로)
set -e
cd "$(dirname "$0")/.."
f=cloud.dev.json
[ -f "$f" ] || { echo "$f 가 없습니다" >&2; exit 1; }
if [ "${1:-}" = "--off" ]; then
  python3 - "$f" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d.pop("MB_DEV_LOGIN_EMAIL", None); d.pop("MB_DEV_LOGIN_CODE", None)
json.dump(d, open(p, "w"), indent=2); open(p, "a").write("\n")
PY
  echo "자동 로그인을 껐습니다. 앱을 다시 빌드하세요."
  exit 0
fi
printf '공용 테스트 계정 이메일 (개발 서버 REVIEW_EMAIL 과 같게): '
read -r email
printf '고정 코드 (REVIEW_CODE, 12자리 이상, 화면에 안 보임): '
stty -echo; read -r code; stty echo; echo
[ ${#code} -ge 12 ] || { echo "코드는 12자리 이상이어야 합니다" >&2; exit 1; }
MB_EMAIL="$email" MB_CODE="$code" python3 - "$f" <<'PY'
import json, os, sys
p = sys.argv[1]; d = json.load(open(p))
d["MB_DEV_LOGIN_EMAIL"] = os.environ["MB_EMAIL"].strip()
d["MB_DEV_LOGIN_CODE"] = os.environ["MB_CODE"].strip()
json.dump(d, open(p, "w"), indent=2); open(p, "a").write("\n")
PY
if [ "${1:-}" = "--set-server" ]; then
  ( cd .. && tool/supabase-dev.sh secrets set --remote "REVIEW_EMAIL=$email" "REVIEW_CODE=$code" ) \
    && echo "개발 서버의 심사용 계정 값도 같은 값으로 바꿨습니다." \
    || { echo "개발 서버 값 바꾸기에 실패했습니다" >&2; exit 1; }
fi
echo "넣었습니다. 개발용 앱을 다시 빌드하면 시작할 때 이 계정으로 로그인합니다."
