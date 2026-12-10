#!/bin/bash
# Xcode Cloud 가 저장소를 받은 직후 부른다. 워크스페이스 옆에 있어야 해서 여기 두고, 실제 일은 tool/xcode_cloud_prepare.sh 가 한다.
set -euo pipefail
exec "$(dirname "$0")/../../tool/xcode_cloud_prepare.sh" macos
