#!/bin/bash
# 홈페이지에서 받는 Mac 앱(DMG)을 만든다: 빌드 → Developer ID 서명 → Apple 공증 → 업데이트 목록(appcast) 갱신.
#
#   tool/mac_release.sh build      # DMG 를 만들고 공증까지(아무 데도 올리지 않는다)
#   tool/mac_release.sh publish    # 만든 DMG 를 공개 저장소(money-book-site)의 Releases 에 올리고 website/src/mac/appcast.xml 을 갱신
#                                  # (홈페이지 반영은 그 뒤 커밋·푸시. 푸시 전에는 기존 사용자에게 업데이트 알림이 가지 않는다)
#
# 한 번만 준비하는 것(이 Mac 키체인에만 있다. 저장소·채팅에 올리지 않는다):
#   - Developer ID Application 인증서(팀 BDKHSJ35T5)
#   - 공증 자격 증명: xcrun notarytool store-credentials moneybook-notary --key … --key-id … --issuer …
#   - 업데이트 서명 키(EdDSA): 처음 build 때 Sparkle 의 generate_keys 가 만들고 키체인에 둔다.
#     잃어버리면 이미 설치된 앱이 새 업데이트를 거부한다 → generate_keys -x <파일> 로 내보내 안전한 곳에 보관.
#
# 버전은 pubspec.yaml 의 version(이름+빌드 번호)을 쓴다. 같은 빌드 번호로 두 번 올리지 않는다(Sparkle 은 빌드 번호로 새 버전을 안다).
set -euo pipefail

cd "$(dirname "$0")/.."
APP_ROOT="$(pwd)"
REPO_ROOT="$(cd .. && pwd)"
TEAM=BDKHSJ35T5
IDENTITY="Developer ID Application: Jimyeong Yu ($TEAM)"
NOTARY_PROFILE=moneybook-notary
BUNDLE_ID=com.moneybookplus.app
FEED_URL=https://moneybookplus.com/mac/appcast.xml
GH_REPO=jim-foreign-worker/money-book-site   # 공개 저장소(설치 파일·완성된 홈페이지). 앱 코드 저장소와 다르다
DMG_NAME=MoneyBook.dmg            # 홈페이지는 배포할 때 appcast 의 가장 새 버전을 가져가 /download/MoneyBook.dmg 로 준다
OUT="$APP_ROOT/build/mac_release"
APPCAST="$REPO_ROOT/website/src/mac/appcast.xml"

version_line=$(grep '^version:' pubspec.yaml | awk '{print $2}')
VERSION=${version_line%%+*}
BUILD=${version_line##*+}
TAG="mac-v$VERSION-$BUILD"

sparkle_bin() {
  local found
  found=$(find "$APP_ROOT/build/macos" "$HOME/Library/Developer/Xcode/DerivedData" -type f -path "*artifacts/sparkle/Sparkle/bin/$1" 2>/dev/null | head -1)
  [ -n "$found" ] || { echo "Sparkle 도구($1)를 찾지 못했습니다. 먼저 build 를 한 번 돌리세요." >&2; exit 69; }
  echo "$found"
}

cmd_build() {
  security find-identity -v -p codesigning | grep -q "$IDENTITY" || { echo "키체인에 '$IDENTITY' 인증서가 없습니다." >&2; exit 66; }
  rm -rf "$OUT"; mkdir -p "$OUT"

  echo "== 1/5 빌드 ($VERSION+$BUILD)"
  tool/env.sh prod build macos --release --dart-define=MB_DISTRIBUTION=direct
  local built="$APP_ROOT/build/macos/Build/Products/Release/MoneyBook.app"
  [ -d "$built" ] || { echo "빌드 결과가 없습니다: $built" >&2; exit 70; }
  ditto "$built" "$OUT/MoneyBook.app"
  local app="$OUT/MoneyBook.app"

  echo "== 2/5 업데이트 설정(Info.plist)"
  # 공개 키는 base64 44자. 키가 없으면 generate_keys -p 가 오류 문장을 '정상 종료'로 내보내므로 형식으로 가린다.
  local public_key key_re='^[A-Za-z0-9+/]{43}=$'
  public_key=$("$(sparkle_bin generate_keys)" -p 2>/dev/null || true)
  if ! [[ "$public_key" =~ $key_re ]]; then
    echo "업데이트 서명 키가 없어 새로 만듭니다(키체인에 저장)."
    "$(sparkle_bin generate_keys)" >/dev/null
    public_key=$("$(sparkle_bin generate_keys)" -p 2>/dev/null || true)
  fi
  [[ "$public_key" =~ $key_re ]] || { echo "업데이트 서명 키를 읽지 못했습니다: $public_key" >&2; exit 70; }
  local plist="$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :SUFeedURL string $FEED_URL" "$plist"
  /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $public_key" "$plist"
  /usr/libexec/PlistBuddy -c "Add :SUEnableInstallerLauncherService bool true" "$plist"   # 샌드박스 앱이 설치를 맡긴다
  /usr/libexec/PlistBuddy -c "Add :SUEnableAutomaticChecks bool true" "$plist"            # 처음 실행 때 묻지 않고 자동 확인
  /usr/libexec/PlistBuddy -c "Add :SUScheduledCheckInterval integer 86400" "$plist"       # 하루 한 번

  echo "== 3/5 서명(안쪽부터)"
  sign() { codesign --force --timestamp --options runtime --sign "$IDENTITY" "$@"; }
  local sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
  if [ -d "$sparkle" ]; then
    sign "$sparkle/XPCServices/Installer.xpc"
    sign --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
    sign "$sparkle/Autoupdate"
    sign "$sparkle/Updater.app"
    sign "$app/Contents/Frameworks/Sparkle.framework"
  else
    echo "Sparkle.framework 가 앱 안에 없습니다." >&2; exit 70
  fi
  find "$app/Contents/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) ! -name Sparkle.framework -print0 |
    while IFS= read -r -d '' f; do sign "$f"; done
  sign --entitlements macos/Runner/DirectRelease.entitlements "$app"
  codesign --verify --deep --strict --verbose=1 "$app"

  echo "== 4/5 DMG"
  # 설치 창 모양(배경·아이콘 자리)은 tool/dmg/settings.py. dmgbuild 는 처음 한 번 build/ 아래에만 설치한다.
  local venv="$APP_ROOT/build/dmg_venv"
  [ -x "$venv/bin/dmgbuild" ] || { python3 -m venv "$venv"; "$venv/bin/pip" install -q dmgbuild==1.6.5; }
  # 같은 이름의 창이 열려 있으면 배경 위치가 '이름 1' 로 잘못 들어가 다른 Mac 에서 배경이 안 나올 수 있다.
  local volume="MoneyBook $VERSION"
  [ ! -e "/Volumes/$volume" ] || { echo "'$volume' 설치 창이 열려 있습니다. 꺼낸 뒤 다시 돌리세요." >&2; exit 73; }
  "$venv/bin/dmgbuild" -s tool/dmg/settings.py -D app="$app" -D background=tool/dmg/background.tiff "$volume" "$OUT/$DMG_NAME"
  codesign --timestamp --sign "$IDENTITY" "$OUT/$DMG_NAME"

  echo "== 5/5 Apple 공증(몇 분 걸린다)"
  xcrun notarytool submit "$OUT/$DMG_NAME" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$OUT/$DMG_NAME"
  xcrun stapler validate "$OUT/$DMG_NAME"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$OUT/$DMG_NAME"

  echo "완료: $OUT/$DMG_NAME ($(du -h "$OUT/$DMG_NAME" | cut -f1)) — 올리려면 tool/mac_release.sh publish"
}

cmd_publish() {
  # 이 Mac 의 gh 활성 계정은 회사 계정이라 이 저장소에 릴리스를 못 만든다: 저장소 주인 계정의 토큰을 쓴다.
  export GH_TOKEN="${GH_TOKEN:-$(gh auth token --user jim-foreign-worker 2>/dev/null || true)}"
  [ -f "$OUT/$DMG_NAME" ] || { echo "먼저 tool/mac_release.sh build" >&2; exit 66; }
  xcrun stapler validate "$OUT/$DMG_NAME" >/dev/null
  if gh release view "$TAG" --repo "$GH_REPO" >/dev/null 2>&1; then
    echo "$TAG 릴리스가 이미 있습니다. pubspec.yaml 의 빌드 번호를 올리세요." >&2; exit 65
  fi

  echo "== 업데이트 목록(appcast) 갱신"
  local feed="$OUT/feed"
  rm -rf "$feed"; mkdir -p "$feed"
  [ -f "$APPCAST" ] && cp "$APPCAST" "$feed/appcast.xml"
  cp "$OUT/$DMG_NAME" "$feed/$DMG_NAME"
  # 이번 파일만 이번 릴리스 주소로. 예전 항목(appcast.xml 에 이미 있는 것)은 그대로 둔다.
  "$(sparkle_bin generate_appcast)" --download-url-prefix "https://github.com/$GH_REPO/releases/download/$TAG/" \
    --maximum-versions 10 "$feed"
  mkdir -p "$(dirname "$APPCAST")"
  cp "$feed/appcast.xml" "$APPCAST"

  echo "== GitHub Releases 에 올림 ($TAG)"
  gh release create "$TAG" "$OUT/$DMG_NAME" --repo "$GH_REPO" --latest \
    --title "MoneyBook for Mac $VERSION ($BUILD)" --notes "머니북 Mac 앱 $VERSION ($BUILD)"

  echo "완료. 이제 website/src/mac/appcast.xml 을 커밋·푸시하면 홈페이지와 기존 사용자 업데이트 알림에 반영된다."
}

case "${1:-}" in
  build) cmd_build ;;
  publish) cmd_publish ;;
  *) echo "사용법: tool/mac_release.sh build|publish" >&2; exit 64 ;;
esac
