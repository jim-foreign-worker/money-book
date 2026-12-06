import Foundation
import MoneyBookCore
import SwiftData

// CloudKit 동기화 제약(기획서 '기술 스택'):
// - 모든 속성은 기본값이 있거나 옵셔널
// - 관계는 모두 옵셔널, 역관계 필수
// - unique 제약 금지 → 기기 두 대에서 동시에 만든 중복은 앱이 정리한다
// 금액·환율은 Decimal 문자열로 저장한다(Double 오차 방지, CloudKit 호환).
// 날짜는 1970-01-01부터의 일수(dayNumber)로 저장해 시간대가 바뀌어도 거래일이 변하지 않게 한다.

/// 가계부 설정(기준 통화). MVP는 가계부 하나. 여러 가계부·가족 공유는 2단계.
@Model
final class Ledger {
    var id: UUID = UUID()
    var name: String = "내 가계부"
    var baseCurrencyCode: String = "KRW"
    var createdAt: Date = Date()

    init(name: String = "내 가계부", baseCurrency: CurrencyCode) {
        self.name = name
        self.baseCurrencyCode = baseCurrency.rawValue
    }

    var baseCurrency: CurrencyCode {
        get { CurrencyCode(baseCurrencyCode) ?? .krw }
        set { baseCurrencyCode = newValue.rawValue }
    }
}

@Model
final class AccountGroup {
    var id: UUID = UUID()
    var name: String = ""
    var sortOrder: Int = 0
    @Relationship(deleteRule: .nullify, inverse: \Account.group)
    var accounts: [Account]? = []

    init(name: String, sortOrder: Int = 0) {
        self.name = name
        self.sortOrder = sortOrder
    }
}

/// 자산(계좌·카드·현금). 통화는 거래가 생긴 뒤에는 바꿀 수 없다.
@Model
final class Account {
    var id: UUID = UUID()
    var name: String = ""
    var currencyCode: String = "KRW"
    var openingBalanceText: String = "0"
    var sortOrder: Int = 0
    var isHidden: Bool = false
    /// AccountKind 원시값. 자산 화면 묶음·요약의 '지출(카드)' 구분에 쓴다.
    var kindRaw: String = AccountKind.bank.rawValue
    var createdAt: Date = Date()
    var group: AccountGroup?
    @Relationship(deleteRule: .nullify, inverse: \TransactionItem.account)
    var transactions: [TransactionItem]? = []
    @Relationship(deleteRule: .nullify, inverse: \TransactionItem.counterAccount)
    var incomingTransfers: [TransactionItem]? = []
    @Relationship(deleteRule: .nullify, inverse: \RecurringRule.account)
    var recurringRules: [RecurringRule]? = []

    init(name: String, currency: CurrencyCode, openingBalance: Decimal = 0, sortOrder: Int = 0) {
        self.name = name
        self.currencyCode = currency.rawValue
        self.openingBalanceText = DecimalText.encode(openingBalance)
        self.sortOrder = sortOrder
    }

    var currency: CurrencyCode {
        get { CurrencyCode(currencyCode) ?? .krw }
        set { currencyCode = newValue.rawValue }
    }

    var openingBalance: Decimal {
        get { DecimalText.decode(openingBalanceText) ?? 0 }
        set { openingBalanceText = DecimalText.encode(newValue) }
    }

    var hasTransactions: Bool { !(transactions ?? []).isEmpty || !(incomingTransfers ?? []).isEmpty }

    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw) ?? .bank }
        set { kindRaw = newValue.rawValue }
    }

    var record: AccountRecord {
        AccountRecord(id: id, name: name, currency: currency, openingBalance: openingBalance)
    }
}

/// 계좌 종류. 대출·신용카드는 부채라서 잔액이 보통 마이너스다.
enum AccountKind: String, CaseIterable, Identifiable, Codable {
    case cash, bank, checkCard, creditCard, savings, investment, insurance, loan, realEstate, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cash: String(localized: "현금")
        case .bank: String(localized: "은행")
        case .checkCard: String(localized: "체크카드")
        case .creditCard: String(localized: "신용카드")
        case .savings: String(localized: "저축·적금")
        case .investment: String(localized: "투자")
        case .insurance: String(localized: "보험")
        case .loan: String(localized: "대출")
        case .realEstate: String(localized: "부동산")
        case .other: String(localized: "기타")
        }
    }

    var systemImage: String {
        switch self {
        case .cash: "banknote"
        case .bank: "building.columns"
        case .checkCard: "creditcard"
        case .creditCard: "creditcard.fill"
        case .savings: "dollarsign.bank.building"
        case .investment: "chart.line.uptrend.xyaxis"
        case .insurance: "shield.lefthalf.filled"
        case .loan: "arrow.down.left.circle"
        case .realEstate: "house"
        case .other: "square.grid.2x2"
        }
    }

    var isLiability: Bool { self == .loan || self == .creditCard }

    /// 요약 화면의 지출 묶음: 현금·은행 / 카드 / 체크카드.
    var spendingGroup: String {
        switch self {
        case .creditCard: String(localized: "지출 (카드)")
        case .checkCard: String(localized: "지출 (체크카드)")
        default: String(localized: "지출 (현금, 은행)")
        }
    }
}

/// 분류. parent가 없으면 대분류, 있으면 소분류.
@Model
final class CategoryItem {
    var id: UUID = UUID()
    var name: String = ""
    var kindRaw: String = TransactionKind.expense.rawValue
    var sortOrder: Int = 0
    var parent: CategoryItem?
    @Relationship(deleteRule: .cascade, inverse: \CategoryItem.parent)
    var children: [CategoryItem]? = []
    @Relationship(deleteRule: .nullify, inverse: \TransactionItem.category)
    var transactions: [TransactionItem]? = []
    @Relationship(deleteRule: .cascade, inverse: \Budget.category)
    var budgets: [Budget]? = []
    @Relationship(deleteRule: .nullify, inverse: \RecurringRule.category)
    var recurringRules: [RecurringRule]? = []

    init(name: String, kind: TransactionKind, parent: CategoryItem? = nil, sortOrder: Int = 0) {
        self.name = name
        self.kindRaw = kind.rawValue
        self.parent = parent
        self.sortOrder = sortOrder
    }

    var kind: TransactionKind { TransactionKind(rawValue: kindRaw) ?? .expense }
    var topLevel: CategoryItem { parent ?? self }
}

/// 거래. 금액은 출금 계좌 통화로 저장하고 환산 금액은 저장하지 않는다.
/// (SwiftUI의 Transaction과 이름이 겹치지 않게 TransactionItem으로 했다.)
@Model
final class TransactionItem {
    var id: UUID = UUID()
    var dayNumber: Int = 0
    var kindRaw: String = TransactionKind.expense.rawValue
    var amountText: String = "0"
    /// 통화가 다른 계좌로 이체할 때 입금 계좌에 들어온 금액.
    var incomingAmountText: String?
    var content: String = ""
    var memo: String = ""
    /// 쉼표로 구분한 태그.
    var tagsText: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var account: Account?
    var counterAccount: Account?
    var category: CategoryItem?
    var importBatch: ImportBatch?
    /// 고정 지출이 만든 거래면 "규칙ID:일수". 기기 두 대가 같은 날 거래를 만들었을 때 중복을 찾는 키.
    var recurringKey: String = ""
    /// 카드·은행 문자로 기록했으면 그 원문(나중에 iPhone·Mac에서 다시 확인).
    var sourceMessage: String = ""
    /// 단축어 자동화로 받은 승인 취소 문자. 비어 있지 않으면 '확인 대기' 상태이고,
    /// 사용자가 앱에서 확인해야 이 거래를 지운다(받은 문자만으로 실제 기록을 지우지 않는다).
    var pendingCancelMessage: String = ""
    @Relationship(deleteRule: .cascade, inverse: \Attachment.transaction)
    var attachments: [Attachment]? = []

    init(day: LocalDay, kind: TransactionKind, amount: Decimal, account: Account?) {
        self.dayNumber = day.dayNumber
        self.kindRaw = kind.rawValue
        self.amountText = DecimalText.encode(amount)
        self.account = account
    }

    var day: LocalDay {
        get { LocalDay(dayNumber: dayNumber) }
        set { dayNumber = newValue.dayNumber }
    }

    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var amount: Decimal {
        get { DecimalText.decode(amountText) ?? 0 }
        set { amountText = DecimalText.encode(newValue) }
    }

    var incomingAmount: Decimal? {
        get { DecimalText.decode(incomingAmountText) }
        set { incomingAmountText = newValue.map(DecimalText.encode) }
    }

    var currency: CurrencyCode { account?.currency ?? .krw }

    var tags: [String] {
        get { tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        set { tagsText = newValue.joined(separator: ",") }
    }

    var record: TransactionRecord? {
        guard let account else { return nil }
        return TransactionRecord(
            id: id, day: day, kind: kind, amount: amount, currency: account.currency,
            accountID: account.id, counterAccountID: counterAccount?.id, incomingAmount: incomingAmount,
            categoryName: category?.topLevel.name, subcategoryName: category?.parent == nil ? nil : category?.name,
            content: content
        )
    }

    var fingerprint: String {
        ImportFingerprint.make(day: day, kind: kind, amount: amount, currency: currency,
                               account: account?.name ?? "", content: content)
    }
}

/// 거래에 붙인 사진(영수증, 음식 사진 등). iCloud에는 CKAsset으로 따로 올라간다(externalStorage).
@Model
final class Attachment {
    var id: UUID = UUID()
    /// 긴 변 2048px JPEG.
    @Attribute(.externalStorage) var imageData: Data?
    /// 목록용 긴 변 300px JPEG.
    @Attribute(.externalStorage) var thumbnailData: Data?
    var isReceipt: Bool = false
    var sortOrder: Int = 0
    var createdAt: Date = Date()
    var transaction: TransactionItem?

    init(imageData: Data?, thumbnailData: Data?, isReceipt: Bool = false, sortOrder: Int = 0) {
        self.imageData = imageData
        self.thumbnailData = thumbnailData
        self.isReceipt = isReceipt
        self.sortOrder = sortOrder
    }
}

/// 날짜별 환율. API 값과 수동 입력 값을 모두 저장한다(수동 입력은 기기 간 동기화가 필요하다).
@Model
final class ExchangeRateRecord {
    var dayNumber: Int = 0
    var baseCode: String = "EUR"
    var quoteCode: String = "USD"
    var rateText: String = "1"
    var isManual: Bool = false
    var source: String = ""
    var fetchedAt: Date = Date()

    init(rate: ExchangeRate, source: String) {
        self.dayNumber = rate.day.dayNumber
        self.baseCode = rate.base.rawValue
        self.quoteCode = rate.quote.rawValue
        self.rateText = DecimalText.encode(rate.rate)
        self.isManual = rate.source == .manual
        self.source = source
    }

    var rate: ExchangeRate? {
        guard let base = CurrencyCode(baseCode), let quote = CurrencyCode(quoteCode),
              let value = DecimalText.decode(rateText) else { return nil }
        return ExchangeRate(day: LocalDay(dayNumber: dayNumber), base: base, quote: quote, rate: value,
                            source: isManual ? .manual : .provider)
    }
}

/// 엑셀 업로드 한 번. 되돌리기(일괄 삭제) 단위.
@Model
final class ImportBatch {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var fileName: String = ""
    var rowCount: Int = 0
    @Relationship(deleteRule: .nullify, inverse: \TransactionItem.importBatch)
    var transactions: [TransactionItem]? = []

    init(fileName: String) {
        self.fileName = fileName
    }
}

/// 월 예산(기준 통화). category가 없으면 전체 예산.
/// yearMonthKey 0은 '매월' 기본값, yyyymm은 그달만 따로 정한 값(기본값보다 우선).
@Model
final class Budget {
    var id: UUID = UUID()
    /// 0 = 매월, yyyymm = 그달만
    var yearMonthKey: Int = 0
    var amountText: String = "0"
    var category: CategoryItem?

    init(month: YearMonth?, amount: Decimal, category: CategoryItem?) {
        self.yearMonthKey = month.map { $0.year * 100 + $0.month } ?? Budget.everyMonthKey
        self.amountText = DecimalText.encode(amount)
        self.category = category
    }

    static let everyMonthKey = 0

    var amount: Decimal {
        get { DecimalText.decode(amountText) ?? 0 }
        set { amountText = DecimalText.encode(newValue) }
    }
}

extension Array where Element == Budget {
    /// 그달 예산. 분류를 주면 그 분류 예산(그달 값 → 매월 값), nil이면 전체 = 분류별 예산의 합.
    /// 없거나 0이면 nil(예산 기능 꺼짐).
    func amount(for month: YearMonth, category: CategoryItem?) -> Decimal? {
        guard let category else {
            let ids = Set(compactMap { $0.category?.id })
            let total = ids.reduce(Decimal(0)) { sum, id in sum + (categoryAmount(month, id) ?? 0) }
            return total > 0 ? total : nil
        }
        return categoryAmount(month, category.id)
    }

    private func categoryAmount(_ month: YearMonth, _ id: UUID) -> Decimal? {
        let key = month.year * 100 + month.month
        let matching = filter { $0.category?.id == id }
        let value = (matching.first { $0.yearMonthKey == key } ?? matching.first { $0.yearMonthKey == Budget.everyMonthKey })?.amount
        guard let value, value > 0 else { return nil }
        return value
    }
}

/// 고정 지출·수입(매월 n일). 그날이 되면 거래를 자동으로 만든다.
@Model
final class RecurringRule {
    var id: UUID = UUID()
    var content: String = ""
    var kindRaw: String = TransactionKind.expense.rawValue
    var amountText: String = "0"
    var dayOfMonth: Int = 1
    var startDayNumber: Int = 0
    var endDayNumber: Int?
    /// 마지막으로 거래를 만든 날. 0이면 아직 없음.
    var lastGeneratedDayNumber: Int = 0
    var isActive: Bool = true
    var memo: String = ""
    var createdAt: Date = Date()
    var account: Account?
    var category: CategoryItem?

    init(content: String, kind: TransactionKind, amount: Decimal, dayOfMonth: Int, start: LocalDay, account: Account?) {
        self.content = content
        self.kindRaw = kind.rawValue
        self.amountText = DecimalText.encode(amount)
        self.dayOfMonth = dayOfMonth
        self.startDayNumber = start.dayNumber
        self.account = account
    }

    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var amount: Decimal {
        get { DecimalText.decode(amountText) ?? 0 }
        set { amountText = DecimalText.encode(newValue) }
    }

    var schedule: MonthlySchedule {
        MonthlySchedule(dayOfMonth: dayOfMonth, start: LocalDay(dayNumber: startDayNumber),
                        end: endDayNumber.map(LocalDay.init(dayNumber:)))
    }

    var lastGenerated: LocalDay? { lastGeneratedDayNumber == 0 ? nil : LocalDay(dayNumber: lastGeneratedDayNumber) }

    func key(for day: LocalDay) -> String { "\(id.uuidString):\(day.dayNumber)" }
}

enum MoneyBookSchema {
    static let models: [any PersistentModel.Type] = [
        Ledger.self, AccountGroup.self, Account.self, CategoryItem.self, TransactionItem.self,
        ExchangeRateRecord.self, ImportBatch.self, Budget.self, RecurringRule.self, Attachment.self,
    ]
}
