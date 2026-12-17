# Windows 배포: Microsoft Store (2026-12-17 결정)

홈페이지 직접 다운로드가 아니라 **Microsoft Store** 로 낸다.
- 이유: 무료로 경고 없이 설치(Microsoft 가 MSIX 를 서명), 자동 업데이트를 스토어가 맡음.
- 직접 다운로드(서명 없는 설치 파일)는 받을 때마다 SmartScreen 경고가 뜬다. 나중에 스토어로 옮기면 덮어쓰기가 안 돼 재설치가 필요하다.
- `windows/installer/MoneyBook.iss`(Inno Setup 설치 파일)는 시험용으로만 쓴다.

## 계정
- Partner Center **회사 계정**(무료). 게시자 이름 **Studio417**(사업자 스튜디오417), 업무용 이메일 jim@studio417.com.
- 2026-12-17 가입 신청: 사업자등록증 업로드로 확인(D-U-N-S 는 아직 발급 전). "필수 실사" 검토 중 — 영업일 최대 2일, 끝나면 메일.
- 로그인은 사용자의 기존 Microsoft 계정(jim@studio417.com 으로 새 계정 만들기는 Microsoft 가 차단함).

## 빌드
- `.github/workflows/windows-build.yml` 을 Actions 에서 env=prod 로 돌린다.
- 결과 Artifacts: MSIX(스토어 제출용), 설치 파일(시험용), zip.
- 운영 빌드에는 저장소 비밀값 `PROD_SUPABASE_URL`, `PROD_SUPABASE_KEY`, `PROD_POWERSYNC_URL` 가 필요하다. 앱에 원래 들어가는 공개용 값이다.
- MSIX 신원 값: Partner Center 에서 앱 이름을 예약한 뒤 **앱 > 제품 관리 > 제품 ID** 의 다음 세 값을 `flutter_app/pubspec.yaml` 의 `msix_config` 에 넣는다(지금은 TODO).
  - Package/Identity/Name → `identity_name`
  - Package/Identity/Publisher → `publisher`
  - Package/Properties/PublisherDisplayName → `publisher_display_name`
- 스토어 버전은 `a.b.c.0`(끝자리 0). pubspec 버전 이름에 `.0` 을 붙인다. 한 번 올린 버전으로는 다시 올릴 수 없다.

## 등록 자료(제출 화면)
- 이름 예약: App Store 와 같은 「머니북 플러스 - 똑똑한 가계부」. 이미 쓰이고 있으면 「머니북 플러스」.
- 설명·키워드: docs/STORE_LISTING.md 의 언어별 문구를 그대로 쓴다. 영어 문구는 다른 언어 시장의 기본으로 쓴다.
- 개인정보 처리방침: https://moneybookplus.com/privacy/ (영어 https://moneybookplus.com/en/privacy/).
- 지원: https://moneybookplus.com/
- 연령 등급: IARC 설문(광고 있음, 사용자 간 공유 있음—가족 장부, 구매 없음).
- 스크린샷: Windows 앱 화면 1366×768 이상, 최소 1장(4장 권장). Windows PC 에서 찍거나 Mac 앱 화면의 창 안쪽만 잘라 쓴다.
- 가격: 무료. 시장: 전체(EU 포함).

## 남은 일
1. Partner Center 회사 계정 확인 완료 기다리기(메일).
2. 앱 이름 예약 → 제품 ID 세 값을 pubspec 에 넣고 운영 빌드.
3. Windows PC 에서 시험 설치(설치 파일 또는 MSIX).
4. 스토어 등록 자료 입력 → 제출.
5. 홈페이지 Windows 버튼을 스토어 페이지로 연결(website/build.py 의 windows url).
