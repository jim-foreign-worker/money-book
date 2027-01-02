# 머니북 플러스 인수인계 문서

> 2026-12-25 기준. 다른 개발자, 다른 프로젝트, 다른 Claude 계정이 이어서 작업할 수 있도록 지금까지의 작업을 모두 정리했다.
> **이 문서를 먼저 읽고**, 자세한 내용은 아래 "문서 지도"에 있는 개별 문서를 본다.
> 문서끼리 내용이 다르면 **날짜가 늦은 쪽**이 맞다. 같은 날짜라면 이 문서가 맞다.

---

## 0. 한눈에 보기

| 항목 | 값 |
|---|---|
| 앱 이름 | 머니북 플러스 (영문 MoneyBook Plus). 스토어 이름은 "머니북 플러스 - 똑똑한 가계부" (영어 "MoneyBook Plus - Smart Budget") |
| 앱 ID (번들/패키지) | 운영 `com.moneybookplus.app`, 개발 `com.moneybookplus.app.dev` ("머니북 DEV") |
| 홈페이지 | https://moneybookplus.com (GitHub Pages, `website/`) |
| 저장소 | https://github.com/jim-foreign-worker/money-book (**공개 저장소**, 비밀값은 절대 올리지 않는다) |
| 판매자 | 개인사업자 Studio417(스튜디오417). App Store 는 개인 계정, Microsoft Store 는 회사 계정 |
| 기술 | Flutter (Android·iOS·macOS·Windows) + Supabase(서울) + PowerSync(일본) |
| 지원 언어 | 12개: ko, en, vi, zh(간체), ja, th, id, ru, es, pt, tr, fr |

### 플랫폼별 상태

| 플랫폼 | 상태 | 비고 |
|---|---|---|
| **iOS** | **1.0.2 출시 중** (App Store id `6847142923`) | 12-18 판매를 중단했다가 12-19 재개(174개국, 중국 본토 제외). 12-25 한국·미국·일본과 EU 27개국 조회에서 확인. **1.0.2(10) 12-26 14:43 자동 출시**(12-25 제출, 한국·미국·베트남 조회에서 확인) |
| **macOS** | **1.0.3(4) 직접 배포 중**(12-27) (DMG + Sparkle 자동 업데이트) | GitHub Releases `mac-v1.0.3-4`, 공증 완료. App Store 맥 버전은 없음 |
| **Windows** | 준비 완료, **Microsoft Store 계정 확인 대기** | 회사 계정(Studio417) 실사 대기(12-17 신청, 그 뒤 상태는 다시 확인하지 않았다). 자료는 `docs/WINDOWS_STORE.md` |
| **Android** | **1.0.2(3) 정식 출시 심사 중** (12-24 제출, 12-25 09:34 하노이 시간 확인) | Google Play **조직 계정**(Studio417). 승인되면 바로 모든 국가에 공개된다. 기록은 `docs/PLAY_STORE.md` §5 |
| EU 27개국 (App Store) | **노출됨** (12-25 조회) | 27개국 모두 App Store 조회에 앱이 나온다. 12-21 에는 독일에 없었다. DSA 거래자 심사가 끝난 것으로 보이지만 ASC 화면으로는 아직 확인하지 않았다 |

### 광고 (AdMob, 12-25 기준)

| 항목 | 상태 |
|---|---|
| 게시자 ID | `pub-5328329108399877`. 계정 유형은 **개인**(바꿀 수 없음). app-ads.txt 정상 |
| 계정 승인 | **승인되지 않음(두 번째)**. 12-25 에 열면 "최종 승인 대기 중: 계정이 승인되지 않았습니다" 화면만 나온다. 적힌 항목은 "AdMob 프로그램 정책 준수" 하나이고 구체적인 사유는 없다. 12-17 에도 같은 화면이 나와 다시 제출했었다. 지금은 앱 목록·보고서를 볼 수 없다. **다시 제출은 보류**(12-25 사용자 결정) |
| iOS 앱 | 마지막 확인(12-21) "준비 중 · 검토 중". App Store(6847142923)에 연결돼 있음 |
| Android 앱 | 마지막 확인(12-21) "검토 필요". Play 출시 후 스토어를 연결해야 한다. 12-24 스토어판 시험에서 광고는 no fill(코드 3) |
| 정책 위반 | 마지막 확인(12-21) 정책 센터에 문제 없음. 지금은 볼 수 없다 |
| 수익 | $0, 광고 요청 0건 (마지막 확인 12-21) |
| PC 앱(Mac·Windows) | AdMob 이 PC 를 지원하지 않아 **자체 광고 칸**을 쓴다. 내용은 `website/src/ads/house.json` 이고, 지금은 앱 홍보 2종 |

---

## 1. 문서 지도

| 문서 | 내용 |
|---|---|
| **docs/HANDOFF.md** (이 문서) | 전체 상태, 결정 사항, 남은 일, 작업 규칙 |
| `CLAUDE.md` (저장소 최상위) | Claude 가 이 저장소에서 일할 때 지킬 규칙 요약 |
| `docs/CROSS_PLATFORM.md` | 4개 플랫폼 설계 정본: 셀링 포인트, 데이터 모델, 역할(가족·자녀), 동기화, 보안 |
| `docs/SERVER_SETUP.md` | Supabase·PowerSync 설정, 개발/운영 분리, 심사관 로그인, Xcode Cloud, Android 서명, AdMob, RevenueCat 켜는 순서 |
| `docs/STORE_LISTING.md` | 12개 언어 스토어 문구(이름·부제·키워드·설명). §4-4 언어별 개인정보처리방침 주소 |
| `docs/PLAY_STORE.md` | Google Play 앱 값, 올린 자료, 설문 답, 날짜별 진행 기록, 콘솔 요령 |
| `docs/WINDOWS_STORE.md` | Microsoft Store 계정, 빌드, 제출 값, 남은 일 |
| `docs/MARKETING_PLAN.md` | 마케팅 첫 타깃(국제결혼 가정·해외 한국인), 예산 |
| `docs/APP_REVIEW_REPLY_2026-12-15.md` | 첫 심사(Guideline 2.1) 회신 원문 |
| `docs/specs/PRODUCT_PLAN_2026-12-05.md` | **최초 기획서** (편한가계부·나의 예산북 벤치마킹, 기능 ID F01~F28) |
| `docs/specs/RECONCILE_SPEC_2026-12-06.md` | **은행·경비정산 자동 대사 기능 사양서** |
| `docs/specs/APPLE_DESIGN_NOTES_2026-12-18.md` | Apple 디자인 원칙 정리와 머니북 적용 메모 |
| `README.md` | 첫 SwiftUI 앱 설명. 앞부분은 옛 내용이고, Flutter 는 맨 아래에 있다 |

---

## 2. 저장소 구조

```
flutter_app/            ★ 지금의 앱 (Android·iOS·macOS·Windows). 새 작업은 여기서 한다
  lib/core/             UI 와 무관한 핵심 로직 (환율·통계·엑셀·영수증·대사)
  lib/data/             로컬 DB(PowerSync SQLite)·저장소
  lib/features/         화면 (transactions, accounts, statistics, settings, spreadsheet, rates, account)
  lib/services/         동기화·광고·사진·OCR·자체 광고(house_ads.dart)
  lib/ui/               공통 위젯 (components.dart: showUndoMessage 등)
  assets/i18n/strings.json   화면 문구 번역 (한국어 문장이 키, 12개 언어)
  tool/env.sh           ★ 개발/운영 빌드는 반드시 이 스크립트로
  tool/mac_release.sh   Mac DMG 빌드·공증·배포
  tool/store_shots/     스토어 스크린샷 합성
  test/                 테스트 422개 (flutter test)
supabase/               서버 정본: migrations, functions(review-login, storage-cleanup, revenuecat-webhook),
                        config.jsonc, templates(인증 메일 12개 언어), powersync(동기화 규칙), tests
website/                홈페이지 (build.py → GitHub Actions pages.yml 이 배포)
  src/ads/house.json    PC 앱 자체 광고 내용 (푸시하면 바뀐다)
  src/mac/appcast.xml   Sparkle 업데이트 목록
  fetch_mac_dmg.py      배포 때 최신 DMG 를 /download/MoneyBook.dmg 로 함께 올림(GitHub Pages 전송량은 한 달 약 100GB 권장)
store_assets/           스토어 자료 (final/ios-6.3, ios-6.9, ipad-13, windows, android, play / play_text: Play 문구 12개 언어)
tool/                   apple_client_secret.py, email_langs.py, supabase-dev.sh
.github/workflows/      pages.yml(홈페이지), windows-build.yml(Windows 빌드·설치 파일·MSIX)
App/, Packages/, project.yml   첫 SwiftUI+iCloud 앱 (보관용, 더 이상 개발하지 않음)
```

- Flutter 폴더 이름이 `app/` 이 아니고 `flutter_app/` 인 이유: macOS 는 파일 이름의 대소문자를 구분하지 않아 `app/` 과 `App/` 이 섞인다.

---

## 3. 작업 규칙 (꼭 지킬 것)

1. **커밋 신원**: `git -c user.name=jim-foreign-worker -c user.email=tolerance415@gmail.com commit …`. Claude 가 커밋할 때는 메시지 끝에 `Co-Authored-By:` 줄을 붙인다.
2. **푸시는 묻지 않고 한다**(12-25 사용자 결정). 푸시 전에 비밀값·개인정보를 점검하고 테스트를 통과시킨다. `website/` 가 바뀌면 홈페이지가 바로 바뀐다(pages.yml). **앱 빌드와 시험용 업로드(TestFlight·Play 내부 테스트)는 매번 승인**을 받는다. 코드 점검(`flutter test`·`flutter analyze`)은 묻지 않는다. 스토어 심사 제출·운영 서버 반영·Mac 공개 배포도 매번 승인을 받는다.
3. **서버 변경은 개발 서버에만** 먼저 넣는다. 운영 서버에는 사용자가 "한꺼번에 배포"라고 할 때 모아서 넣는다. 아직 운영에 안 들어간 변경은 목록으로 쌓아 두고 보고할 때마다 알린다.
4. **마이그레이션 순서**: 새 열이 생기는 마이그레이션은 **운영 서버에 먼저** 넣고, 그다음에 그 열을 쓰는 앱을 내보낸다. 서버에 없는 열을 올리면 동기화 업로드가 거부된다.
5. **비밀값은 저장소·채팅에 쓰지 않는다**(공개 저장소다). 어디에 있는지는 §6 에 적었다.
6. **비밀번호·인증 코드·로그인·결제**는 사용자가 직접 입력한다.
7. **화면 문구는 12개 언어를 모두** 채운다. 키는 한국어 원문이다. `strings_complete_test` 가 빠진 언어를 잡는다. 번역은 Claude 초안이고, 원어민 검토는 아직 안 했다.
8. **운영 Mac 앱을 실행하지 않는다**(실제 사용자 데이터와 같은 DB 를 쓴다). 시험은 개발 빌드로 한다.
9. ASC(App Store Connect)에서 **"앱 삭제"는 절대 누르지 않는다**(되돌릴 수 없음). 판매를 멈추려면 "가격 및 사용 가능 여부"에서 국가를 해제한다.
10. studio417.com 의 **MX 레코드는 지우지 않는다**(사업자 메일이 이 레코드로 받는다).
11. 사용자에게 보내는 메시지는 **한국어**로 쓴다.

---

## 4. 개발 방법

```bash
cd flutter_app
flutter test                                   # 테스트 422개
flutter analyze                                # info 6개는 원래 있음
tool/env.sh dev run -d <기기>                  # 개발 서버에 붙는 "머니북 DEV"
tool/env.sh dev build ios --simulator --debug  # 시뮬레이터용 개발 빌드
tool/env.sh prod build appbundle               # Android 운영 aab (업로드 키로 서명)
sh ../supabase/tests/run.sh                    # 서버 권한(RLS) SQL 테스트 (도커 필요)
```

- `cloud.dev.json` 과 `cloud.prod.json` 은 저장소에 없다(gitignore). 서버 주소·공개 키·AdMob ID 가 들어 있으니 소유자에게 받는다. 형식은 `docs/SERVER_SETUP.md` §3 에 있다.
- 개발 앱은 `cloud.dev.json` 의 `MB_DEV_LOGIN_*` 값으로 자동 로그인한다(`tool/dev_login_setup.sh`).
- Android 에뮬레이터는 `MoneyBook_API_35` 를 쓴다.
- 영수증 글자 인식은 Android 가 ML Kit(한국어 모델 포함), iOS·Mac 이 Vision(MethodChannel `moneybook/ocr`)이다.

### 배포 절차

| 대상 | 방법 |
|---|---|
| **iOS** | pubspec 의 버전과 빌드 번호를 올리고 커밋·푸시 → ASC 웹의 Xcode Cloud 메뉴에서 워크플로 "Default"(main, 수동 시작)를 실행 → TestFlight 의 「내부 테스터」 그룹에 **빌드를 직접 넣는다**(그룹은 "모든 빌드"로 돼 있지만 Xcode Cloud 빌드 6~8번이 자동으로 들어가지 않았다. 12-25 확인. API: `POST /v1/betaGroups/<그룹>/relationships/builds`, 빌드의 `internalBuildState` 가 `IN_BETA_TESTING` 이면 테스터에게 보인다) → 버전 페이지에서 심사 제출. 심사 전에 **REVIEW_CODE 를 다시 켠다**(§6) |
| **macOS** | 빌드 번호를 올리고 `flutter_app/tool/mac_release.sh build` → `publish` 실행. gh 명령은 `GH_TOKEN=$(gh auth token --user jim-foreign-worker)` 가 필요하다 → appcast 를 커밋·푸시. 서명은 Developer ID(팀 BDKHSJ35T5, 2028-01 만료), 공증은 키체인 프로필 `moneybook-notary` |
| **Android** | 빌드 번호를 올리고(3은 이미 씀) `env.sh dev build apk --release` 로 출시 방식 시험 → `env.sh prod build appbundle --release` → Play Console 내부 테스트에 올려 확인 → 같은 파일을 라이브러리에서 골라 프로덕션 버전 작성 → 사용자 승인 뒤 게시 개요에서 심사 전송. AAB 는 저장소에 올리지 않는다 |
| **Windows** | GitHub Actions `windows-build.yml` (운영 비밀값 PROD_* 사용). MSIX 신원 값은 스토어 이름 예약 뒤에 채운다 |
| **홈페이지** | main 에 푸시하면 pages.yml 이 배포한다. 가끔 "No artifacts named github-pages" 로 실패하는데, `gh run rerun` 하면 된다 |
| **서버** | `supabase/` 가 정본이다. 개발 서버는 `tool/supabase-dev.sh`(복사본 `--workdir` 에 link)로 넣는다. 운영은 일괄 반영 때 `supabase db push` / `functions deploy` / `config push` |

---

## 5. 서버와 외부 서비스

| 서비스 | 운영 | 개발 | 메모 |
|---|---|---|---|
| Supabase | `avsgjthrpxohsqrnmnbw` (서울, 조직 studio417 무료) | money-book-dev (서울) | 마이그레이션은 운영·개발 모두 `20261218000000_refund_pending` 까지 같다 |
| PowerSync | 운영 인스턴스 (JP) | `development` 인스턴스 (JP) | 개인정보처리방침에 처리 위치를 "일본"으로 적었다. 리전을 바꾸면 방침도 고쳐야 한다 |
| 메일 | Resend, `no-reply@moneybookplus.com` (도쿄 리전, DNS 는 가비아) | 같음 | Supabase 실제 메일 한도는 시간당 30통(대시보드가 기준) |
| 약관·방침·지원·삭제 문서 | 처리방침 https://studio417.com/moneybook/privacy/ , 약관 `/terms/`, 지원 `/support/#money`, 데이터 삭제 `/delete/#money`. 한국어는 `studio417.com/ko/` 아래 같은 경로, 나머지 언어는 모두 영어 | | 처리방침·약관·고객 지원·데이터 삭제 문서의 원본은 `studio417-homepage` 저장소에만 있다(2026-12-28 확정). 이 저장소에서 문서를 따로 만들거나 고치지 않고, 앱과 다르면 문구·실제 동작·근거·제안 문구를 정리해 사용자에게 준다. 앱 코드는 `lib/services/legal_links.dart`(다음 빌드부터). 스토어는 **아직 반영 전**. 남은 순서는 아래 「문서 주소 이전」 |
| 도메인 | moneybookplus.com (가비아) | | studio417.com 은 Studio417 회사 홈페이지다(12-28부터, 전에는 moneybookplus.com 으로 넘겼다). 별도 저장소 `jim-foreign-worker/studio417-homepage`(GitHub Pages, 옛 이름 `studio417-redirect`) |
| AdMob | 게시자 pub-5328329108399877 | 시험 광고 | 앱 ID·배너 단위 ID 는 `cloud.prod.json` 과 Xcode Cloud 환경 변수에 있다 |
| RevenueCat | **꺼져 있음** | | 코드는 준비돼 있다(revenuecat-webhook, rc_apply, entitlements). 켜는 순서는 SERVER_SETUP §3-5 |
| 관리 페이지 | https://moneybookplus.com/admin/coupons/ | | 쿠폰 발급·광고 없음 토글. 관리자는 app_admins 테이블 |

---

## 6. 비밀값과 키는 어디에 있나 (값은 여기 쓰지 않는다)

| 무엇 | 어디 |
|---|---|
| 서버 주소·공개 키·AdMob ID | `flutter_app/cloud.dev.json`, `cloud.prod.json` (gitignore, 소유자 맥) |
| 홈페이지 빌드용 | GitHub 저장소 변수 `MB_SUPABASE_URL`, `MB_SUPABASE_KEY` (공개 키) |
| Windows 운영 빌드 | GitHub 저장소 비밀값 `PROD_*` |
| iOS 운영 빌드 | Xcode Cloud 환경 변수 (`MB_ADMOB_IOS_APP_ID`, `MB_ADMOB_IOS_BANNER` 등) |
| 심사관 로그인 | Supabase secrets `REVIEW_EMAIL`, `REVIEW_CODE`, `REVIEW_CODE_UNTIL`. 지금 값(12-24 교체)은 2027-03-31T15:00Z 이후 저절로 꺼진다. App Store 심사 정보도 12-25 에 같은 코드로 바꿨다. 다음 심사 때 `supabase secrets set REVIEW_CODE=<12자 이상>` 로 사용자가 직접 넣는다 |
| Apple 로그인 시크릿(JWT) | `tool/apple_client_secret.py` 로 만들어 Supabase 에 넣는다. **개발·운영 모두 2027-06-12 만료**이므로 그 전에 다시 만든다 |
| 대시보드가 통계 합계를 읽는 열쇠 | Supabase secrets `STATS_EXPORT_KEY`(아직 넣지 않음) |
| Android 업로드 키 | `~/.money-book/upload-keystore.jks`. 비밀번호는 사용자 비밀번호 관리자에 있다 |
| Sparkle 업데이트 서명 키(EdDSA) | 소유자 맥 키체인. 백업은 끝났다 |
| Mac 공증 | 키체인 프로필 `moneybook-notary` |
| App Store Connect API 키 (앱 관리 권한) | 소유자 맥 `~/.appstoreconnect/private_keys/` 의 `.p8` 과 `config.json`(키 ID·Issuer ID). 12-25 앱·버전·빌드·Xcode Cloud 읽기 확인. 같은 팀의 `notarytool` 키는 Mac 공증용으로 보이니 폐기하지 않는다. 이 키로 같은 계정의 다른 앱도 보이므로 머니북 앱만 다룬다 |
| SMTP 키 등 | Supabase 대시보드에만 있다 |

---

## 7. 지금까지 한 일 (시간순)

| 날짜 | 한 일 |
|---|---|
| 12-05 | 편한가계부·나의 예산북을 분석한 **기획서** 작성 (docs/specs/PRODUCT_PLAN) |
| 12-05~06 | SwiftUI + SwiftData/CloudKit 첫 앱(App/, Packages/). 다중 통화·거래일 환율·엑셀 업로드/다운로드·영수증 OCR·카드 문자 읽기·예산·은행 명세서 대사(docs/specs/RECONCILE_SPEC) |
| 12-06 | **Flutter 로 4개 플랫폼 전환** 결정·이식(테스트 211개). 이름 MoneyBook, 도메인 moneybookplus.com, 앱 ID `com.moneybookplus.app`. 셀링 포인트: ①가족 공동 재산 ②연인·친구 여행 통장 ③**자녀 소비 습관 살피기(가장 큼)** |
| 12-07 | Supabase 서버 가동, 개발/운영 분리, 로그인(Apple·Google·매직링크), 쿠폰(홈페이지 /account/ 에서만 입력, 앱 안에서는 금지 = 스토어 규정 3.1.1), 사진 동기화, 카드 선결제, 개인정보처리방침·약관·계정 삭제(한·영·베) |
| 12-11 | AdMob 배너(비맞춤·G등급, 자녀 화면·데스크톱·광고 없음 계정 제외), RevenueCat 코드 준비(첫 출시에는 끔), Android 업로드 키, Apple 개발자 가입 |
| 12-12 | 언어를 12개로 확대, 인증 메일 12개 언어, **가족 초대 무료**(유료 예정 기능은 2027-06까지 무료라고 FAQ 에 약속), 사용 통계 |
| 12-14 | Apple 개발자 승인(팀 BDKHSJ35T5), ASC 앱 생성, Xcode Cloud, TestFlight |
| 12-15 | iOS 1.0 심사 제출 → 2.1 정보 요청에 회신 |
| 12-17 | **iOS 1.0 출시.** Mac DMG 직접 배포(Sparkle). 1.0.1 심사 제출(환급 예정 기능, ja·tr·fr 스토어). Windows 는 Microsoft Store 로 결정, 회사 계정 신청 |
| 12-18 | iOS 1.0.1 출시. Windows 스토어 자료(커밋 27183ef). PC 자체 광고(872af57). studio417.com 넘김. Mac 1.0.2(3) 배포. ASC 기본 언어를 영어(미국)로 변경(1.0.2 버전부터 적용). apple-design 정리 문서. **터치감 개선 7건(7e0f0bd)**: 밀어서 지우기 되돌리기(4초), 진동, 저장 알림, 빠른 입력 유지, 큰 글씨 달력, 날짜 전환, 달 이동 버튼 설명 |
| 12-18 | 사용자 요청으로 iOS 판매 중단(174개국 해제, 앱 삭제 아님) |
| 12-19 | 판매 재개(174개국, 중국 본토는 ICP 신고가 필요해 원래대로 제외). AdMob 점검 |
| 12-20 | 스토어 재노출 확인(kr·jp·gb·ca·au·vn 검색됨, 미국 검색은 반영 중, 페이지는 열림). AdMob 재점검. **이 인수인계 문서와 기획서 3종을 저장소에 넣음** |
| 12-21 | 미국 App Store 검색에도 1.0.1 이 나옴(판매 재개 반영 끝). AdMob 재점검: 계정 인증 진행 중, iOS 앱 검토 중 |
| 12-23 | **카드 연결 계좌 필수**(체크카드는 은행에서 바로 차감, 신용카드는 결제일 대금에서 선결제 반영), 자산 순서 위/아래 이동(78bee0b) |
| 12-24 | Google Play 조직 계정 확인 완료(전화번호 인증 포함). **안드로이드 출시 빌드 버그 2건 수정**: 켜자마자 멈춤(6abaad5), 영수증 인식 실패(dbbb70c). 운영 AAB 1.0.2(3) 제작. Play 앱 생성, 스토어 문구 12개 언어·이미지, 앱 설정 12개. 운영 서버 심사 코드 교체(2027-03-31T15:00Z 까지). 내부 테스트 출시 → 에뮬레이터에서 스토어판 확인(Google 로그인·동기화·영수증 인식 정상) → **정식 출시 심사 제출** |
| 12-25 | App Store 가 EU 27개국에서도 조회됨. Play 는 심사 중. **AdMob 계정이 다시 "승인되지 않음"** 으로 나옴(§0 광고 표). 문서 전체 업데이트 |

---

## 8. 정해진 결정 (다시 묻지 말 것)

- 첫 출시는 **앱 안 구매 없이** 낸다. 광고는 처음부터 넣는다. 유료 예정 기능은 모두 무료로 열고, 사용자가 늘면 일부를 Plus 로 바꾼다. 홈페이지 FAQ 에 **"Plus 기능은 2027년 6월까지 무료"**라고 약속했다. 유료로 바꿀 때 기존 가족을 계속 허용할지는 그때 먼저 정한다.
- 로그인하지 않은 사용자(나이를 모름)에게도 비맞춤 광고를 보인다.
- 기존 SwiftUI 앱(iCloud) 데이터 가져오기는 **하지 않는다**(엑셀 업로드로 대신한다).
- App Store 는 개인 계정으로 출시했고, 나중에 사업자로 전환한다. Google Play 는 Studio417 조직 계정으로 낸다(12-24 확인 완료).
- Windows 는 Microsoft Store 로 낸다. 서명 없는 직접 다운로드는 SmartScreen 경고 때문에 쓰지 않는다.
- PC 앱 광고는 자체 광고 칸이다. 나중에 제휴 광고로 바꿀 수 있게 만들었다.
- 카드 선결제는 기록만 하고 실제 돈은 옮기지 않는다.
- Supabase 는 처음엔 무료 플랜으로 간다. 사용자가 늘거나 유료 광고를 시작하기 전에 Pro 로 올린다.
- 마케팅 첫 타깃은 국제결혼 가정 전체와 해외 한국인, 유료 광고는 하루 1만 원.
- 중국 본토에는 팔지 않는다(ICP 신고 필요). 이것은 App Store 기준이고, Google Play 는 "모든 국가"로 정했다(12-24).
- Google Play 첫 출시는 **13세 이상**만 대상으로 한다(12-24). 13세 미만을 넣으려면 나이 확인 화면과 아동용 광고 처리를 먼저 만든다(PLAY_STORE §4).
- Play 의 AI 애셋 선언은 아이콘과 대표 이미지에 표시한다(12-24).

---

### 카드와 연결 계좌 (2026-12-23)

- 신용카드는 결제 계좌·결제일·마감일, 체크카드는 통화가 같은 은행 계좌가 **필수**다(`cardLinkReady`). 예전에 만든 카드는 자산 화면에 빨간 안내가 뜬다.
- 체크카드: 거래는 카드에 남기고, 잔액 계산에서만 연결 은행으로 보낸다(`LedgerSnapshot.debitAccountOf`, `BalanceCalculator.balances(drawsFrom:)`). 거래를 복제하지 않는다. 은행 명세서 대사도 연결된 체크카드 지출을 함께 본다.
- 신용카드: 결제일 자동 기록이 기본으로 켜진다. 금액은 `amountDue`(기간 사용분 − 환불 − 선결제). 내역을 고르지 않은 은행 → 카드 이체도 선결제로 본다.
- 서버 변경은 없다(열은 20261209·20261211 마이그레이션에 이미 있음).

## 9. 남은 일

### 바로 할 일
- **1.0.5 에 더한 것(2027-01-01, `v1.0.5` 브랜치 1e1a88d, TestFlight 1.0.5 (16))**: 휴대폰 첫 화면을 「입력」 탭으로(`TransactionEditorPage.tab`, 분류는 `category_grid.dart` 칸으로, 저장하면 비우고 계속), 설정 > 테마 색 11가지(`theme_color.dart`, 기기에만 저장). 둘 다 휴대폰·태블릿에서만 보이고 Mac·Windows 는 그대로다. 테마 색은 "모바일부터"가 사용자 결정.
- **키패드 닫기(2027-01-02, `v1.0.5` 4ffe520, TestFlight 1.0.5 (17))**: 빌드 16 을 써 본 사용자 요청. 분류를 고르면 키패드를 닫고(휴대폰만), 숫자 칸마다 키패드 위에 파란 「✓ 완료」를 둔다(`editor.keypadDone`).
- **iOS 1.0.5 (17) App Store 심사 제출**(2027-01-02 18:22 한국, 사용자 승인, 4ffe520): 통과하면 자동 출시. 처리방침·약관·지원 주소를 studio417.com 으로 함께 바꿨다(사용자 결정, 심사 통과와 함께 반영). 심사 메모에 「입력」 탭·테마 색·문의하기를 더했다. 스크린샷은 1.0.2 것 그대로다. **통과 뒤(각각 승인)**: `version.json` latest, 운영 사진 정리, 옛 문서 페이지 자동 이동. 심사 중에는 운영의 REVIEW_CODE 를 바꾸지 않는다.
- **Google 지원 티켓**: 12-31 에 사용자가 심사 지연 문의를 작성했다. 접수 여부와 답장은 아직 확인하지 못했다(Play Console 로그아웃됨. 답장은 Play Console 계정의 메일로 온다).
1. **Google Play 심사 결과 확인**: Play Console → 게시 개요. Google 안내로는 보통 7일 이내. 승인되면 스토어의 등급·"인앱 구매" 표시를 보고, 거절되면 사유부터 확인한다.
2. **AdMob 계정 승인(보류, 12-25 사용자 결정)**: 지금은 아무것도 하지 않는다. 사용자가 다시 시작하자고 하면 AdMob 계정 메일로 온 Google 안내에 사유가 있는지 먼저 본다 → 정책 확인란에 동의하고 "다시 제출"(정책 동의라 **사용자 승인 필요**) → 승인되면 iOS 앱 검토 상태를 보고, Play 출시 뒤 Android 앱에 스토어를 연결한다. 승인 전에는 광고가 정상적으로 나가지 않는다고 보고, 광고 코드를 먼저 고치지 않는다.
3. **EU**: 스토어에는 27개국 모두 나온다(12-25). ASC 에서 DSA 거래자 심사가 완료로 바뀌었는지만 확인한다.
4. **Mac Sparkle 업데이트 확인**: 이전 버전 → 1.0.3(4) 가 자동으로 올라오는지 사용자가 본다.
5. **터치감 실기기 확인**: 진동 세기, 밀어서 지우기 느낌, 되돌리기 4초가 충분한지, 날짜 전환 180ms. 다음 TestFlight 때 본다.

### iOS 1.0.2 (빌드 10, 12-25 심사 제출, 결과 대기)
- (12-25 완료) ASC 앱 개인정보 보호의 **언어별 처리방침 주소**를 넣었다. ko 는 그대로, vi 는 `/vi/privacy/`, 페이지가 없는 언어는 `/en/privacy/`. 정본은 STORE_LISTING §4-4(12-28 에 studio417.com 주소로 바꿈, 스토어에는 아직 반영 전).
- (12-25 완료) 6.9" 대형 스크린샷(ja·tr·fr, `store_assets/final/ios-6.9`)을 올렸다. 새로운 기능 문구 9개 언어를 1.0.2 변경에 맞게 새로 쓰고 빌드 8을 연결했다.
- (12-25 완료) 앱 심사 정보의 암호 칸을 새 REVIEW_CODE(12-24 교체, 2027-03-31T15:00Z 까지)로 사용자가 직접 바꿨다.
- 1.0.2 에 들어갈 앱 변경: 터치감 개선 7건(7e0f0bd), 카드 연결 계좌·자산 순서 이동(78bee0b), 로그인 코드 「다시 보내기」가 바로 보내고 60초 남은 시간을 보여 줌(12-25), 설정 맨 아래 「가계부 초기화」(주인만, 거래만/계좌·예산까지. 분류·직접 넣은 환율은 남고, 다른 구성원의 개인 계좌와 이체한 공동 계좌는 서버가 삭제를 거부하므로 남김). TestFlight 1.0.2(8)에 모두 들어 있다(12-25 내부 테스터에 배포). 빌드 8은 12-25 에 제출했다가 사용자 요청으로 취소했다. 운영 서버에 먼저 넣어야 할 마이그레이션은 지금 없다.
- **초기화 되돌리기**(12-25, 빌드 9부터): 초기화로 지운 행을 이 기기의 `reset_backups`(localOnly)에 30일 두고 같은 화면에서 되돌린다. 서버 변경 없음. 로그아웃·앱 삭제·다른 기기에서는 되돌릴 수 없다. 서버 규칙 때문에 되돌린 거래·계좌의 입력한 사람·주인은 되돌린 사람이 되고, 다른 구성원의 개인 계좌로 간 이체는 건너뛴다. 서버가 지운 사진 파일을 한 시간 안에 없애므로 사진은 새 id 로 다시 올린다. 개발 서버에서 두 방식 모두 초기화 → 되돌리기 뒤 서버 행이 전과 같음을 확인(거래 120건·사진 1장, 시뮬레이터). 구성원이 둘 이상인 가계부는 단위 테스트로만 확인했다.
- **iOS 사진이 안 보이던 버그 수정**(12-25, 빌드 9에는 없음): 사진 경로를 절대 경로로 저장하는데 iOS 는 앱을 다시 설치·업데이트하면 앱 폴더 경로가 바뀔 수 있다. 시뮬레이터에서 다시 설치한 뒤 사진 칸이 비는 것을 확인했다. 앱을 열 때 `repairPhotoPaths` 가 지금 폴더의 같은 이름 파일로 잇는다(고친 머니북 DEV 를 다시 설치해 폴더가 바뀐 뒤에도 사진이 보이는 것을 확인).
- 빌드 9(e6ac2e4, 되돌리기 포함)는 12-25 내부 테스터에 배포했다(심사에는 내지 않음). 같은 코드의 머니북 DEV 로 시뮬레이터에서 확인: 밀어서 지우기·되돌리기, 신용카드 결제 예정액, 체크카드 바로 차감, 로그인한 상태와 로그인 없는 상태의 초기화·되돌리기. 심사에는 사진 버그 수정(c5d2b18)이 들어간 빌드 10을 만들어 낸다.
- **심사 통과, 출시됨**(12-25 16:45 제출, 12-26 14:43 출시): 빌드 10(1f4a875, 사진 버그 수정 포함)을 내부 테스터에 배포했고 사용자가 확인했다. 1.0.2 에 빌드 10을 연결하고, 새로운 기능 9개 언어에 초기화 되돌리기와 사진 수정을 더했다. 심사 코드·스크린샷·처리방침 주소도 확인했다.
- **Mac 1.0.3(4) 배포**(12-27, 사용자 승인): 앱 코드는 iOS 1.0.3(12)와 같다. 서명·공증·운영 서버 연결을 파일로 확인했다. 앱을 실행한 화면 확인과 이전 버전에서의 자동 업데이트 확인은 남아 있다.
  - 같은 앱을 새 설치 창(`flutter_app/tool/dmg/`, 크롬처럼 화살표 배경)에 담아 다시 공증·배포했다(12-27). 릴리스에는 `MoneyBook-1.0.3.dmg` 로 더했고 appcast 와 홈페이지가 이 파일을 쓴다. 예전 `MoneyBook.dmg` 는 옛 링크용으로 남겼다. 업데이트 서명은 `generate_appcast` 로 만든다(`sign_update` 는 키체인 허용을 기다리다 멈춘 적이 있다).
- **1.0.4(13) TestFlight 배포**(12-28, 7f44f61, 사용자 승인으로 iPhone 만 먼저. 내부 테스터에게 배포, 심사 제출 안 함): 아래 「문서 주소 이전」 1·7·8 의 변경이 들어 있다. 기기에서 볼 것: Spotlight "가계부" 검색, 빠른 입력, 첨부 사진의 위치 정보 삭제. Android 는 Play 심사가 끝난 뒤 빌드한다.
- **1.0.3(12) TestFlight 배포**(12-27, 9369d17, 내부 테스터에게 배포, 심사 제출 안 함): 아래 빌드 11 뒤의 변경(입력 화면 다듬기, 해외 결제, 새 버전 안내·강제 업데이트, 코드리뷰 수정 5개)이 모두 들어 있다. iPhone 에서 사용자 확인이 남아 있다.
- **1.0.3(11) TestFlight 배포**(12-26, 13272d5, 내부 테스터에게 배포, 심사 제출 안 함): 새 거래의 계좌를 통화·구분별로 최근 90일에 가장 많이 쓴 것으로 고름(`lib/data/account_usage.dart`), 입력 칸 순서(날짜·계좌·금액·분류·내용)와 금액 칸 통화 바꾸기, 숨긴 자산 접기와 오래 안 쓴 자산 골라 숨기기. 사용자 확인이 남아 있다. Android 는 지금 심사가 통과된 뒤 iOS 와 버전을 맞춘다(12-25 사용자 결정).
- **입력 화면 다듬기**(12-26, ae43744, 빌드 11 뒤): 칸 모양 통일, 날짜 크게, 금액을 넣는 동안 키보드 위 통화 줄.
- **해외 결제**(12-26, 빌드 11 뒤, 스토어에 없음): 원화 카드로 외화를 결제하면 외화 금액을 함께 적는다. 잔액·통계는 늘 `amount`(카드 통화)로만 계산하고, 청구 전에는 거래일 환율로 채운 예상 금액이다. 거래 화면의 「청구 전 해외 결제」에서 청구 금액을 넣으면 확정된다. 계좌를 직접 골랐거나 그 통화 계좌가 없을 때 통화를 바꾸면 해외 결제로 본다(`transaction_editor.dart` 의 `foreignOf`).
  - 서버: `20261226000000_foreign_payment.sql` 을 개발·운영 서버에 모두 넣었다(12-26, 운영은 사용자 승인). 운영의 기존 거래는 건수·합계가 그대로인 것을 확인했다. 이제 새 앱을 빌드해도 된다.
  - 코드리뷰 수정(12-26, 2484e3e): 해외 결제의 계좌·구분을 바꾸면 금액이 청구 금액으로 바뀐다. 청구 금액을 확정하면 이미 자동 기록된 카드 대금 이체도 차액만큼 맞춘다. 외화 승인 취소 문자는 외화 금액과 가맹점으로 원래 거래를 찾는다. 자주 쓰는 계좌는 내 거래를 먼저 센다. 밀어서 지운 뒤 앱을 떠나면 바로 확정된다. 실제 화면에서는 아직 확인하지 않았다.
  - 서버 SQL 테스트(`card_test.sql` 에 추가)는 이 Mac 에 도커가 없어 돌리지 못했다. DEV 앱(시뮬레이터)으로 50 USD 입력 → 환율로 예상 금액 → 청구 금액 확정까지 개발 서버에 저장되는 것을 확인했다(12-26).
- **새 버전 안내·강제 업데이트**(12-26, 빌드 11 뒤, 스토어에 없음): 앱이 켜질 때와 돌아올 때(한 시간에 한 번) 홈페이지의 `/app/version.json`(정본 `website/src/app/version.json`)을 읽는다. 코드는 `services/app_update.dart`, `app/update_gate.dart`.
  - 앱 버전 < `latest`: 닫을 수 있는 안내(「나중에」를 누르면 그 버전은 다시 안 뜸). 앱 버전 < `minimum`: 닫을 수 없는 화면. 둘 다 `url`(스토어)을 연다.
  - **스토어에 실제로 나온 뒤에** 그 플랫폼의 `latest` 를 올려 푸시한다. `minimum` 을 올리면 사용자의 앱이 막히므로 **매번 사용자 승인**을 받는다. `minimum` 이 `latest` 보다 크면 앱이 무시한다.
  - **날짜를 정해 강제하기**: 심사를 통과해 스토어에 나온 뒤 `"latest": "1.0.5", "minimum": "1.0.5", "minimumFrom": "2027-01-10"` 처럼 한 번에 적는다. 그날(기기 날짜 0시) 전에는 닫을 수 있는 안내, 그날부터는 닫을 수 없는 화면이다. `minimumFrom` 이 없으면 바로 강제한다. 다음에 `minimum` 을 바꿀 때는 `minimumFrom` 도 함께 고친다.
  - Android 는 공개된 뒤, Windows 는 스토어에 나온 뒤 항목을 더한다. Mac 은 Sparkle 이 안내하므로 강제할 때만 뜬다.
  - 이 기능이 없는 1.0.3(11) 이하에는 뜨지 않는다. 개발 시험은 `--dart-define=MB_UPDATE_FEED=…` 로 다른 파일을 읽게 한다. 시뮬레이터에서 안내·「나중에」·날짜로 시작하는 강제·풀기를 확인했다(12-26). 시뮬레이터에는 App Store 가 없어 버튼으로 스토어가 열리는 것은 실제 iPhone 에서 봐야 한다.

### Windows
- Partner Center 회사 계정 확인 → 앱 이름 예약 → 제품 ID 세 값을 pubspec `msix_config` 에 넣기 → Windows PC 에서 시험 설치 → 제출 → 홈페이지 Windows 버튼을 스토어 주소로 바꾸기(website/build.py DOWNLOADS). 자세한 내용은 WINDOWS_STORE.md.
- 계정 주소의 "시/도" 칸이 "41" 로 들어갔다. 실사에서 반려되면 Gyeonggi-do 로 고친다.

### Android
- **12-24 정식 출시 심사 제출**, 결과 대기 → 스토어 표시 확인 → 홈페이지 Android 다운로드 버튼을 스토어 주소로 연결(지금은 "출시 예정"). AdMob 스토어 연결은 AdMob 계정이 승인된 뒤에 한다. 자세한 내용은 PLAY_STORE.md.
- 실제 폰 확인(카메라 촬영, 기종 차이)은 아직 못 했다.
- 서드 파티 앱 스토어(미국) 등록정보 공유는 기본값(공유) 상태다. 설정을 바꾼 적은 없고, 원하면 계정 관리에서 언제든 바꾼다.
- 구독을 켜면 Play 콘텐츠 등급 설문을 다시 하고, 데이터 보안에 구매 내역을 더한다.
- 개선 후보: 로그인 만료 안내, 부채 표시, 저장·삭제 실패 안내에 개발용 오류 내용이 함께 보임(영수증 창은 12-28 고침).

### 나중에
- Supabase 매일 백업 스크립트(`supabase db dump`).
- 번역 원어민 검토(단축어 iOS 메뉴 이름, 태국어 분류 이름 등).
- 약관·개인정보처리방침은 한국어·영어만 있다. 나머지 언어는 영어판으로 연결된다.
- RevenueCat(구독) 켜기: 2027-06 전. 켜기 전에 탈퇴할 때 RevenueCat 고객 정보도 지우게 만든다. Plus 구독자에게도 광고를 없앨지는 아직 정하지 않았다.
- Apple 로그인 시크릿 갱신: 2027-06-12 전.
- 대사 사양서의 경비정산 대조(R4–R11, X1–X4)는 경비 데이터를 어떻게 받을지 정한 뒤 구현한다.
- 사용 통계는 자체 수집으로 운영 중이다(12-14 운영 서버 반영). 외부 분석 도구는 쓰지 않는다.
- **CS와 통계 연결**(12-30, 지시서 https://claude.ai/artifact/XDGGszv6V5uj2cK2SVE7hk, 규격은 `studio417-cs` 저장소의 `docs/APP_CONTRACT.md`). 대시보드 코드는 이 저장소에 넣지 않는다.
  - **서버**(main, 개발·운영 모두 반영, 운영은 12-31 확인): `20261230000001_stats_export.sql`(새 이벤트 `install_source`·`heard_from`·`feature_used` 허용, 합계 `stats_export`)과 함수 `stats-export`. 열쇠 `STATS_EXPORT_KEY`(32자 이상)는 아직 어느 서버에도 없어 꺼져 있다(503). 운영 열쇠는 사용자가 직접 넣는다. 12-30 에 개발 서버에서 임시 열쇠로 끝까지 시험하고(합계 200, 열쇠 없음·틀림 401, 기간 틀림 400, 새 이벤트 3종 저장과 합계 반영) 열쇠를 지웠다. 재방문·단계의 기준을 바꾸면 `admin_retention`·`admin_funnel` 과 함께 바꾼다.
  - **앱**(브랜치 `v1.0.5`): 설정의 문의하기, 유입 경로(Android Play Install Referrer), 첫 거래 뒤 한 번 묻는 카드(새로 설치한 기기만), 기능 사용 기록. Kotlin 은 아직 컴파일하지 않았다. iPhone 은 1.0.5 (17) 이 TestFlight 에 있다(2027-01-02).
  - **유럽 동의**(12-30 사용자 결정, 브랜치 `v1.0.5`): EEA·영국·스위스는 거래 화면의 카드에서 동의한 뒤에만 통계를 모으고 보낸다. 이미 쓰던 기기도 같고, 답하기 전에는 기기 번호도 새로 만들지 않는다. 판단은 `consent_region.dart`(유럽 서머타임을 쓰는 시간대, UTC, 또는 지역 설정)이며 위치 권한은 쓰지 않는다. 1.0.4 이하에는 이 기능이 없다.
  - **홈페이지**(브랜치 `site-channels`, `admin-stats` 를 포함): `?src=cafe` 를 스토어 링크에 넘긴다. App Store 는 `build.py` 의 `APP_STORE_PT` 를 채워야 붙는다.
  - **나가는 순서**: 머니북 문의 페이지(`studio417.com/moneybook/contact/`, `/ko/moneybook/contact/`, 12-30 에 열리는 것을 확인했다)와 새 처리방침 공개 → 1.0.5 제출(운영 서버의 마이그레이션은 끝났다). 단계마다 승인을 받는다. 1.0.4 는 main 에서 먼저 낸다.
- **관리자 통계 화면**(12-30): 주간 활성 가계부, 처음 연 주별 재방문율(다음 날·7일째·30일째), 첫 사용 단계, 한 일별 횟수. 새로 모으는 정보는 없다.
  - 서버 계산은 `20261230000000_admin_stats.sql`(`admin_retention`·`admin_weekly_active`, 관리자만). 개발·운영 모두 반영했다(대시보드 세션이 사용자 승인을 받아 `20261230000001` 과 함께 올림, 12-31 확인). 남은 것은 화면 공개뿐이다.
  - 화면(`website/src/admin.*`)은 브랜치 `admin-stats` 에 있다. main 에 합치면 홈페이지가 배포되므로 승인을 받고 합친다. 운영 서버는 끝났고, **화면은 Google Play 심사가 끝난 뒤에 공개한다**(12-30 사용자 결정).

---

## 10. 알아 둘 함정

- material_ui 위젯의 번역은 `GlobalMaterialLocalizations.delegates`(material_ui 쪽)로만 찾는다.
- SnackBar 에 action 이 있으면 `persist` 기본값이 true 다. 자동으로 닫히게 하려면 `persist: false`. 닫힘 타이머는 등장 애니메이션이 끝난 뒤에 시작하므로, 테스트에서는 `pumpAndSettle` 후에 시간을 잰다.
- 위젯 테스트에서 실제 PowerSync DB 를 쓰려면 `runAsync` 안에서 하고, close 에 시간 제한을 둔다.
- `tool/env.sh` 는 끝날 때 Env.xcconfig 를 비운다. Xcode 에서 직접 보관하면 운영 앱 ID 로 빌드된다(의도된 동작).
- Xcode Cloud 빌드 스크립트(`tool/xcode_cloud_prepare.sh`)는 운영 AdMob 값이 들어 있는지 검사한다.
- ASC 의 앱 정보 변경(규정 준수·기본 언어 등)은 **다음에 출시되는 버전**부터 적용된다.
- ASC 스크린샷은 먼저 "자산 보관함"에 올리고, 버전 페이지에서 "자산 둘러보기"로 붙인다. 심사 중인 버전에는 올릴 수 없다.
- ASC 판매 국가에서 "전체"를 누르면 중국 본토까지 175개국이 선택된다. 중국 본토는 해제한다.
- Supabase 무료 플랜은 자체 SMTP 가 없으면 메일 문구 변경(config push)이 거부된다.
- **안드로이드 출시 빌드(R8)에서만 나는 버그**가 있다. 디버그 빌드가 되더라도 `env.sh dev build apk --release` 로 꼭 시험한다. `gradle.properties` 의 `android.r8.strictFullModeForKeepRules=false` 를 지우면 켜자마자 멈춘다.
- Google 로그인 동의 화면에서 몇 분 머물면 요청이 만료돼 앱이 아니라 홈페이지로 간다(`bad_oauth_state`). 앱에서 로그인을 다시 시작하면 된다.
- 에뮬레이터 `MoneyBook_API_35` 에는 12-24 시험 때 로그인한 Google 계정과 스토어판 앱이 남아 있을 수 있다. 실제 가계부이므로 거래를 넣거나 지우지 않는다.
- gh 활성 계정이 `jim-foreignworker` 이면 이 저장소에 권한이 없다. `--user jim-foreign-worker` 토큰을 쓴다.

---

## 11. 계정과 연락

계정 이메일·비밀번호는 이 문서에 적지 않는다. 다음 계정이 필요하면 소유자(Jim)에게 권한을 받는다.

- Apple Developer / App Store Connect (팀 BDKHSJ35T5)
- Google AdMob (AdSense 와 같은 계정)
- Supabase 조직 studio417, PowerSync, Resend
- GitHub `jim-foreign-worker`
- 가비아(도메인 DNS)
- Microsoft Partner Center (Studio417 회사 계정)
- 개발·심사용 공용 테스트 계정 (개발 서버)

## 저장소 비공개 전환 준비 (2026-12-28 시작)

- 공개 저장소 `jim-foreign-worker/money-book-site` 를 만들었다. Mac 설치 파일(Releases)과 완성된 홈페이지(`public/`)만 둔다. 홈페이지 원본은 이 저장소의 `website/` 하나뿐이다.
- 업데이트 목록(appcast)과 `mac_release.sh`, `fetch_mac_dmg.py` 는 이미 새 저장소의 Releases 를 쓴다. 이 저장소의 예전 Releases 는 옛 링크용으로 남겨 두었다.
- `website/publish_site.sh` 가 홈페이지를 만들어 새 저장소에 올린다. 새 저장소는 변수 `DEPLOY` 가 on 일 때만 실제로 배포한다(지금은 꺼짐). **moneybookplus.com 은 아직 이 저장소의 pages.yml 이 배포한다.**
- 남은 일(Google Play 심사가 끝난 뒤, 사용자 승인을 받고): ① 도메인을 새 저장소로 옮기고 DEPLOY 켜기 ② 홈페이지·약관·다운로드·업데이트 목록 확인 ③ 이 저장소의 pages.yml 끄기 ④ 이 저장소를 비공개로 전환 ⑤ Xcode Cloud·Windows 빌드 시험 ⑥ CLAUDE.md 와 문서의 "공개 저장소"·"website/ 푸시하면 바로 반영" 문구 고치기.
- 지난 커밋의 비밀값 점검(12-28): 모든 브랜치의 커밋을 `gitleaks` 와 자체 검사로 확인했고, 키·토큰·비밀번호·심사 코드로 보이는 것은 없었다. 설정 파일(`cloud.*.json`)의 값과도 대조했다. 남아 있는 개인정보는 공개 문의처 이메일과 커밋 작성자 이메일이다. 스크린샷 그림 속 글자는 점검하지 않았다.

## 문서 주소 이전 (2026-12-28 사용자 확정)

원칙: Google Play 심사 중에는 새 빌드 제출, 스토어 정보·답안 변경, 옛 사이트 문서 변경을 하지 않는다. 빌드·심사 제출·옛 사이트 배포·스토어 변경은 매번 사용자 승인을 받는다.

1. **끝남(코드만, 빌드 안 함)**: 앱의 처리방침·약관 링크를 새 주소로 바꿈. 첨부 사진에서 촬영 위치·시각·기기 정보를 지움(`PhotoTools.withoutMetadata`, 예전 버전이 기기에 저장해 둔 사진은 서버로 올릴 때 지움). 앱에는 지원·삭제 페이지를 여는 링크가 원래 없다.
2. **Google Play 심사가 끝난 뒤**: 위 변경을 담아 빌드하고 심사에 제출. 새 버전 안내·강제 업데이트는 이미 들어 있다(1.0.3(12)부터. 스토어의 1.0.2 에는 없어 `latest` 를 올려도 안내가 뜨지 않는다).
3. **새 빌드가 스토어에 배포된 뒤**: ① moneybookplus.com 의 처리방침·약관·삭제 페이지(vi 포함)를 새 주소로 자동 이동 ② 스토어의 처리방침·지원·삭제 주소 변경 ③ `version.json` 의 `latest` 올리기(`minimum` 은 매번 승인) ④ 사진 위치 정보를 지우는 빌드가 배포됐다고 사용자에게 알리기(홈페이지 쪽에서 처리방침을 고친다).
   - 자동 이동은 브랜치 `legal-redirect` 에 준비돼 있다(9개 페이지, 12-28 임시 빌드로 확인). 승인받은 뒤 main 에 합치면 바로 공개된다. 예전 브랜치 `privacy-redirect` 는 쓰지 않는다.
   - Google 로그인 동의 화면은 옛 주소를 쓰고, Google 은 처리방침이 홈페이지와 같은 도메인에 있기를 요구한다. 자동 이동을 켜면 다음 브랜드 인증 때 문제가 될 수 있어 켜기 전에 사용자에게 다시 알린다.
4. **구독을 켜기 전**: 탈퇴하면 RevenueCat 고객 정보도 지우는 코드를 만들어 **개발 서버에만** 넣었다(12-28, `20261228000000`·`20261228000001`, 함수 `revenuecat-cleanup`, 고친 `revenuecat-webhook`). RevenueCat 계정이 없어 실제 삭제는 시험하지 못했다. 운영은 "한꺼번에 배포" 때 넣고, 켤 때 실제 계정으로 시험한다(SERVER_SETUP §3-5).
5. **이미 올라간 사진**: 함수 `photo-strip` 이 서버 안에서 사진 정보만 뺀다. 12-28 개발 서버에서 위치 정보가 든 시험 사진으로 확인했다(정보 삭제, 화소 같음, 다시 돌려도 안전). 시험 뒤 개발 서버의 함수와 비밀값은 지웠다. 운영은 새 빌드가 배포된 뒤 승인받아 ① 비밀값 `PHOTO_STRIP_KEY`(24자 이상)와 함수를 넣고 ② 미리보기(`{}`) → 실행(`{"dry_run": false}`, 응답의 `next` 를 `after` 로 이어서) ③ 다시 미리보기로 0건 확인 ④ 함수와 비밀값을 지운다.
6. **다음 빌드는 1.0.4+5**(12-28 버전 올림. iPhone 은 TestFlight 1.0.4(13)로 배포, Android 는 빌드 전). 새로운 기능 문구 12개 언어는 STORE_LISTING §4-5. App Store 설명문 속 링크는 새 버전을 낼 때만 고칠 수 있어 1.0.4 제출 때 함께 바꿀지 그때 확인받는다. 빌드하면 실제 휴대폰 사진으로 위치 정보가 지워지는지 확인한다.

7. **1.0.4 마무리 수정**(12-28, 코드만): 개인정보 파일에 "이름", 영수증 오류 문구, 영어 입력 예시, 되돌리기 안내를 입력줄 위로, 큰 글씨에서 요약 숫자·아래 탭·달 선택·거래 금액(`test/features/large_text_test.dart`, 거래 화면만 확인). 요청 제한용 IP 기록을 한 시간마다 지우는 `20261228000002_analytics_rate_cleanup_cron.sql` 은 개발·운영 서버에 모두 넣었다(운영은 12-28 사용자 승인). 운영에는 먼저 만든 RevenueCat 마이그레이션 두 개(`20261228000000`·`20261228000001`)가 아직 빠져 있다. 번호가 앞서므로 나중에 넣을 때 `supabase db push` 에 `--include-all` 이 필요하다.

8. **1.0.4 빠른 입력**(12-28, 코드만. 빌드·기기 시험 전):
   - 자산·분류 고르기는 `ui/search_picker.dart`(이름·초성 검색, 화살표·Enter). 고정 지출, 잔액 맞추기, 카드 선결제, 명세서 대조 화면도 같다. 글자 맞추기는 `core/text_search.dart`.
   - 내용 자동완성은 `ui/suggest_field.dart` + `data/content_suggestions.dart`. 전에 쓴 내용이면 그때 가장 많이 쓴 분류도 고른다. 직접 고른 분류는 바꾸지 않는다.
   - 「저장하고 계속 입력」은 구분·날짜·자산·통화만 남기고 비운다. 날짜는 누르면 바로 정해진다(`ui/day_picker.dart`). 입력줄에 글이 있으면 + 단추가 Enter 와 같다. "저장했습니다"는 제목 줄 자리에 작게 뜬다(`ui/top_notice.dart`).
   - iPhone·Mac Spotlight 에 "가계부·용돈기입장" 같은 말을 등록한다(`services/app_search.dart`, 네이티브 `AppSearchIndex`). Swift 는 문법 검사만 했다. **1.0.4 를 빌드하면 기기에서 확인한다.** Android·Windows 는 앱 이름으로만 찾아 넣지 않았다.
   - 코드리뷰(12-28) 4건도 함께 고쳤다. RevenueCat 쪽은 개발 서버에만 반영했다: `20261228000003`, 함수 `revenuecat-webhook`·`revenuecat-cleanup`. 운영에는 구독을 켜기 전 `20261228000000`·`…01`·`…03` 과 함수 둘을 같이 넣는다. 운영의 마지막 번호(`20261230000001`)보다 앞이라 `db push` 에 `--include-all` 이 필요하다.

9. **영수증 사진 저장 선택**(12-30, 코드만. TestFlight 1.0.4(13)에는 없다): 영수증 입력 화면의 「영수증 사진도 저장」 스위치. 처음에는 꺼져 있고 마지막 선택을 기기에 기억한다(`ReceiptPhotoChoice`). 글자를 못 읽는 기기(Windows)는 사진을 붙이는 것이 전부라 늘 붙인다. 촬영한 임시 원본도 바로 지운다. 이미 저장한 영수증 사진은 그대로다.

10. **아래 입력줄과 로그인 화면**(12-30, 코드만. TestFlight 1.0.4(13)에는 없다): 붙여넣기 아이콘 둘을 하나로 합치고(한 건이면 입력 화면, 그 밖에는 모아서 붙여넣기) 영수증을 위쪽에서 입력줄로 옮겼다. 위쪽에는 검색·필터만 둔다. Google 로고는 공식 4색(`ui/google_logo.dart`). Android 에도 Apple 로그인을 켰다(다른 기기와 같은 웹 방식, 서버 변경 없음). **Android 에서 실제 Apple 계정으로 로그인해 앱으로 돌아오는지는 아직 확인하지 않았다.**

바꾸지 않는 주소: `stableId`, `house.json`, `version.json`, 로그인 리디렉션, `/account/`, `/admin/`, `app-ads.txt`.
