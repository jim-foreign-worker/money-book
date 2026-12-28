# Windows 배포: Microsoft Store (2026-12-17 결정)

홈페이지 직접 다운로드가 아니라 **Microsoft Store** 로 낸다.
- 이유: 무료로 경고 없이 설치(Microsoft 가 MSIX 를 서명), 자동 업데이트를 스토어가 맡음.
- 직접 다운로드(서명 없는 설치 파일)는 받을 때마다 SmartScreen 경고가 뜬다. 나중에 스토어로 옮기면 덮어쓰기가 안 돼 재설치가 필요하다.
- `windows/installer/MoneyBook.iss`(Inno Setup 설치 파일)는 시험용으로만 쓴다.

## 계정
- Partner Center **회사 계정**(무료). 게시자 이름 **Studio417**(사업자 스튜디오417), 업무용 이메일 jim@studio417.com.
- 2026-12-17 가입 신청: 사업자등록증 업로드로 확인(신청 당시 D-U-N-S 발급 전). "필수 실사" 검토 중 — 영업일 최대 2일, 끝나면 메일.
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
- 개인정보 처리방침: https://studio417.com/ko/privacy/ (영어 https://studio417.com/privacy/). **아직 반영 전**(제출할 때 이 주소를 넣는다).
- 지원: 자주 묻는 질문 https://studio417.com/ko/moneybook/ (영어 https://studio417.com/moneybook/). **아직 반영 전.**
- 처리방침은 모든 앱 공통 문서 하나이고 원본은 `studio417-homepage` 저장소에만 있다(2026-12-28). 약관과 데이터 삭제 안내를 고칠 때는 이 저장소의 `website/src/legal` 과 `studio417-homepage` 저장소의 `moneybook/`, `ko/moneybook/` 을 함께 고친다.
- 연령 등급: IARC 설문(광고 있음, 사용자 간 공유 있음—가족 장부, 구매 없음).
- 스크린샷: Windows 앱 화면 1366×768 이상, 최소 1장(4장 권장). Windows PC 에서 찍거나 Mac 앱 화면의 창 안쪽만 잘라 쓴다.
- 가격: 무료. 시장: 전체(EU 포함).

## 준비된 자료 (2026-12-17)
- 스크린샷 1920×1080, 언어별 4장: `store_assets/final/windows/<ko|en|vi|es|id|ja|tr|fr>/`.
  - `python3 flutter_app/tool/store_shots/compose.py store_assets/raw/ipad-13/<언어> store_assets/final/windows/<언어> windows <언어>`.
  - 같은 Flutter 화면인 iPad 원본에서 상태 표시줄을 잘라 만든다. Windows PC 를 쓸 수 있게 되면 실제 Windows 화면으로 바꾼다.
- 상자 그림(1:1) 2160×2160: `store_assets/final/windows/box_art_2160.png`. 앱 아이콘 그림과 같고, `tool/app_icon/draw.py` 가 만든다.

## 제출 화면에 넣을 값
- 범주: 개인 금융(Personal finance). 보조 범주는 없음.
- 저작권: © 2026 Studio417
- 검색어(언어마다 최대 7개):
  - ko: 가계부, 용돈기입장, 가족 가계부, 공유 가계부, 지출 관리, 영수증, 환율
  - en: budget, expense tracker, family budget, shared budget, allowance, receipt, currency
  - 나머지 언어: STORE_LISTING.md 의 그 언어 키워드에서 앞쪽 7개.
- 제품 기능(최대 20개, 한 줄씩):
  - ko: 한 줄 입력("커피 4,000원") / 카드·은행 문자 붙여넣기 / 영수증 촬영 / 가족·연인·자녀와 함께 쓰는 공유 가계부 / 개인 계좌는 나만 보기 / 여러 통화와 그날 환율 / 예산 알림과 월·연 통계 / 고정 지출 자동 기록 / 환급 예정 표시 / 엑셀 가져오기·내보내기 / 휴대폰·태블릿·Mac·Windows 동기화
  - en: One-line entry ("Coffee 4.50") / Paste card and bank SMS / Scan receipts / Shared budgets with family, partner or kids / Personal accounts stay private / Multiple currencies at the day's rate / Budget alerts, monthly and yearly stats / Recurring entries / Mark expected refunds / Excel import and export / Sync across phone, tablet, Mac and Windows
- 이 버전의 새로운 기능: 첫 Windows 출시라 비워 둔다.
- 연령 등급(IARC 설문) 답:
  - 앱 종류: 게임 아님(유틸리티·생산성)
  - 폭력·성·약물·도박·욕설: 모두 없음
  - 사용자끼리 소통·콘텐츠 공유: 예. 초대한 가족끼리만 가계부를 함께 본다. 공개 채팅이나 공개 게시물은 없다.
  - 위치 공유: 없음 / 개인정보 수집: 이메일(로그인)
  - 디지털 구매: 없음 / 광고: Windows 앱에는 광고 없음(광고는 휴대폰 앱만)
- 시스템 요구: Windows 10 이상, x64.
- 계정 주소의 "시/도/지역" 칸이 경기도 대신 41 로 들어갔다. 실사에서 반려되면 Gyeonggi-do 로 고친다.

## 남은 일
1. Partner Center 회사 계정 확인 완료 기다리기(메일).
2. 앱 이름 예약 → 제품 ID 세 값을 pubspec 에 넣고 운영 빌드.
3. Windows PC 에서 시험 설치(설치 파일 또는 MSIX).
4. 스토어 등록 자료 입력 → 제출.
5. 홈페이지 Windows 버튼을 스토어 페이지로 연결: website/build.py DOWNLOADS 의 windows url 에 `https://apps.microsoft.com/detail/<스토어 ID>` 를 넣는다. 스토어 ID 는 이름 예약 뒤 제품 ID 페이지에 나온다.
