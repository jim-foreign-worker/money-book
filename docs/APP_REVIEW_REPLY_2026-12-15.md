# App Review 회신 (2026-12-15, Guideline 2.1 Information Needed)

Apple 이 요청한 것: ① 실기기 화면 녹화 ② 아래 2~7번 답. 같은 내용을 「앱 심사 정보 › 메모」에도 넣으라고 했다.
심사 로그인 값(이메일·코드)은 여기 쓰지 않는다. "Sign-in information" 칸을 가리키기만 한다.

## 화면 녹화 순서 (실제 iPhone, 최신 iOS, TestFlight 빌드 5)

1. 앱이 꺼진 상태에서 녹화 시작 → 앱 실행
2. 로그인: 심사용 이메일 입력 → 「이메일로 로그인 코드 받기」 → 코드 칸에 심사 코드 → 로그인
3. 「커피 4,000원」 한 줄 입력으로 거래 추가 → 달력 → 통계 → 자산
4. 영수증 촬영(또는 사진 선택)으로 금액 인식
5. 설정 › 가족 가계부 › 초대 화면까지
6. 설정 › 로그아웃·계정 삭제 화면에서 「계정 삭제」 확인 창까지 (심사 계정이므로 실제 삭제는 하지 않고 취소)
7. 로그아웃 → 「로그인 없이 이 기기에서만 쓰기」도 한 번 보여주기

## 회신 본문 (영어, 그대로 붙여넣기)

```
Hello App Review team,

Thank you for reviewing MoneyBook Plus. The screen recording is attached. Answers to your questions:

1. Screen recording
Recorded on a physical iPhone with the latest iOS. It starts at app launch and shows sign-in with the demo account, adding transactions, calendar, statistics, assets, receipt scanning (Transactions tab › receipt icon at the top right › Scan receipt), the family-sharing invite code, and the account deletion flow (Settings › Account › Delete account; in the recording we tap Cancel so the demo account stays available for you). There is no public user-generated content and there are no paid features in this version.

2. Purpose and audience
MoneyBook Plus is a personal and household budget app for individuals, couples and families. Users record income and expenses in one line (for example "Coffee 4,000"), paste card/bank SMS messages, or scan receipts, and see a calendar, category statistics, budgets and account balances. A family can share one budget, and parents can give children a simple allowance ledger. It solves the problem of keeping a shared household budget without spreadsheets.

3. How to access the main features
- Sign in: enter the email from "Sign-in information", tap "Email me a sign-in code", ignore the email, type the review code (the "Password" in "Sign-in information") into "Sign-in code" and tap "Sign in". The account is created on first sign-in.
- Or tap "Use on this device only, without signing in" to try everything locally.
- Main features: Transactions tab (one-line input bar at the bottom; Calendar / By Month / Summary views; receipt icon at the top right), Assets, Statistics, Rates, Settings › Share with family.
- Account deletion: Settings › Account › Delete account.
No sample files are needed.

4. External services
- Supabase: account sign-in (email code, Sign in with Apple, Google Sign-In) and cloud database
- PowerSync: syncing the user's ledger between devices
- Resend: sending sign-in code emails
- Frankfurter (api.frankfurter.dev) and fawazahmed0 currency-api (via jsDelivr): daily exchange rates
- Google AdMob: non-personalized banner ads (no tracking, no IDFA; no ads on child screens)
- Apple Vision framework: receipt text recognition, on device (photos are not uploaded for recognition)
No AI services are used.

5. Regional differences
The app works the same in all regions. The only difference: pasting card/bank SMS messages recognizes formats from Korean and Vietnamese banks and card companies; elsewhere users enter transactions manually or by receipt scan.

6. Regulated industry
Not applicable. MoneyBook Plus is a budgeting tool only. It does not connect to bank accounts, move money, or give financial advice.

7. In-App Purchase
None in this version. All features are free.

Thank you.
```