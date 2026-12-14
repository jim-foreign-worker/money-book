#!/bin/bash
# Xcode Cloud 빌드 준비: 저장소를 받은 직후, Xcode 가 빌드하기 전에 돈다.
#
#   ios/ci_scripts/ci_post_clone.sh   → tool/xcode_cloud_prepare.sh ios
#   macos/ci_scripts/ci_post_clone.sh → tool/xcode_cloud_prepare.sh macos
#
# - Xcode Cloud 는 고른 워크스페이스 «옆»의 ci_scripts 만 찾는다(저장소 맨 위에 두면 통째로 건너뛴다).
#   그래서 ios/·macos/ 에 한 줄짜리 징검다리를 두고 실제 일은 여기서 한다.
# - Xcode Cloud 에는 Flutter 가 없다: 받아서 깔고, pub get·pod install 과 Generated.xcconfig(서버 값·빌드 번호)를 만든다.
#   Xcode 는 flutter 명령 없이 xcodebuild 만 돌리므로, 서버 값은 여기서 Generated.xcconfig 의 DART_DEFINES 로 박는다.
# - 운영 빌드만 만든다(심사·배포 경로). 개발용은 이 맥에서 tool/env.sh dev 로 만든다.
#   서버 값은 워크플로 환경 변수(비밀)에서 읽는다: MB_SUPABASE_URL, MB_SUPABASE_KEY, MB_POWERSYNC_URL. 없으면 멈춘다.
# - 빌드 번호는 Xcode Cloud 의 CI_BUILD_NUMBER: App Store Connect 는 같은 버전에 같은 번호를 두 번 받지 않는다.
# - 마지막에 빌드에 담길 것을 센다. 하나라도 어긋나면 멈춘다(조용히 고장난 앱이 심사에 올라가지 않게).
set -euo pipefail

platform="${1:-}"
case "$platform" in
  ios|macos) ;;
  *) echo "사용법: tool/xcode_cloud_prepare.sh ios|macos" >&2; exit 64 ;;
esac

cd "$(dirname "$0")/.."
app_dir="$(pwd)"
echo "▸ 앱 폴더: $app_dir · 플랫폼: $platform"

# --- Flutter: GitHub 빌드(.github/workflows/windows-build.yml)와 같은 버전 ---------------
FLUTTER_VERSION="${FLUTTER_VERSION:-3.50.1}"
if ! command -v flutter >/dev/null 2>&1; then
  flutter_home="${CI_DERIVED_DATA_PATH:-$HOME}/flutter-sdk"
  if [ ! -x "$flutter_home/bin/flutter" ]; then
    echo "▸ Flutter $FLUTTER_VERSION 받는 중"
    git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$flutter_home"
  fi
  export PATH="$flutter_home/bin:$PATH"
fi
# head 로 자르면 안 된다: 처음 실행한 flutter 는 여러 줄을 쓰는데 head 가 먼저 닫으면 Broken pipe 로 죽는다(2026-12-14 Xcode Cloud).
flutter config --no-analytics >/dev/null
flutter_version="$(flutter --version)"
echo "${flutter_version%%$'\n'*}"
flutter precache "--$platform"

# --- 서버 값(운영) ---------------------------------------------------------------------
missing=()
for name in MB_SUPABASE_URL MB_SUPABASE_KEY MB_POWERSYNC_URL; do
  [ -n "${!name:-}" ] || missing+=("$name")
done
if [ ${#missing[@]} -gt 0 ]; then
  echo "🔴 워크플로 환경 변수가 없습니다: ${missing[*]}" >&2
  echo "   App Store Connect → Xcode Cloud → 워크플로 → 환경 → 환경 변수에 «비밀»로 넣어 주세요(docs/SERVER_SETUP.md)." >&2
  exit 1
fi
# 임시 파일에 쓴다: 이 맥에서 시험으로 돌려도 손으로 만든 cloud.prod.json 을 덮어쓰거나 지우지 않게.
config="$(mktemp "${TMPDIR:-/tmp}/moneybook-cloud.XXXXXX")"
trap 'rm -f "$config"' EXIT
python3 - "$config" <<'PY'
import json, os, sys
json.dump({
    "MB_ENV": "prod",
    "MB_SUPABASE_URL": os.environ["MB_SUPABASE_URL"],
    "MB_SUPABASE_KEY": os.environ["MB_SUPABASE_KEY"],
    "MB_POWERSYNC_URL": os.environ["MB_POWERSYNC_URL"],
    # 광고(선택): 없으면 운영 앱에 광고를 보이지 않는다(lib/services/ads.dart).
    "MB_ADMOB_IOS_BANNER": os.environ.get("MB_ADMOB_IOS_BANNER", ""),
}, open(sys.argv[1], "w"))
PY

# 운영 앱 id·이름: 개발용 덮어쓰기(Env.xcconfig)는 비워 둔다(저장소에 없는 파일이라 없으면 만든다).
: > ios/Flutter/Env.xcconfig
: > macos/Runner/Configs/Env.xcconfig
# 운영 AdMob 앱 ID(선택, 공개 값): 없으면 xcconfig 의 Google 시험 앱 ID 그대로.
if [ -n "${MB_ADMOB_IOS_APP_ID:-}" ]; then printf 'MB_ADMOB_APP_ID = %s\n' "$MB_ADMOB_IOS_APP_ID" > ios/Flutter/Env.xcconfig; fi

# --- CocoaPods: 플러그인은 Swift Package Manager 로 들어온다. Podfile 이 생겼을 때만 pod install ----
export LANG=en_US.UTF-8   # CocoaPods 는 UTF-8 로케일이 없으면 죽는다
use_pods=0
[ -f "$platform/Podfile" ] && use_pods=1
if [ "$use_pods" = 1 ] && ! command -v pod >/dev/null 2>&1; then
  echo "▸ CocoaPods 설치"
  HOMEBREW_NO_AUTO_UPDATE=1 brew install cocoapods
fi

# --- Flutter 설정만 만든다(빌드는 Xcode Cloud 가 한다) -----------------------------------
build_number="${CI_BUILD_NUMBER:-}"
args=(build "$platform" --config-only --release "--dart-define-from-file=$config")
[ -n "$build_number" ] && args+=("--build-number=$build_number")
flutter pub get
flutter "${args[@]}"
[ "$use_pods" = 1 ] && (cd "$platform" && pod install)

# --- 빌드 전 점검 ------------------------------------------------------------------------
if [ "$platform" = ios ]; then
  generated=ios/Flutter/Generated.xcconfig
  pods_config="ios/Pods/Target Support Files/Pods-Runner/Pods-Runner.release.xcconfig"
  plist=ios/Runner/Info.plist
  privacy=ios/Runner/PrivacyInfo.xcprivacy
  env_file=ios/Flutter/Env.xcconfig
  project=ios/Runner.xcodeproj/project.pbxproj
else
  generated=macos/Flutter/ephemeral/Flutter-Generated.xcconfig
  pods_config="macos/Pods/Target Support Files/Pods-Runner/Pods-Runner.release.xcconfig"
  plist=macos/Runner/Info.plist
  privacy=macos/Runner/PrivacyInfo.xcprivacy
  env_file=macos/Runner/Configs/Env.xcconfig
  project=macos/Runner.xcodeproj/project.pbxproj
fi

fail=0
ok()  { echo "  ✅ $1"; }
bad() { echo "  🔴 $1"; fail=1; }

echo "▸ 빌드 전 점검"
[ -s "$generated" ] && ok "Flutter 설정 파일" || bad "Flutter 설정 파일이 없습니다 ($generated)"
if [ "$use_pods" = 1 ]; then
  [ -s "$pods_config" ] && ok "CocoaPods 설정" || bad "pod install 결과가 없습니다 ($pods_config)"
fi
# Env.xcconfig 에는 운영 AdMob 앱 ID 가 들어갈 수 있다. 개발용 앱 id·이름 덮어쓰기만 없으면 된다.
! grep -qE '^[[:space:]]*(MB_BUNDLE_ID|MB_DISPLAY_NAME|PRODUCT_BUNDLE_IDENTIFIER)[[:space:]]*=' "$env_file" 2>/dev/null \
  && ok "운영 앱 id·이름 (개발용 덮어쓰기 없음)" || bad "Env.xcconfig 에 개발용 값이 남아 있습니다"
grep -q "PrivacyInfo.xcprivacy in Resources" "$project" && [ -s "$privacy" ] \
  && ok "개인정보 매니페스트" || bad "개인정보 매니페스트가 빌드에 들어가지 않습니다"
/usr/libexec/PlistBuddy -c "Print :ITSAppUsesNonExemptEncryption" "$plist" 2>/dev/null | grep -q false \
  && ok "암호화 신고 값" || bad "Info.plist 에 ITSAppUsesNonExemptEncryption = NO 가 없습니다"

# DART_DEFINES(쉼표로 이은 base64)를 풀어, 박힌 서버 값이 운영 값과 같은지 본다. 값 자체는 출력하지 않는다.
defines=$(sed -n 's/^DART_DEFINES=//p' "$generated")
python3 - "$defines" <<'PY' && ok "박힌 서버 값이 운영(환경 변수)과 같음" || bad "박힌 서버 값이 운영 값과 다릅니다"
import base64, os, sys
pairs = dict(base64.b64decode(p).decode().split("=", 1) for p in sys.argv[1].split(",") if p)
want = {k: os.environ[k] for k in ("MB_SUPABASE_URL", "MB_SUPABASE_KEY", "MB_POWERSYNC_URL")}
want["MB_ENV"] = "prod"
sys.exit(0 if all(pairs.get(k) == v for k, v in want.items()) else 1)
PY

if [ -n "$build_number" ]; then
  grep -q "^FLUTTER_BUILD_NUMBER=$build_number$" "$generated" && ok "빌드 번호 $build_number" || bad "빌드 번호가 $build_number 가 아닙니다"
fi

[ "$fail" -eq 0 ] || { echo "🔴 빌드 전 점검에 실패했습니다. 빌드를 멈춥니다." >&2; exit 1; }
echo "✅ 준비 완료"
