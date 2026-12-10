#!/bin/bash
# Android 출시용 업로드 키를 만들고 android/key.properties 에 연결한다. 한 번만 한다.
#
#   tool/android_upload_key.sh
#
# - 키 파일은 저장소 밖 ~/.money-book/upload-keystore.jks 에 둔다. key.properties 는 .gitignore 에 있다.
# - 비밀번호는 여기서 직접 입력한다(화면에 보이지 않는다). 대화·저장소·문서에 적지 않는다.
# - 🔴 키 파일과 비밀번호는 비밀번호 관리자 등에 따로 백업한다. 잃으면 Google Play 에 업로드 키 재설정을 요청해야 한다
#   (Play 앱 서명을 쓰면 앱 자체 서명 키는 Google 이 보관하므로 앱을 잃지는 않는다).
set -euo pipefail
cd "$(dirname "$0")/.."

dir="$HOME/.money-book"
store="$dir/upload-keystore.jks"
props="android/key.properties"
[ -e "$store" ] && { echo "이미 있습니다: $store (지우지 않습니다)" >&2; exit 1; }
[ -e "$props" ] && { echo "이미 있습니다: $props (지우지 않습니다)" >&2; exit 1; }
# macOS 의 /usr/bin/keytool 은 JDK 가 없으면 안내만 띄우는 껍데기다. Android Studio 에 든 JDK 를 먼저 쓴다.
keytool="/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool"
[ -x "$keytool" ] || keytool="$(command -v keytool || true)"
"$keytool" -help >/dev/null 2>&1 || { echo "keytool 을 찾지 못했습니다(Android Studio 설치 필요)." >&2; exit 1; }

read -r -s -p "키 비밀번호(6자 이상): " pass; echo
read -r -s -p "한 번 더: " again; echo
[ "$pass" = "$again" ] || { echo "두 비밀번호가 다릅니다." >&2; exit 1; }
[ ${#pass} -ge 6 ] || { echo "6자 이상이어야 합니다." >&2; exit 1; }

mkdir -p "$dir" && chmod 700 "$dir"
export MB_KEY_PASS="$pass"
# 인증서 이름은 스토어에 보이지 않는다. 앱 이름만 넣는다. PKCS12 는 키·저장소 비밀번호가 같다.
"$keytool" -genkeypair -keystore "$store" -storetype PKCS12 -alias upload -keyalg RSA -keysize 2048 -validity 10000 \
  -dname "CN=MoneyBook, O=MoneyBook" -storepass:env MB_KEY_PASS -keypass:env MB_KEY_PASS
chmod 600 "$store"

umask 077
{
  echo "# Android 출시 서명(tool/android_upload_key.sh 가 만듦). 저장소에 올리지 않는다."
  echo "storeFile=$store"
  echo "storePassword=$pass"
  echo "keyAlias=upload"
  echo "keyPassword=$pass"
} > "$props"
unset MB_KEY_PASS pass again

echo "✅ 만들었습니다: $store"
echo "   연결: flutter_app/$props"
echo "   🔴 키 파일과 비밀번호를 비밀번호 관리자 등에 백업하세요."
