# Google Play 출시 준비 (2026-12-24)

개발자 계정: Studio417 **조직 계정**. 결제·D-U-N-S·본인 확인·웹사이트·전화번호 인증 모두 완료(12-24).
로그인 계정과 연락처는 소유자가 관리한다. Play Console 은 `studio417.com` 용 Google 계정으로 연다.

## 1. 앱 만들기에 넣을 값

| 칸 | 값 |
|---|---|
| 앱 이름 | 머니북 플러스 - 똑똑한 가계부 |
| 기본 언어 | 정하기 전. App Store 와 맞추려면 영어(미국) |
| 앱/게임 | 앱 |
| 무료/유료 | 무료 (**출시 뒤 유료로 못 바꾼다**. 앱 안 구매는 나중에 넣을 수 있다) |
| 패키지 이름 | `com.moneybookplus.app` (첫 업로드 뒤 못 바꾼다) |
| 카테고리 | 금융 |
| 개인정보 처리방침 | https://moneybookplus.com/privacy/ (영어 `/en/privacy/`) |
| 계정 삭제 주소 | https://moneybookplus.com/delete-account/ |

## 2. 올릴 자료

| 자료 | 위치 | 상태 |
|---|---|---|
| 앱 파일(AAB) | `flutter_app/tool/env.sh prod build appbundle --release` → `flutter_app/build/app/outputs/bundle/release/app-release.aab` | 아래 §5 |
| 아이콘 512 | `store_assets/final/play/icon_512.png` | 있음 |
| 대표 이미지 1024×500 | `store_assets/final/play/feature_<언어>.png` (8개 언어) | 있음 |
| 휴대폰 스크린샷 | `store_assets/final/android/<언어>/` (1080×1920, 8개 언어 4장씩) | 있음 |
| 이름·간단한 설명·설명 | `store_assets/play_text/<언어>/` (12개 언어). STORE_LISTING 에서 `python3 tool/play_text.py` 로 뽑는다(자녀 문구만 뺌) | 있음 |

만들기: `python3 flutter_app/tool/store_shots/compose.py play store_assets/final/play`

## 3. 앱 콘텐츠 설문

- 광고 포함: 예. 광고 ID 사용: **아니요**(AD_ID 권한을 뺐다).
- 데이터 보안: STORE_LISTING §5 「Google Play 데이터 보안」.
- 콘텐츠 등급: STORE_LISTING §6.
- 금융 기능 신고: 개인 가계부(예산 관리)만. 대출·송금·투자·암호화폐 없음.
- 앱 액세스: 로그인 없이 쓸 수 있지만, 가족 공유 심사를 위해 심사 계정을 넣는다(REVIEW_CODE 를 사용자가 다시 켜야 한다. 지금 값은 2026-12-31T15:00Z 에 꺼진다).

## 4. 타깃 연령층: 13세 이상으로 먼저 출시 (2026-12-24 사용자 결정, 안 A)

Play 용 설명에서만 자녀 문구를 뺐다(App Store 설명은 그대로).

Google 가족 정책(2026-12-24 확인): 13세 미만과 성인을 함께 대상으로 하면 **중립적인 나이 확인 화면**(생년월일을 자유롭게 입력)이 필요하다. 아동이나 나이를 모르는 사용자에게는 자체 인증된 광고 SDK 로 비맞춤 광고만 보일 수 있다.
지금 앱에는 나이 확인 화면이 없고, 로그인하지 않은 사용자에게도 광고가 나온다. 12-10 에는 "13세 미만 포함"으로 정했지만 이대로 내면 거절될 수 있다.

- 안 A: 첫 출시는 **13세 이상**만 선택. 스토어 문구·이미지에서 아이를 앞세우지 않는다. 자녀 초대 기능이 있어 Google 이 아동 대상으로 볼 위험은 남는다.
- 안 B: 13세 미만 포함. 나이 확인 화면과 아동용 광고 처리를 먼저 만든다.

## 5. 진행 기록

- 12-24: 출시 방식 빌드가 켜지자마자 멈추는 문제(R8 이 WorkDatabase 생성자를 지움)와 영수증 인식 실패(ML Kit, 같은 원인)를 고쳤다. `gradle.properties` 의 `android.r8.strictFullModeForKeepRules=false`. 디버그 빌드에서는 안 보이니 출시 전에는 반드시 `env.sh dev build apk --release` 로 시험한다.
- 남음: 안드로이드에서 Google 로그인 시험(사용자가 직접 로그인).
- 12-24 12:20: 운영 AAB 1.0.2(3) 완성(업로드 키 서명, targetSdk 36, AD_ID 권한 없음, 16KB 정렬 확인). 저장소에는 안 올린다. 다음: Play Console 앱 만들기(사용자 승인 뒤).
