# 서버 설정 (Supabase + PowerSync)

> 로그인·동기화·가족 초대를 켜는 방법입니다. 계정과 프로젝트는 직접 만드셔야 합니다.
> 앱 코드와 SQL은 준비되어 있습니다. 아래 순서대로 값을 넣고 `cloud.prod.json`·`cloud.dev.json`을 만들면 켜집니다.
> 서버는 **운영**과 **개발** 두 벌입니다(같은 순서로 각각 만든다). 개발 서버에서 먼저 시험하고 운영에 반영합니다.
> 서버 값이 없으면 앱은 지금처럼 로그인 없이 기기 안에서만 동작합니다.

## 1. Supabase 프로젝트

1. https://supabase.com 에서 계정을 만들고 프로젝트를 만듭니다.
   - 지역: 한국·베트남 사용자 기준으로 **Northeast Asia (Seoul)** 를 권합니다.
   - DB 비밀번호는 비밀번호 관리자에 보관합니다. 저장소에는 넣지 않습니다.
2. **SQL Editor**에서 `supabase/migrations/` 파일을 **이름 순서대로** 하나씩 실행합니다.
   - `20261206000000_init.sql` → `…000001_storage.sql` → `20261207000000_account_kinds.sql` → `20261208000000_…` → `…000001_sync_columns.sql` → `…000002_invite_info_and_names.sql`
   - (Supabase CLI를 쓰면 `supabase link` 뒤 `supabase db push`로 한 번에 됩니다.)
3. **Project Settings → API Keys**에서 두 값을 적어 둡니다.
   - Project URL (`https://xxxx.supabase.co`)
   - **Publishable key** (`sb_publishable_…`). 예전 프로젝트는 `anon` 키입니다.
   - `service_role`(secret) 키는 앱에 절대 넣지 않습니다.

### 1-1. 로그인 설정 (Authentication)

- 주소·코드 길이·메일 문구는 저장소의 `supabase/config.jsonc`(auth 부분)와 `supabase/templates/magic_link.html`이 정본입니다. 대시보드에서 바꾸지 말고 파일을 고친 뒤 반영합니다.
  ```bash
  supabase config diff        # 무엇이 바뀌는지 먼저 본다
  supabase config push --yes  # 반영
  ```
  - Site URL: `https://moneybookplus.com`
  - Redirect URLs: 앱 `com.moneybookplus.app://login-callback`, 홈페이지 `https://moneybookplus.com/**`, 로컬 시험 `http://localhost:8417/**`
  - 메일 코드 6자리, 1시간 유효. 메일 한 통에 코드와 링크가 함께 있고 한·영·베 문구입니다. Windows는 메일 링크로 앱이 열리지 않아 코드로만 로그인합니다.
- **SMTP**: 기본 메일 서버는 시간당 발송 수가 매우 적습니다. 출시 전에 **SMTP Settings**에서 자체 메일 서버를 연결하세요(Resend, SES 등). 보내는 주소 예: `help@studio417.com`.
- **Google**: 개인 Google 계정(studio417developer)의 Google Cloud 프로젝트 `moneybook-517714`(조직 없음, 결제 없음)에 만들었습니다(2026-12-14).
  - OAuth 동의 화면(브랜딩): 앱 이름 "MoneyBook"(홈페이지 영어판 이름과 맞춤), 로고 120×120(앱 아이콘), 대상 **외부**, 홈페이지·개인정보처리방침·약관 = moneybookplus.com, 승인된 도메인 = 개발·운영 supabase.co 주소와 moneybookplus.com. **2026-12-14 프로덕션으로 게시함**(기본 범위만이라 심사 없음). 새 프로젝트 직후엔 시험 사용자 저장·게시가 "업데이트 중 오류"로 한동안 실패했다가 나중에 됨.
  - **동의 화면의 처리방침·약관 주소는 moneybookplus.com 그대로 둔다(2026-12-28 확인).** Google 은 처리방침이 홈페이지와 같은 도메인에 있기를 요구하고, 홈페이지·처리방침 주소를 바꾸면 브랜드 인증을 다시 받아야 한다([변경 안내](https://support.google.com/cloud/answer/13464018), [인증 조건](https://developers.google.com/identity/protocols/oauth2/production-readiness/brand-verification)). studio417.com 으로 옮기려면 홈페이지까지 함께 바꾸고, 승인된 도메인 추가와 Search Console 소유권 확인이 필요하다. 재인증 중에는 게시된 화면이 그대로 보인다.
  - **브랜드 인증 완료·게시(2026-12-14)**: Search Console 에서 studio417developer 로 `https://moneybookplus.com/` 소유권 확인(HTML 파일 `googlefde608358bd7f673.html`, `website/build.py` 가 만든다. 지우면 확인이 풀린다) → 브랜딩 화면 「브랜딩 확인」이 몇 분 만에 통과 → 「브랜딩 게시」. 이제 구글 로그인 화면에 로고와 "MoneyBook(으)로 이동"이 보이고 supabase.co 는 안 보인다. 로고·이름·도메인을 바꾸면 다시 인증·게시해야 한다(인증 결과는 7일 안에 게시해야 함). 「인증 센터」 페이지는 자주 "로드할 수 없습니다"라 브랜딩 화면의 버튼을 쓴다.
  - 개발 서버 반영·로그인 확인 2026-12-14(시뮬레이터, 개발 앱).
  - 웹 OAuth 클라이언트 "Supabase dev prod": 승인된 리디렉션 URI는 개발·운영 Supabase 의 `https://<ref>.supabase.co/auth/v1/callback` 2개.
  - Client ID는 `supabase/config.jsonc` 의 `auth.external.google` 에 있습니다. **Client Secret은 만들 때 한 번만 보이니** 비밀번호 관리자에 보관하고, 저장소·채팅에 넣지 않습니다.
  - 반영(개발): 구글 시크릿은 입력창으로 받고(화면·기록에 안 남게), 애플 시크릿은 함께 다시 만듭니다(둘 중 하나라도 빠지면 빈 값이 올라갑니다):
    ```bash
    cd ~/dev/money-book && read -rs "SUPABASE_AUTH_EXTERNAL_GOOGLE_SECRET?Google Client Secret: " && export SUPABASE_AUTH_EXTERNAL_GOOGLE_SECRET && SUPABASE_AUTH_EXTERNAL_APPLE_SECRET="$(python3 tool/apple_client_secret.py <AuthKey_K27H7M3UH5.p8 경로>)" tool/supabase-dev.sh config push --yes
    ```
- **Apple**: 앱은 웹 방식(Supabase `signInWithOAuth`)이라 Services ID와 키(.p8)로 만든 시크릿이 필요합니다.
  - App Store 규칙상 Google 로그인을 넣으면 Apple 로그인도 있어야 합니다(앱은 둘 다 준비됨).
  - Apple 쪽(2026-12-14 만듦, 팀 `BDKHSJ35T5`):
    - 앱 ID `com.moneybookplus.app`, `com.moneybookplus.app.dev`: 둘 다 Sign in with Apple 켬
    - Services ID `com.moneybookplus.app.signin`: 도메인은 개발·운영 Supabase 주소 2개, 돌아올 주소는 각 `https://<ref>.supabase.co/auth/v1/callback`
    - 키 ID `K27H7M3UH5` (Sign in with Apple). `.p8` 파일은 사용자가 따로 보관합니다. 저장소·채팅에 넣지 않습니다.
    - App Store Connect 앱: 개발용 "머니북 DEV" (`com.moneybookplus.app.dev`, Apple ID 6847140436, SKU `moneybook-ios-dev`, TestFlight 용). 운영용 "머니북 플러스 - 똑똑한 가계부" (`com.moneybookplus.app`, Apple ID 6847142923, SKU `moneybook-ios`).
  - `supabase/config.jsonc`의 `auth.external.apple`에 Services ID가 들어 있습니다. 시크릿은 환경변수로만 넣습니다. 반영은 사용자가 터미널에서 직접 합니다(값이 화면·대화에 남지 않게):
    ```bash
    SUPABASE_AUTH_EXTERNAL_APPLE_SECRET="$(python3 tool/apple_client_secret.py <AuthKey_K27H7M3UH5.p8 경로>)" tool/supabase-dev.sh config push --yes
    ```
    운영은 같은 방식으로 `supabase config push`를 실행합니다. 시크릿 없이 push 하면 빈 시크릿이 올라가 Apple 로그인이 깨집니다.
  - **시크릿은 최대 6개월만 유효합니다**(스크립트는 180일). 만들 때 찍히는 만료일을 아래에 적고, 그 전에 다시 만들어 개발·운영 둘 다 push 합니다.
    - 개발 서버 시크릿 만료일: **2027-06-12** (2026-12-14 넣음)
    - 개발 서버에서 iOS 시뮬레이터로 Apple 로그인 확인(2026-12-14): 동의 화면에 "MoneyBook", 로그인 뒤 앱 안 브라우저가 저절로 닫히고 가계부로 들어감.
    - 운영 서버 시크릿 만료일: **2027-06-12** (2026-12-14 넣음)

## 2. PowerSync

1. https://www.powersync.com 에서 계정을 만들고 프로젝트를 만듭니다. 인스턴스는 **Production 하나만, 지역은 일본(JP)** 으로 합니다(개인정보처리방침에 처리 국가를 일본으로 적었다. 바꾸면 방침 3개 언어를 먼저 고친다). 개발 서버용으로 같은 프로젝트에 **development 인스턴스(JP)** 를 하나 더 두고, 개발 Supabase 에 연결합니다(아래 2~5단계를 개발 값으로 한 번 더).
2. Supabase **SQL Editor**에서 PowerSync 전용 DB 사용자를 만듭니다. 비밀번호는 직접 정하고(영문·숫자 24자 이상) 비밀번호 관리자에 보관합니다. 실행한 뒤 자동 저장된 쿼리는 지웁니다(비밀번호가 남는다).
   ```sql
   create role powersync_role with replication bypassrls login password '여기에_비밀번호';
   grant usage on schema public to powersync_role;
   grant select on
     public.households, public.household_members, public.profiles, public.private_viewers,
     public.account_groups, public.accounts, public.categories, public.import_batches,
     public.recurring_rules, public.transactions, public.attachments, public.budgets, public.exchange_rates
   to powersync_role;
   ```
   - 동기화하는 13개 표만 읽게 합니다(쿠폰·지급 내역·관리자 명단 등은 못 읽고, 쓰기 권한은 없음). 동기화할 표를 더하면 여기와 publication 에 함께 더합니다.
   - publication(`powersync`)은 마이그레이션에서 이미 만들었습니다.
3. PowerSync **Database Connection → Connect Postgres Manually**(가이드 설정 "Set Up with Supabase"는 Supabase 계정 권한을 넘기므로 쓰지 않는다).
   - Host: Supabase **Connect → Direct connection**의 `db.<프로젝트>.supabase.co`, Port `5432`, Database `postgres`
   - Username `powersync_role`, SSL Mode `verify-full`(인증서는 비워 두어도 연결됨)
4. **Client Auth**: **Use Supabase Auth** 체크, Legacy JWT Secret 은 비움.
   - JWKS URI: `https://<프로젝트>.supabase.co/auth/v1/.well-known/jwks.json` (프로젝트가 ES256 비대칭 키를 쓴다)
   - JWT Audience: `authenticated`
   - **Save and Deploy**
5. **Sync Streams**에 `supabase/powersync/sync-config.yaml` 내용을 통째로 붙여 넣고 **Validate → Deploy** 합니다.
   - 새 형식(Sync Streams, `edition: 3`)이라 앱의 PowerSync SDK 1.17 이상이 필요합니다(지금 2.6.x). 시간 값이 ISO 형식으로 내려와 앱이 쓰는 값과 같다.
   - 서버 표에 열을 더하면 **마이그레이션 → 이 설정 다시 배포 → 앱 배포** 순서로 합니다. 거꾸로 하면 앱이 올리는 변경이 서버에서 거부돼 대기열이 막힐 수 있습니다.
6. 인스턴스 URL(`https://xxxx.powersync.journeyapps.com`)을 적어 둡니다.

## 3. 앱에 넣기 (개발용 / 운영용)

`flutter_app/cloud.prod.json`(운영)과 `flutter_app/cloud.dev.json`(개발)을 만듭니다. `.gitignore`에 있어서 저장소에 올라가지 않습니다.

```json
{
  "MB_ENV": "prod",
  "MB_SUPABASE_URL": "https://xxxx.supabase.co",
  "MB_SUPABASE_KEY": "sb_publishable_…",
  "MB_POWERSYNC_URL": "https://xxxx.powersync.journeyapps.com"
}
```

개발용은 `"MB_ENV": "dev"`에 개발 서버 값을 넣습니다. 실행·빌드는 항상 `tool/env.sh`로 합니다.

```bash
cd flutter_app
tool/env.sh dev run -d <기기>             # 개발 서버에 붙는 "머니북 DEV"
tool/env.sh prod build ios --release      # 운영 서버에 붙는 "머니북"
```

| | 운영 | 개발 |
|---|---|---|
| 앱 id | `com.moneybookplus.app` | `com.moneybookplus.app.dev` |
| 홈 화면 이름 | 머니북 / MoneyBook | 머니북 DEV (iOS 영어·베트남어 설정에서는 MoneyBook) |
| 기기 안 DB | `moneybook.db` | `moneybook-dev.db` |
| 로그인 돌아오는 주소 | `com.moneybookplus.app://login-callback` | `com.moneybookplus.app.dev://login-callback` |
| 화면 | — | 오른쪽 위 DEV 띠 |

- 두 앱은 한 기기에 나란히 깔리고 데이터가 섞이지 않습니다.
- Android 는 gradle 이 `MB_ENV`를 직접 읽습니다. iOS·macOS 는 `tool/env.sh`가 `Env.xcconfig`(저장소에 안 올림)를 써서 앱 id·이름을 바꾸므로, 스크립트 없이 Xcode·flutter 로 바로 빌드하면 **직전에 고른 환경의 앱 id** 로 빌드됩니다.
- **2026-12-14 운영 반영**: 분석 마이그레이션 2개(`20261212000002`·`…03`, 13개월 삭제 예약 확인), `review-login` 함수, 비밀값 REVIEW_EMAIL·REVIEW_CODE(심사용 `+review` 주소), Google·Apple 로그인 켜기와 시크릿. 운영 SMTP 는 이미 Resend(smtp.resend.com). `revenuecat-webhook` 은 인앱 결제가 없는 첫 출시라 배포하지 않음. 반영 뒤 `supabase config diff` 의 선언 항목 차이 0.
  - 함정: `supabase secrets set` 은 터미널이 아니면 `--yes` 가 있어야 한다(없으면 아무것도 안 바꾸고 끝남). `db push` 는 `--remote` 가 없으면 로컬을 본다.
- **2026-12-17 운영 반영**: `20261218000000_refund_pending`(거래에 환급 예정 칸, 기본값 false). iOS 1.0.1 출시 전에 넣음. 1.0 앱은 이 칸을 쓰지 않아 영향 없음.
- **2026-12-17 심사 코드 만료**: `review-login` 이 `REVIEW_CODE_UNTIL`(ISO 시각) 뒤로는 거절한다. 개발·운영 함수 배포, 운영 값 2026-12-31T15:00:00Z(한국 1월 1일 0시, 1.0.1 심사용). 다음 제출 때는 REVIEW_CODE 와 이 값을 함께 다시 넣는다. 2026-12-24 운영 코드를 바꾸고 만료를 2027-03-31T15:00:00Z 로 늘렸다(Play 심사용).
- 서버 반영 순서: **개발 서버에 마이그레이션·설정 → 개발용 앱으로 시험 → 운영 서버 → 운영 앱**. 개발 서버에는 `tool/supabase-dev.sh config push --yes`·`tool/supabase-dev.sh db push` 로 반영합니다. 운영 연결(`supabase/.temp`)은 건드리지 않고, `supabase` 폴더 복사본을 개발 서버(`flutter_app/cloud.dev.json`의 주소)에 연결해 씁니다. 개발용 앱 로그인 주소(`com.moneybookplus.app.dev://login-callback`)는 이 복사본에만 더해져 개발 서버에만 들어갑니다. 운영 `config.jsonc`에 직접 넣지 않습니다.
- 개발 Supabase 도 **SMTP를 연결해야** 메일 문구(`config push`)가 들어갑니다. 무료 요금제는 기본 메일 서버로 메일 문구를 바꿀 수 없습니다.

## 3-1. 앱 심사관 로그인 (고정 코드)

애플·구글 심사관은 우리 메일로 오는 로그인 코드를 받을 수 없습니다. 심사용 계정 하나만 서버 비밀값의 고정 코드로 로그인되게 합니다(`supabase/functions/review-login`).

1. 심사용 메일은 개인 계정과 다른 주소로 합니다(예: Gmail 의 `이름+review@gmail.com`, 메일은 같은 받은편지함으로 온다). 계정은 고정 코드로 처음 로그인할 때 만들어집니다. 시험 데이터만 넣습니다.
2. 함수 배포: 개발 `tool/supabase-dev.sh functions deploy review-login --use-api --yes`, 운영 `supabase functions deploy review-login --use-api --yes`.
3. 비밀값은 직접 넣습니다(값은 저장소·앱·대화에 남기지 않습니다). 코드는 **12자리 이상**의 무작위 숫자로 합니다. 짧으면 함수가 꺼진 것으로 봅니다.
   ```bash
   supabase secrets set REVIEW_EMAIL=<심사용 메일> REVIEW_CODE=<12자리 이상 숫자>
   ```
4. 심사 제출 때 App Review 정보에 그 메일과 코드를 적고, "메일로 코드 받기를 누른 뒤 이 코드를 넣으면 로그인됩니다"라고 안내합니다.
5. 끄려면 `supabase secrets unset REVIEW_CODE`.

- 앱은 메일 코드가 틀렸고 넣은 코드가 12자 이상일 때만 이 함수를 부릅니다. 평소 6자리 코드 사용자에게는 영향이 없습니다.

**공용 테스트 계정 = 심사용 계정.** 개발할 때도 이 계정을 같이 씁니다.
- 개발용 앱 자동 로그인: `cd flutter_app && sh tool/dev_login_setup.sh` → 개발 서버의 REVIEW_EMAIL·REVIEW_CODE 와 같은 값을 직접 입력.
  `cloud.dev.json`(.gitignore)에만 들어가고, 개발용 앱은 시작할 때 로그아웃 상태면 이 계정으로 로그인합니다. 끄기: `--off`.
- 운영 빌드는 값이 있어도 쓰지 않습니다(`CloudConfig.devLogin`, MB_ENV=dev 일 때만).
- 운영 심사용 계정은 운영 서버에 따로 정합니다(다른 코드).

## 3-2. 클라우드 빌드 (Xcode Cloud, iOS·Mac 운영 빌드)

애플 개발자 계정이 생긴 뒤 켭니다. 저장소 쪽 준비는 끝나 있습니다.

- 준비 스크립트: `flutter_app/ios/ci_scripts/ci_post_clone.sh`, `flutter_app/macos/ci_scripts/ci_post_clone.sh` → 실제 일은 `flutter_app/tool/xcode_cloud_prepare.sh`.
  - Flutter 설치(GitHub 빌드와 같은 버전), `pub get`, 서버 값·빌드 번호를 박은 Flutter 설정 생성. Podfile 이 생기면 `pod install`.
  - 빌드 전에 센다: 운영 앱 id, 개인정보 매니페스트, 암호화 신고 값, 박힌 서버 값, 빌드 번호. 하나라도 어긋나면 멈춘다.
  - 이 맥에서 시험할 때: `MB_SUPABASE_URL=… MB_SUPABASE_KEY=… MB_POWERSYNC_URL=… CI_BUILD_NUMBER=1 flutter_app/ios/ci_scripts/ci_post_clone.sh` (시험 값으로 돌리면 끝나고 `tool/env.sh prod build ios --config-only --release` 로 되돌린다).
- App Store Connect → Xcode Cloud 워크플로 (사람이 할 일):
  - 워크스페이스 `flutter_app/ios/Runner.xcworkspace`(Mac 은 `flutter_app/macos/Runner.xcworkspace`, 워크플로를 따로 만든다), 스킴 `Runner`(공유돼 있음).
  - 작업: **아카이브 → 배포 준비: App Store Connect**. "빌드"만 있으면 아무것도 올라가지 않는다.
  - 서명: 클라우드 관리 서명. 시작 조건: 수동(푸시마다 빌드가 돌지 않게).
  - 환경 변수(**비밀**): `MB_SUPABASE_URL`, `MB_SUPABASE_KEY`, `MB_POWERSYNC_URL` — 운영 값. 없으면 빌드가 멈춘다.
- iPad: 지금 iPhone·iPad 둘 다 지원으로 선언돼 있어 App Store Connect 가 13" iPad 스크린샷을 요구한다.

## 3-3. Android 출시 서명 (Google Play 업로드 키)

한 번만 한다. 비밀번호는 직접 입력하고, 대화·저장소·문서에 적지 않는다.

1. `cd flutter_app && tool/android_upload_key.sh` → 비밀번호 두 번 입력.
   - 키 파일: `~/.money-book/upload-keystore.jks` (저장소 밖)
   - 연결 파일: `flutter_app/android/key.properties` (.gitignore, 비밀번호가 들어 있다)
2. 🔴 키 파일과 비밀번호를 비밀번호 관리자 등에 백업한다.
3. 빌드: `tool/env.sh prod build appbundle --release` → `build/app/outputs/bundle/release/app-release.aab` 를 Play Console 에 올린다.
   - Play Console 에서 **Play 앱 서명**을 켠다(기본값). 업로드 키를 잃어도 Google 에 재설정을 요청할 수 있다.
4. key.properties 가 없으면 디버그 키로 서명된다. 이 파일은 스토어에 올라가지 않는다.

## 3-4. 광고 (Google AdMob)

무료판 휴대폰 앱(Android·iPhone·iPad)의 모든 탭 아래에 배너 하나. 비맞춤 광고만, 광고 등급 G.
자녀 화면·데스크톱·'광고 없음' 계정에는 보이지 않는다. 코드: `lib/services/ads.dart`, `lib/ui/ad_banner.dart`.

- 개발용 앱은 언제나 Google 공개 시험 광고를 쓴다(값을 넣지 않아도 된다).
- 운영용: AdMob 에서 앱(Android·iOS)과 배너 광고 단위를 만들고 아래 값을 넣는다. 모두 공개 값이지만 저장소에는 적지 않는다.

| 키 | 넣는 곳 | 없으면 |
|---|---|---|
| `MB_ADMOB_ANDROID_APP_ID` (`ca-app-pub-…~…`) | `cloud.prod.json` | 시험 앱 ID(광고는 안 보임) |
| `MB_ADMOB_ANDROID_BANNER` (`ca-app-pub-…/…`) | `cloud.prod.json` | 광고 안 보임 |
| `MB_ADMOB_IOS_APP_ID` | `cloud.prod.json`, Xcode Cloud 환경변수 | 시험 앱 ID |
| `MB_ADMOB_IOS_BANNER` | `cloud.prod.json`, Xcode Cloud 환경변수 | 광고 안 보임 |

- Android 는 광고 ID·개인정보 보호 샌드박스 권한을 매니페스트에서 뺐다(가족 정책). 다시 넣지 않는다.
- EU·영국 사용자에게는 Google 동의 화면(UMP)이 뜬다. AdMob 「개인정보 보호 및 메시지」에서 GDPR 메시지를 만들어 두어야 한다.
- 홈페이지 `app-ads.txt` 는 `website/build.py` 가 만든다(AdMob 게시자 ID). 스토어 등록 정보의 개발자 웹사이트를 moneybookplus.com 으로 적어야 AdMob 이 찾는다.

**AdMob 승인 기록** (AdMob 계정은 Play Console 계정과 다르다)

| 날짜 | 상태 |
|---|---|
| 12-14 | AdMob 계정 설정 |
| 12-17 | 앱 목록 대신 "계정이 승인되지 않았습니다" 화면 → 사용자 승인으로 정책 확인란에 동의하고 다시 제출. iOS 앱은 App Store(6847142923)에 연결 |
| 12-18~21 | 계정 인증 진행 중, iOS 앱 "준비 중 · 검토 중", 정책 센터 문제 없음, 광고 요청 0건 |
| 12-24 | Android 스토어판 1.0.2(3)에서 광고 no fill(코드 3) |
| 12-25 | **다시 "계정이 승인되지 않았습니다"**. 표시된 항목은 "AdMob 프로그램 정책 준수" 하나, 구체적인 사유 없음. 다시 제출은 **보류**(사용자 결정) |

- 승인 상태는 https://admob.google.com/v2/home 에서 본다. 승인되지 않으면 `/signup` 으로 넘어가고 앱 목록이 보이지 않는다.
- "다시 제출"은 정책 동의가 들어 있어 사용자 승인을 받고 누른다. 무작정 반복하지 말고 Google 메일에서 사유를 먼저 찾는다.
- 앱마다 스토어를 연결해야 게재 제한이 풀린다. Android 는 Play 에 공개된 뒤에 한다.

**광고 없음(테스트용)**: 관리 페이지(`/admin/coupons/`)의 「광고 없음」에서 이메일로 켜고 끈다(`admin_set_no_ads`).
앱은 시작할 때와 다시 앞으로 올 때 `my_no_ads()` 로 묻는다. 나중에 '광고 제거' 구독을 붙이면 같은 `no_ads` 권한(entitlements)을 스토어가 넣는다.

## 3-5. 구독 (RevenueCat) — 첫 출시에는 끔

**첫 출시는 앱 안 구매 없이 낸다(2026-12-11 결정).** 운영 설정에 RevenueCat 키를 넣지 않으면 앱 안 결제는 꺼진 채로 나가고,
「머니북 Plus」 화면은 개발용 앱 설정에만 보인다(시험용). Plus 는 지금처럼 쿠폰·관리자 지급(`premium_grants`)으로만 준다.

구조: 앱(purchases_flutter) → 스토어 결제 → RevenueCat → 웹훅 `revenuecat-webhook` → `rc_apply()` → `entitlements`.
앱 사용자 ID 는 Supabase user id(로그인한 뒤에만 산다). Plus 인지는 언제나 서버 `my_plus()`·`has_entitlement()` 로 판단한다.
코드: `lib/services/billing.dart`, `lib/app/plus.dart`, `lib/features/account/plus_page.dart`, `supabase/functions/revenuecat-webhook/`.

켤 때 할 일:
1. RevenueCat 프로젝트를 만들고 App Store·Google Play 앱을 연결한다(스토어에서 구독 상품을 먼저 만든다).
2. Entitlement 를 identifier 그대로 `premium`(머니북 Plus), `no_ads`(광고 제거)로 만든다. 다른 이름은 웹훅이 무시한다.
   Offering 의 **current** 에 보일 패키지(월·연·평생)를 넣는다. 앱은 current offering 만 보여 준다.
3. 서버 비밀값(개발 서버 먼저: `tool/supabase-dev.sh secrets set --remote …`):
   - `REVENUECAT_WEBHOOK_AUTH`: 24자 이상 아무 문자열. RevenueCat 웹훅의 Authorization header 값에 똑같이 넣는다.
   - `REVENUECAT_SECRET_KEY`: RevenueCat 비밀 API 키(`sk_…`, v1). 앱에 넣는 공개 키와 다르다.
4. 함수 배포: `supabase functions deploy revenuecat-webhook`(개발은 `tool/supabase-dev.sh functions deploy revenuecat-webhook --remote`).
   RevenueCat → Integrations → Webhooks 에 `https://<프로젝트>.supabase.co/functions/v1/revenuecat-webhook` 를 넣고 「Send test event」로 확인.
5. 앱 공개 SDK 키를 넣는다:

| 키 | 넣는 곳 | 없으면 |
|---|---|---|
| `MB_RC_APPLE_KEY` (`appl_…`) | `cloud.prod.json`, Xcode Cloud 환경변수 | iPhone·Mac 에서 살 수 없음 |
| `MB_RC_GOOGLE_KEY` (`goog_…`) | `cloud.prod.json` | Android 에서 살 수 없음 |
| `MB_RC_TEST_KEY` (`test_…`, RevenueCat Test Store) | `cloud.dev.json` 만 | 개발용 앱도 위 키를 쓴다 |

   탈퇴한 회원을 RevenueCat 에서도 지우는 `revenuecat-cleanup` 도 함께 배포한다(마이그레이션 `20261228000000`·`20261228000001` 먼저).
   탈퇴하면 번호가 `rc_delete_queue` 에 적히고 한 시간마다 지운다. 켤 때 시험 계정으로 구매 → 탈퇴 → RevenueCat 고객 목록에서 사라지는지 확인한다.
6. 설정 화면의 「머니북 Plus」 항목을 운영에도 보이게 한다(`settings_page.dart` 의 `CloudConfig.isDev` 조건).
7. 스토어 심사 전: 개인정보처리방침·이용약관에 구독(자동 갱신·해지 방법)을 넣고, App Store Connect 에 구독 상품 설명·스크린샷을 올린다.

- 쿠폰은 홈페이지에서만 넣는다. 앱 안에서는 쿠폰·웹 결제를 안내하지 않는다(스토어 규칙).
- 관리자가 켠 광고 없음(`store = 'admin'`)은 웹훅이 건드리지 않는다.
- 테스트: `sh supabase/tests/run.sh`(SQL + `node --test` 로 웹훅 계산 부분).

## 4. 켜기 전에 확인할 것

- ~~개인정보처리방침·계정 삭제 안내 고치기~~ → 반영됨(2026-12-12 확인, `website/src/legal/*/`). 로그인 수집 항목, Supabase·PowerSync 위탁, 국외 이전,
  만 14세 미만 아동(방침 6절), 사용 통계, 탈퇴 때 주인 자리 자동 승계(계정 및 데이터 삭제 안내)까지 들어 있다. 수집 항목이 늘면 방침도 함께 고친다.
- **가족 초대는 무료입니다**(2026-12-12, `20261212000001_family_free.sql`). 방침: **첫 출시에는 유료 예정 기능을 모두 무료로 열고, 사용자가 많아진 다음 일부를 Plus 전용으로 바꾼다.** 지금 서버가 막는 유료 기능은 가족 초대뿐이었다. 그때는 `accept_invite` 에 주인의 Plus 확인을 되살리고, 이미 함께 쓰는 가족을 어떻게 할지(계속 허용할지) 먼저 정합니다. 개발 서버에만 반영, 운영은 다음 일괄 반영 때.
- **쿠폰 관리 화면**: https://moneybookplus.com/admin/coupons/ (관리자 계정만, 이메일 코드 로그인). 쿠폰 만들기·막기·바로 지급·지급 내역.
  관리자 추가는 SQL Editor에서만 합니다.
  ```sql
  insert into app_admins (user_id) select id from auth.users where email = '관리자 이메일';
  ```
- **Plus 쿠폰·직접 지급을 SQL로 할 때**(관리 화면과 같은 일, SQL Editor에서만):
  ```sql
  -- 3개월 쿠폰 10장(1장 1명, 90일 안에 사용). 코드는 XXXX-XXXX-XXXX
  select * from admin_create_coupons(months => 3, how_many => 10, note => '베타 테스터');
  -- 여러 명이 쓰는 이벤트 쿠폰(1인 1회, 500명까지)
  select * from admin_create_coupons(months => 1, max_uses => 500, valid_days => 30, note => '출시 이벤트');
  -- 가입한 사람에게 바로 2개월
  select admin_grant_premium('someone@example.com', 2, '불편 보상');
  ```
  - 쿠폰은 홈페이지 **moneybookplus.com/account/** 에서 넣습니다. 앱 안에는 쿠폰 입력을 두지 않습니다(스토어 규칙 3.1.1).
  - 쿠폰·지급 기간은 남은 기간 뒤에 이어 붙습니다. 스토어 구독과 겹치면 둘 중 늦게 끝나는 날까지 Plus입니다.
- **홈페이지 계정 페이지 켜기**: GitHub 저장소 **Settings → Secrets and variables → Actions → Variables**에 `MB_SUPABASE_URL`, `MB_SUPABASE_KEY`(공개 publishable 키)를 넣습니다. 없으면 계정 페이지는 "준비 중"으로 나옵니다. 비밀(secret) 키는 넣으면 빌드가 멈춥니다.
- **첨부 사진**: 로그인한 기기는 사진 파일을 저장소(`attachments` 버킷)에 올리고, 다른 기기·가족의 사진을 받습니다(`lib/services/photo_sync.dart`).
  사진 행이 지워지면(거래·계좌·가계부 삭제, 탈퇴 포함) 서버가 경로를 `storage_trash`에 적고, 한 시간마다 Edge Function `storage-cleanup`이 파일을 지웁니다. 처음 한 번 설정:
  ```bash
  supabase functions deploy storage-cleanup --no-verify-jwt   # 정리 함수(누가 불러도 storage_trash 에 적힌 것만 지운다)
  ```
  ```sql
  -- SQL Editor: 주기 실행이 부를 프로젝트 주소(저장소에는 적지 않는다)
  select vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
  ```

## 5. 서버 SQL 테스트 (로컬)

도커만 있으면 됩니다. 실제 Supabase 프로젝트는 건드리지 않습니다.

```bash
sh supabase/tests/run.sh
```
