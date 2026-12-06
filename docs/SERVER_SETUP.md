# 서버 설정 (Supabase + PowerSync)

> 로그인·동기화·가족 초대를 켜는 방법입니다. 계정과 프로젝트는 직접 만드셔야 합니다.
> 앱 코드와 SQL은 준비되어 있습니다. 아래 순서대로 값을 넣고 `cloud.json`을 만들면 켜집니다.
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

- **URL Configuration → Redirect URLs**에 `com.moneybookplus.app://login-callback`을 추가합니다.
  - Site URL은 `https://moneybookplus.com`으로 둡니다.
- **Email**: 기본으로 켜져 있습니다.
  - **Email Templates → Magic Link** 본문에 6자리 코드 `{{ .Token }}`를 넣어야 합니다. 앱은 코드 입력과 링크 둘 다 받습니다.
  - Windows는 메일 링크로 앱이 열리지 않아서 코드로만 로그인합니다.
  - 예: `로그인 코드: {{ .Token }}` 다음 줄에 `<a href="{{ .ConfirmationURL }}">앱에서 로그인</a>`
- **SMTP**: 기본 메일 서버는 시간당 발송 수가 매우 적습니다. 출시 전에 **SMTP Settings**에서 자체 메일 서버를 연결하세요(Resend, SES 등). 보내는 주소 예: `help@studio417.com`.
- **Google**: Google Cloud Console에서 OAuth 클라이언트를 만듭니다.
  - 유형은 **웹 애플리케이션**입니다.
  - 승인된 리디렉션 URI: Supabase가 보여 주는 `https://xxxx.supabase.co/auth/v1/callback`
  - Client ID와 Secret을 Supabase **Providers → Google**에 넣습니다.
- **Apple**: Apple Developer에서 Services ID와 키(.p8)를 만들어 Supabase **Providers → Apple**에 넣습니다. Apple 개발자 계정이 필요합니다.
  - App Store 규칙상 Google 로그인을 넣으면 Apple 로그인도 있어야 합니다(앱은 둘 다 준비됨).

## 2. PowerSync

1. https://www.powersync.com 에서 계정을 만들고 인스턴스를 만듭니다. 지역은 Supabase와 가까운 곳으로 고릅니다.
2. Supabase **SQL Editor**에서 PowerSync 전용 DB 사용자를 만듭니다. 비밀번호는 직접 정하고 비밀번호 관리자에 보관합니다.
   ```sql
   create role powersync_role with replication bypassrls login password '여기에_비밀번호';
   grant select on all tables in schema public to powersync_role;
   alter default privileges in schema public grant select on tables to powersync_role;
   ```
   publication(`powersync`)은 마이그레이션에서 이미 만들었습니다.
3. PowerSync 인스턴스의 **Database connection**에 Supabase 접속 정보를 넣습니다.
   - 사용자는 `powersync_role`입니다.
   - Supabase **Connect → Direct connection**의 호스트를 씁니다.
4. **Client Auth**에서 **Use Supabase Auth**를 켭니다. 새 JWT 서명 키를 쓰면 JWKS URI가 자동으로 잡힙니다.
5. **Sync Rules**에 `supabase/powersync/sync-rules.yaml` 내용을 붙여 넣고 **Deploy**합니다.
6. 인스턴스 URL(`https://xxxx.powersync.journeyapps.com`)을 적어 둡니다.

## 3. 앱에 넣기

`flutter_app/cloud.json`을 만듭니다. 이 파일은 `.gitignore`에 있어서 저장소에 올라가지 않습니다.

```json
{
  "MB_SUPABASE_URL": "https://xxxx.supabase.co",
  "MB_SUPABASE_KEY": "sb_publishable_…",
  "MB_POWERSYNC_URL": "https://xxxx.powersync.journeyapps.com"
}
```

실행·빌드할 때 넣습니다.

```bash
flutter run --dart-define-from-file=cloud.json
```

## 4. 켜기 전에 확인할 것

- **개인정보처리방침·계정 삭제 안내 고치기.** 지금 문서는 "계정 없이 쓰는 앱" 기준입니다. 공개 빌드에 로그인을 넣기 전에 아래를 추가해야 합니다.
  - 수집 항목: 이메일, 이름, 로그인 서비스 식별자, 가계부 데이터
  - 처리 위탁: Supabase, PowerSync
  - 국외 이전: 서버 나라
  - 자녀(만 14세 미만) 처리
  - 탈퇴 동작: 주인 가계부는 다른 어른에게 자동으로 넘어감. 지금 안내문은 "탈퇴 전에 넘기라"고 되어 있습니다.
- **가족 초대는 Plus 전용입니다.** 서버가 초대 수락 때 주인의 `premium`을 확인합니다. 결제를 붙이기 전에 테스트하려면 SQL Editor에서 테스트 계정에 권한을 줍니다.
  ```sql
  insert into entitlements (user_id, entitlement, store) values ('<사용자 id>', 'premium', 'test');
  ```
- **첨부 사진 업로드는 아직 없습니다.** 사진 행(attachments)은 동기화되지만 파일은 아직 각 기기에만 있습니다. 탈퇴할 때 서버의 사진 파일을 지우는 정리 작업도 사진 업로드와 함께 만듭니다.

## 5. 서버 SQL 테스트 (로컬)

도커만 있으면 됩니다. 실제 Supabase 프로젝트는 건드리지 않습니다.

```bash
sh supabase/tests/run.sh
```
