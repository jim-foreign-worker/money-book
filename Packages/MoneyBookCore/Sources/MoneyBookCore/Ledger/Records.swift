import Foundation

public enum TransactionKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case income
    case expense
    case transfer

    public var id: String { rawValue }

    /// 화면·엑셀에 쓰는 이름.
    public var title: String {
        switch self {
        case .income: "수입"
        case .expense: "지출"
        case .transfer: "이체"
        }
    }

    /// 엑셀의 '구분' 셀을 해석한다.
    public init?(cell: String) {
        let key = cell.trimmingCharacters(in: .whitespaces).lowercased()
        switch key {
        case "수입", "입금", "income", "in": self = .income
        case "지출", "출금", "소비", "expense", "out": self = .expense
        case "이체", "계좌이체", "transfer": self = .transfer
        default: return nil
        }
    }
}

/// 저장소와 무관한 거래 값. 통계·내보내기 계산에 쓴다.
///
/// 금액은 출금 계좌의 통화로 저장한다. 환산 금액은 저장하지 않고 그때그때 계산한다
/// (나중에 환율을 고치거나 기준 통화를 바꿔도 통계가 맞게 하려고).
public struct TransactionRecord: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var day: LocalDay
    public var kind: TransactionKind
    /// 항상 양수.
    public var amount: Decimal
    public var currency: CurrencyCode
    public var accountID: UUID
    /// 이체의 입금 계좌.
    public var counterAccountID: UUID?
    /// 통화가 다른 계좌로 이체할 때 실제로 들어온 금액(입금 계좌 통화).
    public var incomingAmount: Decimal?
    public var categoryName: String?
    public var subcategoryName: String?
    public var content: String

    public init(
        id: UUID = UUID(), day: LocalDay, kind: TransactionKind, amount: Decimal, currency: CurrencyCode,
        accountID: UUID, counterAccountID: UUID? = nil, incomingAmount: Decimal? = nil,
        categoryName: String? = nil, subcategoryName: String? = nil, content: String = ""
    ) {
        self.id = id
        self.day = day
        self.kind = kind
        self.amount = amount
        self.currency = currency
        self.accountID = accountID
        self.counterAccountID = counterAccountID
        self.incomingAmount = incomingAmount
        self.categoryName = categoryName
        self.subcategoryName = subcategoryName
        self.content = content
    }
}

public struct AccountRecord: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var currency: CurrencyCode
    public var openingBalance: Decimal

    public init(id: UUID = UUID(), name: String, currency: CurrencyCode, openingBalance: Decimal = 0) {
        self.id = id
        self.name = name
        self.currency = currency
        self.openingBalance = openingBalance
    }
}
