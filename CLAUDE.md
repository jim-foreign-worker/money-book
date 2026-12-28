# CLAUDE.md — 머니북 플러스 (money-book)

작업을 시작하기 전에 **docs/HANDOFF.md** 를 읽는다. 지금 상태, 결정 사항, 남은 일, 비밀값 위치가 모두 정리돼 있다.

## 반드시 지킬 것

- 사용자에게 보내는 메시지·작업 목록·보고는 **한국어**로 쓴다.
- 새 기능은 `flutter_app/` 에 만든다. `App/`, `Packages/`(SwiftUI 첫 앱)는 보관용이다.
- 커밋은 `git -c user.name=jim-foreign-worker -c user.email=tolerance415@gmail.com commit …` 으로 한다. **푸시는 묻지 않고 한다**(2026-12-25 사용자 결정). 푸시 전에 비밀값·개인정보가 없는지 점검하고 테스트를 통과시킨다. `website/` 가 바뀌면 홈페이지가 바로 바뀌므로 푸시한 뒤 알린다.
- **공개 저장소다.** 비밀값·키·개인정보를 커밋하거나 채팅에 쓰지 않는다. `cloud.*.json` 은 gitignore 돼 있다.
- 서버 변경(마이그레이션·함수·config·PowerSync 규칙)은 **개발 서버에만** 먼저 넣는다. 운영은 사용자가 "한꺼번에 배포"라고 할 때 넣는다. 새 열이 생기는 마이그레이션은 앱보다 운영 서버에 먼저 넣는다.
- 빌드는 `flutter_app/tool/env.sh dev|prod <flutter 명령>` 으로만 한다.
- 화면 문구는 `tr(context, '한국어 원문')` 으로 쓰고, `assets/i18n/strings.json` 에 12개 언어를 모두 채운다.
- 운영 Mac 앱은 실행하지 않는다(실제 사용자 데이터). 시험은 개발 빌드(머니북 DEV)로 한다.
- 비밀번호·인증 코드·로그인·결제·심사 코드 입력은 사용자가 직접 한다.
- App Store Connect 에서 "앱 삭제"는 절대 누르지 않는다.
- **앱 빌드와 시험용 업로드(TestFlight·Play 내부 테스트)는 매번 사용자 승인을 받고** 한다(2026-12-25 사용자 결정). `flutter test`·`flutter analyze` 같은 코드 점검은 묻지 않고 돌린다.
- 스토어 배포·운영 서버 반영·Mac 릴리스처럼 밖으로 나가는 일은 매번 사용자 승인을 받는다.
- 코드리뷰를 마치면 검토한 커밋 범위를 `docs/CODE_REVIEWS.md` 에 적는다. "마지막 코드리뷰"는 이 기록을 기준으로 한다(2026-12-28 사용자 요청).

## 확인 명령

```bash
cd flutter_app && flutter test && flutter analyze
```
