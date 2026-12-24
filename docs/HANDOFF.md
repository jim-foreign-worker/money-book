# 머니북 플러스 인수인계 문서

> 2026-12-20 기준. 다른 개발자, 다른 프로젝트, 다른 Claude 계정이 이어서 작업할 수 있도록 지금까지의 작업을 모두 정리했다.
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
| **iOS** | **1.0.1 출시 중** (App Store id `6847142923`) | 12-18 판매를 중단했다가 12-19 재개(174개국, 중국 본토 제외). 12-20 한국·일본·영국 등에서 다시 검색됨. 1.0.2 버전 칸은 "제출 준비 중" |
| **macOS** | **1.0.2(3) 직접 배포 중** (DMG + Sparkle 자동 업데이트) | GitHub Releases `mac-v1.0.2-3`, 공증 완료. App Store 맥 버전은 없음 |
| **Windows** | 준비 완료, **Microsoft Store 계정 확인 대기** | 회사 계정(Studio417) 실사 대기. 자료는 `docs/WINDOWS_STORE.md` |
| **Android** | 출시 전 (준비 중) | Google Play **조직 계정** 확인 완료(12-24). Play Console 에 앱을 만들고 앱 설정 12개를 마치고 1.0.2(3)을 내부 테스트로 출시했다(심사 전송 전). 남은 일은 `docs/PLAY_STORE.md` §5 |
| EU 27개국 | 판매 불가 | 계정의 DSA "거래자" 정보를 Apple 이 12-14부터 심사 중. 앱 쪽 신고는 끝났다 |

### 광고 (AdMob, 12-20 기준)

| 항목 | 상태 |
|---|---|
| 게시자 ID | `pub-5328329108399877`. 계정 유형은 **개인**(바꿀 수 없음). app-ads.txt 정상 |
| 계정 인증 | 진행 중 (Google 안내는 보통 24시간, 길게는 2주) |
| iOS 앱 | "준비 중 · 검토 중". 거절은 아니다. App Store(6847142923)에 연결돼 있음 |
| Android 앱 | "검토 필요". Play 출시 후 스토어를 연결해야 한다 |
| 정책 위반 | 없음 |
| 수익 | $0 (아직 광고가 나가지 않음) |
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
  test/                 테스트 395개 (flutter test)
supabase/               서버 정본: migrations, functions(review-login, storage-cleanup, revenuecat-webhook),
                        config.jsonc, templates(인증 메일 12개 언어), powersync(동기화 규칙), tests
website/                홈페이지 (build.py → GitHub Actions pages.yml 이 배포)
  src/ads/house.json    PC 앱 자체 광고 내용 (푸시하면 바뀐다)
  src/mac/appcast.xml   Sparkle 업데이트 목록
store_assets/           스토어 스크린샷 (final/ios-6.3, ios-6.9, ipad-13, windows)
tool/                   apple_client_secret.py, email_langs.py, supabase-dev.sh
.github/workflows/      pages.yml(홈페이지), windows-build.yml(Windows 빌드·설치 파일·MSIX)
App/, Packages/, project.yml   첫 SwiftUI+iCloud 앱 (보관용, 더 이상 개발하지 않음)
```

- Flutter 폴더 이름이 `app/` 이 아니고 `flutter_app/` 인 이유: macOS 는 파일 이름의 대소문자를 구분하지 않아 `app/` 과 `App/` 이 섞인다.

---

## 3. 작업 규칙 (꼭 지킬 것)

1. **커밋 신원**: `git -c user.name=jim-foreign-worker -c user.email=tolerance415@gmail.com commit …`. Claude 가 커밋할 때는 메시지 끝에 `Co-Authored-By:` 줄을 붙인다.
2. **푸시는 요청할 때만** 한다. 푸시하면 홈페이지가 바로 바뀐다(pages.yml).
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
flutter test                                   # 테스트 395개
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
| **iOS** | pubspec 의 버전과 빌드 번호를 올리고 커밋·푸시 → ASC 웹의 Xcode Cloud 메뉴에서 워크플로 "Default"(main, 수동 시작)를 실행 → TestFlight → 버전 페이지에서 심사 제출. 심사 전에 **REVIEW_CODE 를 다시 켠다**(§6) |
| **macOS** | 빌드 번호를 올리고 `flutter_app/tool/mac_release.sh build` → `publish` 실행. gh 명령은 `GH_TOKEN=$(gh auth token --user jim-foreign-worker)` 가 필요하다 → appcast 를 커밋·푸시. 서명은 Developer ID(팀 BDKHSJ35T5, 2028-01 만료), 공증은 키체인 프로필 `moneybook-notary` |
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
| 도메인 | moneybookplus.com (가비아) | | studio417.com → moneybookplus.com 은 별도 저장소 `jim-foreign-worker/studio417-redirect`(GitHub Pages)로 넘긴다 |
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
| 심사관 로그인 | Supabase secrets `REVIEW_EMAIL`, `REVIEW_CODE`, `REVIEW_CODE_UNTIL`. 지금 값(12-24 교체)은 2027-03-31T15:00Z 이후 저절로 꺼진다. App Store 심사 메모에는 예전 코드가 있으니 iOS 다음 제출 때 바꾼다. 다음 심사 때 `supabase secrets set REVIEW_CODE=<12자 이상>` 로 사용자가 직접 넣는다 |
| Apple 로그인 시크릿(JWT) | `tool/apple_client_secret.py` 로 만들어 Supabase 에 넣는다. **개발·운영 모두 2027-06-12 만료**이므로 그 전에 다시 만든다 |
| Android 업로드 키 | `~/.money-book/upload-keystore.jks`. 비밀번호는 사용자 비밀번호 관리자에 있다 |
| Sparkle 업데이트 서명 키(EdDSA) | 소유자 맥 키체인. 백업은 끝났다 |
| Mac 공증 | 키체인 프로필 `moneybook-notary` |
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

---

## 8. 정해진 결정 (다시 묻지 말 것)

- 첫 출시는 **앱 안 구매 없이** 낸다. 광고는 처음부터 넣는다. 유료 예정 기능은 모두 무료로 열고, 사용자가 늘면 일부를 Plus 로 바꾼다. 홈페이지 FAQ 에 **"Plus 기능은 2027년 6월까지 무료"**라고 약속했다. 유료로 바꿀 때 기존 가족을 계속 허용할지는 그때 먼저 정한다.
- 로그인하지 않은 사용자(나이를 모름)에게도 비맞춤 광고를 보인다.
- 기존 SwiftUI 앱(iCloud) 데이터 가져오기는 **하지 않는다**(엑셀 업로드로 대신한다).
- App Store 는 개인 계정으로 출시했고, 나중에 사업자로 전환한다. Google Play 는 D-U-N-S 를 받은 뒤 조직 계정으로 낸다.
- Windows 는 Microsoft Store 로 낸다. 서명 없는 직접 다운로드는 SmartScreen 경고 때문에 쓰지 않는다.
- PC 앱 광고는 자체 광고 칸이다. 나중에 제휴 광고로 바꿀 수 있게 만들었다.
- 카드 선결제는 기록만 하고 실제 돈은 옮기지 않는다.
- Supabase 는 처음엔 무료 플랜으로 간다. 사용자가 늘거나 유료 광고를 시작하기 전에 Pro 로 올린다.
- 마케팅 첫 타깃은 국제결혼 가정 전체와 해외 한국인, 유료 광고는 하루 1만 원.
- 중국 본토에는 팔지 않는다(ICP 신고 필요).

---

### 카드와 연결 계좌 (2026-12-23)

- 신용카드는 결제 계좌·결제일·마감일, 체크카드는 통화가 같은 은행 계좌가 **필수**다(`cardLinkReady`). 예전에 만든 카드는 자산 화면에 빨간 안내가 뜬다.
- 체크카드: 거래는 카드에 남기고, 잔액 계산에서만 연결 은행으로 보낸다(`LedgerSnapshot.debitAccountOf`, `BalanceCalculator.balances(drawsFrom:)`). 거래를 복제하지 않는다. 은행 명세서 대사도 연결된 체크카드 지출을 함께 본다.
- 신용카드: 결제일 자동 기록이 기본으로 켜진다. 금액은 `amountDue`(기간 사용분 − 환불 − 선결제). 내역을 고르지 않은 은행 → 카드 이체도 선결제로 본다.
- 서버 변경은 없다(열은 20261209·20261211 마이그레이션에 이미 있음).

## 9. 남은 일

### 바로 할 일
1. **App Store 미국 검색 노출 확인**: `curl "https://itunes.apple.com/lookup?id=6847142923&country=us"` 의 resultCount 가 1 인지 본다. 판매 재개는 반영까지 최대 24시간 걸린다.
2. **AdMob**: iOS 앱 검토와 계정 인증 결과를 기다린다. 거절되면 앱 화면에서 검토를 다시 요청한다.
3. **EU**: ASC "가격 및 사용 가능 여부"에서 EU 27개국이 풀렸는지 확인한다(DSA 거래자 심사).
4. **Mac Sparkle 업데이트 확인**: 1.0.1 → 1.0.2 가 자동으로 올라오는지 사용자가 본다.
5. **터치감 실기기 확인**: 진동 세기, 밀어서 지우기 느낌, 되돌리기 4초가 충분한지, 날짜 전환 180ms. 다음 TestFlight 때 본다.

### iOS 1.0.2 제출 전에
- ASC 앱 개인정보 보호의 **언어별 처리방침 주소**를 넣는다. ko 는 그대로, vi 는 `/vi/privacy/`, 페이지가 없는 언어는 `/en/privacy/`. 정본은 STORE_LISTING §4-4.
- 6.9" 대형 스크린샷(ja·tr·fr, `store_assets/final/ios-6.9`)을 올린다.
- 심사 메모의 코드를 새 REVIEW_CODE(12-24 교체, 2027-03-31T15:00Z 까지)로 바꿔 적는다(사용자가 직접).
- 1.0.2 에 들어갈 앱 변경: 터치감 개선 7건(7e0f0bd). 운영 서버에 먼저 넣어야 할 마이그레이션은 지금 없다.

### Windows
- Partner Center 회사 계정 확인 → 앱 이름 예약 → 제품 ID 세 값을 pubspec `msix_config` 에 넣기 → Windows PC 에서 시험 설치 → 제출 → 홈페이지 Windows 버튼을 스토어 주소로 바꾸기(website/build.py DOWNLOADS). 자세한 내용은 WINDOWS_STORE.md.
- 계정 주소의 "시/도" 칸이 "41" 로 들어갔다. 실사에서 반려되면 Gyeonggi-do 로 고친다.

### Android
- 타깃 연령층은 13세 이상으로 결정(12-24, PLAY_STORE §4). 앱 설정·내부 테스트 출시·에뮬레이터 확인 끝, **12-24 정식 출시 심사 제출** → 결과 확인 → AdMob Android 앱에 스토어 연결. 자세한 내용은 PLAY_STORE.md.

### 나중에
- Supabase 매일 백업 스크립트(`supabase db dump`).
- 번역 원어민 검토(단축어 iOS 메뉴 이름, 태국어 분류 이름 등).
- 약관·개인정보처리방침은 한·영·베만 있다. 나머지 언어는 영어판으로 연결된다.
- RevenueCat(구독) 켜기: 2027-06 전. Plus 구독자에게도 광고를 없앨지는 아직 정하지 않았다.
- Apple 로그인 시크릿 갱신: 2027-06-12 전.
- 큰 글씨(접근성 크기)에서 아래 탭 이름 줄바꿈, 요약 숫자 겹침 정리. 원래 있던 문제다.
- 되돌리기 알림이 빠른 입력줄을 잠깐 가리는 문제. 원래 있던 문제다.
- 대사 사양서의 경비정산 대조(R4–R11, X1–X4)는 경비 데이터를 어떻게 받을지 정한 뒤 구현한다.
- 분석 수집 방식은 미정이다(자체 수집 추천).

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
