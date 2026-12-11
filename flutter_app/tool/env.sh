#!/bin/bash
# 개발용/운영용 앱을 골라 flutter 명령을 실행한다.
#
#   tool/env.sh dev  run -d <기기>              # 개발 서버에 붙는 "머니북 DEV"
#   tool/env.sh prod build ios --release         # 운영 서버에 붙는 "머니북"
#
# - 서버 주소·키는 cloud.<dev|prod>.json 에서 넣는다(저장소에 올리지 않는다, docs/SERVER_SETUP.md).
# - Android 는 MB_ENV 를 gradle 이 직접 읽어 앱 id·이름을 바꾼다.
# - iOS·macOS 는 Xcode 가 빌드 값을 못 읽으므로 여기서 Env.xcconfig 를 써서 앱 id·이름을 바꾼다.
#   끝나면 Env.xcconfig 를 비워 둔다: 이 스크립트 없이(Xcode 보관 등) 빌드해도 개발용 id·이름이 남지 않고 운영용이 된다.
set -euo pipefail

env="${1:-}"
case "$env" in
  dev|prod) shift ;;
  *) echo "사용법: tool/env.sh dev|prod <flutter 명령…>" >&2; exit 64 ;;
esac

cd "$(dirname "$0")/.."
config="cloud.$env.json"
[ -f "$config" ] || { echo "$config 이 없습니다(docs/SERVER_SETUP.md)." >&2; exit 66; }

reset_env() { : > ios/Flutter/Env.xcconfig; : > macos/Runner/Configs/Env.xcconfig; }
trap reset_env EXIT

if [ "$env" = dev ]; then
  printf 'MB_BUNDLE_ID = com.moneybookplus.app.dev\nMB_DISPLAY_NAME = 머니북 DEV\n' > ios/Flutter/Env.xcconfig
  printf 'PRODUCT_BUNDLE_IDENTIFIER = com.moneybookplus.app.dev\n' > macos/Runner/Configs/Env.xcconfig
else
  reset_env
  # 운영 AdMob 앱 ID(있으면). 없으면 xcconfig 의 시험 앱 ID 그대로.
  admob_ios="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("MB_ADMOB_IOS_APP_ID",""))' "$config")"
  if [ -n "$admob_ios" ]; then printf 'MB_ADMOB_APP_ID = %s\n' "$admob_ios" > ios/Flutter/Env.xcconfig; fi
fi

flutter "$@" --dart-define-from-file="$config"
