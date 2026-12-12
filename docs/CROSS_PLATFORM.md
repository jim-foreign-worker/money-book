# 머니북 4개 플랫폼 전환 설계 (Android · iOS · macOS · Windows)

> 상태: 1단계 설계 초안 (2026-12-06). 결정이 바뀌면 이 문서를 먼저 고친다.

**앱 이름**: MoneyBook (한국어 표시 '머니북'). 도메인 moneybookplus.com (2026-12-06 구매), 앱 ID `com.moneybookplus.app` (Android·iOS·macOS 공통, 출시 후 변경 불가).
스토어 이름은 'MoneyBook - 가족 가계부'처럼 부제를 붙인다(일반 단어 조합이라 같은 이름 앱이 많을 수 있음). 'Plus'는 앱 이름이 아니라 유료 구독 이름으로 쓴다.

## 0. 셀링 포인트 (2026-12-06, 사용자 정의)

1. **가족**이 함께 쓰면서 공동 재산을 모은다.
2. **연인·친구**가 함께 쓰면서 여행 통장을 같이 관리한다.
3. **자녀**와 함께 쓰면서 자녀의 소비 습관을 살핀다. ← **가장 큰 셀링 포인트**

설계에 주는 영향:
- 한 사람이 **가계부 여러 개**에 속한다(우리 집 / 제주 여행 / …). 스키마는 이미 `household_members`로 다대다.
- 역할에 **child(자녀)** 를 추가한다. 부모(owner·admin)는 자녀의 계좌·거래를 **개인 계좌라도** 본다.
  자녀 화면에는 "부모님이 볼 수 있어요"를 항상 표시한다(몰래 보는 기능이 아니라 함께 보는 기능).
  자녀는 부모의 개인 계좌를 볼 수 없다.
- 자녀 기능 후보: 용돈(고정 수입) 자동 기록, 자녀별 예산과 초과 알림(부모에게 푸시), 분류별 소비 리포트, 칭찬·코멘트.
- 미성년자: 만 14세 미만 가입은 법정대리인 동의(한국 개인정보보호법), Google Play 가족 정책·Apple 키즈 정책 검토,
  자녀 계정은 부모 초대로만 만든다. 광고 넣지 않는다.
- 여행 통장: 가계부 단위 공동 계좌 + 정산(누가 얼마 냈는지) 기능 후보.

## 1. 목표

- **한 계정으로 Android·iOS·Mac·Windows 어디서나 같은 가계부**를 쓴다.
- **가족 가계부**: 가족을 초대해 함께 쓰고, 계좌마다 **공동** / **개인(나만 보기)** 를 정한다.
- **오프라인 우선**: 비행기·지하철에서도 입력되고, 연결되면 자동 동기화.
- **회원 + 구독**: 회원마다 구독, 4개 스토어(App Store / Google Play / Microsoft Store / 웹 결제)를 하나의 권한으로 묶는다.

## 2. 기술 선택

| 영역 | 선택 | 이유 |
|---|---|---|
| 앱 | **Flutter** (Dart) | 한 코드로 4개 플랫폼. Windows 데스크톱까지 정식 지원 |
| 서버 DB·인증 | **Supabase** (Postgres + Auth + Storage) | 표준 SQL, 행 단위 권한(RLS)으로 가족·개인 계좌 분리를 서버가 강제 |
| 오프라인 동기화 | **PowerSync** | 기기 안 SQLite ↔ Supabase Postgres 양방향, 충돌 시 서버 기준 |
| 구독 | **RevenueCat** | 스토어별 결제를 하나의 '권한(entitlement)'으로 통합 → 웹훅으로 Supabase에 기록 |
| 상태관리 | Riverpod | |
| 다국어 | ARB (ko 원문 · en · vi) | 기존 Localizable.xcstrings 번역을 옮긴다 |
| 금액 | `decimal` 패키지 | 기존과 같이 부동소수 금지, 문자열/numeric으로 저장 |

기존 SwiftUI 앱(CloudKit)은 Flutter 앱이 같은 기능을 갖출 때까지 유지하고, 그 뒤 데이터 이관 후 내린다.

## 3. 저장소 구조 (모노레포)

```
money-book/
  App/, Packages/        ← 기존 SwiftUI 앱 (당분간 유지)
  flutter_app/           ← Flutter 앱 (macOS는 대소문자 구분이 없어 App/과 겹치지 않게) (Android·iOS·macOS·Windows)
    lib/core/            ← MoneyBookCore 이식 (통화·날짜·문자 파서·통계·환율)
    lib/data/            ← PowerSync 스키마·저장소
    lib/features/        ← 화면 (거래·달력·자산·통계·예산·가족·설정)
    test/                ← Swift 테스트를 옮긴 단위 테스트
  supabase/
    migrations/          ← 테이블·RLS·함수 (SQL)
    functions/           ← Edge Functions (RevenueCat 웹훅, 환율 수집)
  powersync/sync-config.yaml  ← PowerSync 동기화 설정(Sync Streams)
  docs/CROSS_PLATFORM.md ← 이 문서
```

## 4. 데이터 모델

모든 id는 기기에서 만드는 UUID(오프라인에서도 생성). 금액은 Postgres `numeric`, 기기 SQLite에서는 문자열.
날짜는 기존처럼 `day_number`(1970-01-01부터 일수)로 저장해 시간대가 바뀌어도 거래일이 변하지 않게 한다.

| 테이블 | 핵심 열 | 비고 |
|---|---|---|
| `profiles` | user_id, display_name, locale | auth.users 1:1 |
| `households` | id, name, base_currency, owner_id | **가계부 = 가족 단위**. 혼자 쓰면 멤버 1명 |
| `household_members` | household_id, user_id, role(owner/admin/member) | |
| `household_invites` | code, household_id, expires_at, max_uses | 초대 코드로 가입 (`accept_invite` 함수) |
| `account_groups` | household_id, name, sort_order | |
| `accounts` | household_id, **visibility(shared/private)**, **owner_id**, kind, currency, opening_balance | private면 owner만 보고 쓴다 |
| `categories` | household_id, parent_id, kind | 가족 공통 |
| `transactions` | household_id, account_id, counter_account_id, day_number, kind, amount, incoming_amount, content, memo, tags, source_message, pending_cancel_message, recurring_key, created_by | 아래 '보이는 규칙' |
| `attachments` | transaction_id, storage_path, thumb_path, is_receipt | 파일은 Storage 비공개 버킷 |
| `budgets` | household_id, category_id, year_month_key(0=매월) | |
| `recurring_rules` | household_id, account_id, category_id, day_of_month … | |
| `exchange_rates` | day_number, base, quote, rate, household_id(null=공통) | 공통 환율은 서버가 수집, 수동 환율은 가족별 |
| `import_batches` | household_id, file_name, row_count | |
| `entitlements` | user_id, entitlement, expires_at, store, updated_at | **서버(웹훅)만 쓴다** |

### 공동 / 개인 계좌 — 누가 무엇을 보나

- **계좌**: `shared` → 가족 모두. `private` → `owner_id` 본인만.
- **거래**: 출금 계좌(`account_id`) 또는 입금 계좌(`counter_account_id`) 중 **하나라도 볼 수 있으면** 보인다.
  - 예) 내 개인 통장 → 공동 생활비 통장 이체: 가족은 "공동 통장에 들어온 이체"로 보고, 내 개인 통장 이름·잔액은 못 본다(계좌 행 자체가 안 내려간다 → 앱은 "개인 계좌"로 표시).
- **고치기·지우기**: 출금 계좌를 볼 수 있는 사람만. (개인 계좌 거래는 본인만 고친다.)
- **첨부 사진**: 그 거래를 볼 수 있는 사람만 (Storage RLS가 같은 함수를 쓴다).
- **분류·예산·고정 지출**: 가족 공통. 개인 계좌로 도는 고정 지출은 그 계좌를 볼 수 있는 사람만.
- 이 규칙은 **서버 RLS와 PowerSync 동기화 규칙 양쪽**에 같은 기준으로 넣는다. 앱 화면의 숨김은 보조일 뿐, 권한은 서버가 강제한다.

### 역할

| | owner | admin | member |
|---|---|---|---|
| 거래·공동 계좌 입력/수정 | ✅ | ✅ | ✅ |
| 분류·예산 편집 | ✅ | ✅ | ✅ |
| 초대 코드 만들기 | ✅ | ✅ | ❌ |
| 멤버 내보내기·역할 변경 | ✅ | ✅(member만) | ❌ |
| 가계부 삭제·소유권 이전 | ✅ | ❌ | ❌ |

## 5. 동기화 (PowerSync)

- 기기는 **자기가 속한 가계부**의 행 중 **볼 수 있는 것만** 받는다 (sync rules 버킷: `household_shared`, `household_private_by_user`).
- 쓰기는 기기 큐에 쌓였다가 연결되면 Supabase로 올라가고, **RLS를 통과해야** 반영된다. 거부되면 앱에 알리고 되돌린다.
- 충돌: 같은 행을 두 기기가 고치면 나중에 서버에 도착한 쪽(행 단위 last-write-wins). 가계부는 같은 거래를 동시에 고치는 일이 드물어 충분하다.
- 고정 지출 중복 생성 방지: 기존 `recurring_key`(규칙ID:일수)에 **유니크 제약**(Postgres는 CloudKit과 달리 가능) → 두 기기가 동시에 만들어도 하나만 남는다.

## 6. 회원·구독

- 가입: 이메일 매직링크 + Apple 로그인 + Google 로그인 (Supabase Auth). 비밀번호 저장 없음.
- 결제: 각 스토어 인앱결제 → RevenueCat (앱 사용자 ID = Supabase user_id) → **웹훅 Edge Function** → `entitlements` 갱신.
  - 웹훅은 RevenueCat이 보내는 Authorization 헤더 비밀값으로 검증 (값은 Supabase 시크릿, 코드에 하드코딩 금지).
- 무료/유료 경계 (안, 가격 미정):
  - 무료: 가계부 1개, 혼자 사용, 기기 동기화, 사진 월 n장
  - 유료(Premium): 가족 초대, 사진 무제한, 엑셀 내보내기/가져오기, 다중 통화 자동 환율
  - **가족 초대 가능 여부는 서버가 판단**: `accept_invite`가 가계부 owner의 유효 권한을 확인. 앱 UI만으로 막지 않는다.
  - **2026-12-12 결정: 첫 출시는 위 유료 기능을 모두 무료로 연다(Plus 기능은 2027년 6월까지 무료라고 홈페이지에 안내).** 지금 `accept_invite`는 Plus 를 확인하지 않는다(`20261212000001_family_free.sql`). 사용자가 많아지면 일부를 유료로 바꾼다.
- Windows: Microsoft Store 결제는 RevenueCat 미지원 가능성 → 웹 결제(Stripe, RevenueCat Web Billing)로 같은 entitlement를 사는 방식으로 대비. (2단계에서 확인)

## 7. 플랫폼별 차이

| 기능 | Android | iOS | macOS | Windows |
|---|---|---|---|---|
| 카드 문자 자동 입력 | **알림 읽기(NotificationListener)** — Play 정책상 SMS 권한 대신 | 단축어 자동화 → 앱 링크/인텐트 | 붙여넣기 | 붙여넣기 |
| 영수증 OCR | ML Kit | Vision (플랫폼 채널) | Vision | Windows OCR 또는 생략 |
| 사진 | 카메라·갤러리 | 같음 | 파일 선택 | 파일 선택 |
| 받은 문자 확인·취소 확인 | 기존 iOS 규칙 그대로 (자동 삭제 금지, 사용자가 확인) | | | |

카드 문자 규칙(중복, 승인 취소는 확인 후 삭제, 짧은 발급사 무시, 카드/은행 계좌 구분)은 `lib/core`로 그대로 옮기고 Swift 테스트 케이스를 Dart로 옮겨 같은 결과를 보장한다.

## 8. 기존 iOS/Mac 사용자 데이터 이관

1. 기존 앱에 "새 버전으로 옮기기" 추가: 전체 데이터를 JSON(+사진)으로 내보내기.
2. Flutter 앱 첫 로그인 때 가져오기 → 내 가계부(private/shared 선택)로 업로드.
3. 이관 끝난 뒤 기존 앱은 읽기 전용 안내.

## 9. 보안 원칙

- 키·URL 하드코딩 금지: Supabase URL/publishable 키·PowerSync URL은 빌드 시 `tool/env.sh dev|prod`가 `cloud.dev.json`·`cloud.prod.json`에서 주입(공개돼도 되는 값이지만 저장소에 넣지 않는다). service_role 키는 앱에 절대 넣지 않는다.
- 모든 테이블 RLS 켬. RLS 없는 테이블이 생기면 마이그레이션 테스트가 실패하게 한다.
- `entitlements`는 클라이언트 쓰기 불가(읽기만, 본인 것).
- 카드 문자는 스푸핑 가능 → 문자만으로 기존 기록을 지우지 않는다(현 iOS 정책 유지).

## 10. 단계

| 단계 | 내용 | 끝났다는 기준 |
|---|---|---|
| **1** | 설계(이 문서), Supabase 스키마·RLS, Flutter 뼈대, core 이식 시작 | SQL이 로컬 Postgres에서 적용·권한 테스트 통과, Flutter 앱이 Android 에뮬레이터·macOS에서 뜸 |
| 2 | 로컬 DB(PowerSync 스키마)로 거래 입력·목록·달력·자산 | 오프라인 단독 사용 가능 |
| 3 | Supabase 프로젝트 연결, 로그인, 동기화 | 두 기기 간 동기화 |
| 4 | 가족 초대·공동/개인 계좌 | 개인 계좌가 가족에게 안 보이는 것 확인 |
| 5 | 문자 자동 입력(Android 알림, iOS 단축어), 사진, 예산, 엑셀 | 기존 iOS 기능 동등 |
| 6 | RevenueCat 구독, 스토어 등록, 기존 데이터 이관 | 출시 |

진행 (2026-12-08): 3·4단계의 코드는 준비됨.
- 서버: 자녀 역할, 탈퇴, 동기화 규칙. 로컬 Postgres 테스트를 통과했습니다.
- 앱: 로그인, 계정, 동기화 연결, 로그인 전 기록 올리기, 가족 초대·자녀 화면.

실제 프로젝트 연결과 두 기기 동기화 확인은 계정을 만든 뒤에 합니다. 방법은 [SERVER_SETUP.md](SERVER_SETUP.md)에 있습니다.

### 사용자가 해야 하는 것 (Claude가 대신 할 수 없음)
- Supabase·PowerSync·RevenueCat 계정 생성과 프로젝트 만들기 (3단계 전)
- Apple/Google/Microsoft 개발자 계정, 스토어 결제 상품 등록 (6단계)
