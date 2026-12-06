# 머니북 (money-book)

iPhone·iPad·Mac 가계부. 편한가계부와 나의 예산북을 벤치마킹했고, 서버 없이 iCloud로 동기화합니다.

**핵심 요구사항**

- Mac 앱 (SwiftUI 멀티플랫폼 앱 하나로 iOS·iPadOS·macOS 지원)
- iCloud 동기화 (SwiftData + CloudKit 개인 DB)
- 다중 통화. 자산마다 통화가 따로 있고, 환율은 매일 자동으로 반영
- 통계는 기준 통화 하나로 보여 주되, 각 거래는 **그 거래가 일어난 날의 환율**로 환산
- 엑셀(.xlsx)·CSV 업로드와 다운로드

## 구조

```
App/                       SwiftUI 앱 (iOS 18+, macOS 15+)
  Models/Models.swift      SwiftData 모델 (CloudKit 제약 준수)
  Services/                저장소·환율 동기화·엑셀 연결
  Views/                   거래 · 자산 · 통계 · 환율 · 엑셀 · 설정
Packages/MoneyBookCore/    UI·저장소와 무관한 핵심 로직 (단위 테스트 대상)
  Foundation/              LocalDay(거래일), CurrencyCode, Money, DecimalText
  Rates/                   ExchangeRateTable(날짜별 환율·교차·수동), 환율 출처(Frankfurter)
  Ledger/                  거래 값, 통계, 잔액·총자산
  Spreadsheet/             CSV, XLSX 읽기·쓰기(zip 직접 구현), 업로드 검증, 다운로드
Config/                    entitlements (Info.plist는 xcodegen이 만든다)
project.yml                xcodegen 설정
```

## 시작하기

```bash
brew install xcodegen
```

```bash
xcodegen generate && open MoneyBook.xcodeproj
```

```bash
cd Packages/MoneyBookCore && swift test
```

iCloud 동기화를 켜려면 아래 세 가지를 같은 값으로 맞춥니다.

1. `project.yml`의 `PRODUCT_BUNDLE_IDENTIFIER`와 `DEVELOPMENT_TEAM`
2. `Config/*.entitlements`의 iCloud 컨테이너
3. `App/Services/AppStore.swift`의 `cloudKitContainerID`

서명 없이 빌드하면(iCloud 권한 없음) 기기 안에만 저장합니다. 환경 변수 `MONEYBOOK_LOCAL_ONLY=1`을 주면 서명된 빌드에서도 로컬에만 저장합니다.

## 설계 결정

| 주제 | 결정 | 이유 |
|---|---|---|
| 금액 | `Decimal`로 계산, 문자열로 저장 | Double 오차 방지, CloudKit 호환 |
| 거래일 | `LocalDay`(입력 기기 시간대 기준 날짜)를 일수(Int)로 저장 | 다른 시간대에서 열어도 거래일과 적용 환율이 바뀌지 않음 |
| 거래 통화 | 출금 계좌의 통화. 계좌 통화는 거래가 생기면 잠김 | 자산별 통화 요구사항 |
| 환산 금액 | 저장하지 않고 매번 계산 | 환율을 고치거나 기준 통화를 바꿔도 통계가 맞음 |
| 적용 환율 | 거래일 이전 가장 최근 고시일(최대 14일 전까지) | 주말·공휴일은 직전 영업일 |
| 환율 우선순위 | 고시일이 최근인 것 → 수동 입력 → 직접 환율 → 역환율 → EUR·USD 교차 | 기획서 F24 |
| 이체 | 출금액과 입금액(통화가 다를 때)을 함께 저장, 통계에서는 제외 | 환전도 이체로 기록 |
| 총자산 | 오늘 환율로 환산 | 통계(거래일 환율)와 구분 |
| 반올림 | 표시할 때만 (KRW·VND·JPY 0자리, USD 2자리) | 누적 오차 방지 |
| 환율 출처 | Frankfurter(ECB 고시), 키 없음 | 서버 없는 앱, 비밀 키를 앱에 넣지 않음 |
| 엑셀 | 의존성 없이 직접 구현(zip 읽기 deflate 지원, 쓰기 비압축) | 공개 저장소·외부 패키지 최소화 |
| 업로드 | 머리글 행 자동 감지 → 열 매핑(수정 가능, 머리글별로 기억) → 미리보기 → 오류 행 제외 → 중복 경고 → 업로드 단위 되돌리기 | 기획서 F23 |
| 다운로드 | 앞 12열은 업로드 템플릿과 동일, 뒤에 환산 열 4개 | 내려받은 파일을 그대로 다시 올릴 수 있음 |
| 은행 내역 | 출금·입금 열이 나뉘어 있으면 출금 = 지출, 입금 = 수입으로 합침(구분 열이 있으면 구분 우선, 한 행에 둘 다 있으면 오류) | 국내 은행 엑셀 형식 |

## 알려진 한계 (초안)

- **ECB가 고시하지 않는 통화**(VND 등)는 환율 화면에서 직접 입력해야 합니다. 다른 출처를 붙이려면 `ExchangeRateProvider`를 구현하면 됩니다(기획서 오픈 이슈).
- 새 기기를 처음 켰을 때 iCloud 데이터가 내려오기 전에 기본 분류·현금 계좌를 만들 수 있습니다. 가계부(Ledger) 중복만 정리하고, 분류·계좌 중복 정리는 아직 없습니다.
- 업로드 열 매핑은 기기 설정에만 기억하고 iCloud로 동기화하지 않습니다. 엑셀 수식 셀은 저장된 결과값만 읽습니다.
- 예산(Budget)은 모델만 있고 화면은 2단계입니다. 반복 거래, 자동 분류 규칙, 첨부, 가족 공유도 2단계 이후입니다.
- 거래 목록과 통계는 전체 거래를 메모리에서 거릅니다. 거래가 많아지면 기간 조건 쿼리로 바꿔야 합니다.
