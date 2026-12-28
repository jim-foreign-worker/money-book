#!/bin/bash
# 홈페이지를 만들어 공개 저장소 money-book-site 에 올린다(원본은 이 저장소의 website/ 하나뿐이다).
#   website/publish_site.sh
# 그 저장소의 변수 DEPLOY 가 on 이면 moneybookplus.com 에 바로 반영된다.
set -euo pipefail
cd "$(dirname "$0")"
HERE="$(pwd)"
REPO=jim-foreign-worker/money-book-site
CONFIG=../flutter_app/cloud.prod.json   # 운영 서버 주소와 공개(publishable) 키
export GH_TOKEN="${GH_TOKEN:-$(gh auth token --user jim-foreign-worker)}"
export CI=1   # 약관 빈칸이 있으면 멈춘다
MB_SUPABASE_URL=$(python3 -c "import json;print(json.load(open('$CONFIG'))['MB_SUPABASE_URL'])")
MB_SUPABASE_KEY=$(python3 -c "import json;print(json.load(open('$CONFIG'))['MB_SUPABASE_KEY'])")
export MB_SUPABASE_URL MB_SUPABASE_KEY
[ -n "$MB_SUPABASE_URL" ] && [ -n "$MB_SUPABASE_KEY" ]

rm -rf public
python3 build.py >/dev/null

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
g() { git -c credential.helper= -c credential.helper='!gh auth git-credential' "$@"; }
g clone -q --depth 1 "https://github.com/$REPO.git" "$work/site"
rsync -a --delete --exclude .git "$HERE/site_repo/" "$work/site/"
rsync -a "$HERE/public" "$HERE/fetch_mac_dmg.py" "$work/site/"
cd "$work/site"
git add -A
if git diff --cached --quiet; then echo "바뀐 것이 없습니다."; exit 0; fi
git diff --cached --stat | tail -1
git -c user.name=jim-foreign-worker -c user.email="$(git -C "$HERE" log -1 --format=%ae)" commit -qm "홈페이지 갱신"
g push -q origin HEAD:main
echo "올렸습니다: https://github.com/$REPO"
