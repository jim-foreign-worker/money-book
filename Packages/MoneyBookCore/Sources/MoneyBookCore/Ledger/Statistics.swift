import Foundation

/// 환율이 없어 환산하지 못한 경우.
public struct MissingRate: Hashable, Sendable, Comparable {
    public let currency: CurrencyCode
    public let day: LocalDay

    public static func < (lhs: MissingRate, rhs: MissingRate) -> Bool {
        (lhs.day, lhs.currency) < (rhs.day, rhs.currency)
    }
}

public struct CategoryTotal: Hashable, Sendable, Identifiable {
    public var id: String { "\(kind.rawValue)|\(name)" }
    public let kind: TransactionKind
    public let name: String
    public let amount: Decimal
    /// 같은 구분(수입/지출) 합계 대비 비율, 0...1.
    public let share: Double
}

public struct PeriodSummary: Sendable {
    public let baseCurrency: CurrencyCode
    public let income: Decimal
    public let expense: Decimal
    public var net: Decimal { income - expense }
    public let categories: [CategoryTotal]
    /// 환산하지 못해 합계에서 빠진 거래.
    public let missingRates: [MissingRate]
    public let transactionCount: Int
}

public struct MonthTrend: Hashable, Sendable, Identifiable {
    public var id: YearMonth { month }
    public let month: YearMonth
    public let income: Decimal
    public let expense: Decimal
}

/// 기준 통화 통계. 각 거래는 '거래일의 환율'로 환산한다(F25).
/// 이체는 자산 간 이동이므로 수입·지출 통계에서 뺀다.
public struct StatisticsCalculator: Sendable {
    public var baseCurrency: CurrencyCode
    public var rates: ExchangeRateTable

    public init(baseCurrency: CurrencyCode, rates: ExchangeRateTable) {
        self.baseCurrency = baseCurrency
        self.rates = rates
    }

    public func convert(_ record: TransactionRecord) -> ConvertedAmount? {
        rates.convert(Money(record.amount, record.currency), to: baseCurrency, on: record.day)
    }

    public func summarize(_ records: some Sequence<TransactionRecord>, in range: ClosedRange<LocalDay>) -> PeriodSummary {
        var income: Decimal = 0
        var expense: Decimal = 0
        var byCategory: [String: (kind: TransactionKind, name: String, amount: Decimal)] = [:]
        var missing: Set<MissingRate> = []
        var count = 0

        for record in records where range.contains(record.day) && record.kind != .transfer {
            count += 1
            guard let converted = convert(record) else {
                missing.insert(MissingRate(currency: record.currency, day: record.day))
                continue
            }
            let value = converted.converted.amount
            if record.kind == .income { income += value } else { expense += value }

            let name = record.categoryName.flatMap { $0.isEmpty ? nil : $0 } ?? "미분류"
            let key = "\(record.kind.rawValue)|\(name)"
            byCategory[key, default: (record.kind, name, 0)].amount += value
        }

        let categories = byCategory.values.map { entry in
            let total = entry.kind == .income ? income : expense
            let share = total == 0 ? 0 : NSDecimalNumber(decimal: entry.amount / total).doubleValue
            return CategoryTotal(kind: entry.kind, name: entry.name, amount: entry.amount, share: share)
        }
        .sorted { ($0.kind.rawValue, $1.amount) < ($1.kind.rawValue, $0.amount) }

        return PeriodSummary(baseCurrency: baseCurrency, income: income, expense: expense,
                             categories: categories, missingRates: missing.sorted(), transactionCount: count)
    }

    public func trend(_ records: [TransactionRecord], months: [YearMonth]) -> [MonthTrend] {
        months.map { month in
            let summary = summarize(records, in: month.days)
            return MonthTrend(month: month, income: summary.income, expense: summary.expense)
        }
    }
}

public struct NetWorth: Sendable {
    public let baseCurrency: CurrencyCode
    public let total: Decimal
    /// 오늘 환율이 없어 합계에서 빠진 통화.
    public let missingCurrencies: [CurrencyCode]
}

/// 계좌 잔액. 잔액은 계좌 통화로 계산하고, 총자산은 '오늘 환율'로 환산한다.
public enum BalanceCalculator {
    public static func balances(
        accounts: [AccountRecord], transactions: some Sequence<TransactionRecord>, through day: LocalDay? = nil
    ) -> [UUID: Decimal] {
        var result = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.openingBalance) })
        for record in transactions {
            if let day, record.day > day { continue }
            switch record.kind {
            case .income:
                result[record.accountID, default: 0] += record.amount
            case .expense:
                result[record.accountID, default: 0] -= record.amount
            case .transfer:
                result[record.accountID, default: 0] -= record.amount
                if let counter = record.counterAccountID {
                    result[counter, default: 0] += record.incomingAmount ?? record.amount
                }
            }
        }
        return result
    }

    public static func netWorth(
        balances: [UUID: Decimal], accounts: [AccountRecord], baseCurrency: CurrencyCode,
        rates: ExchangeRateTable, on day: LocalDay
    ) -> NetWorth {
        var total: Decimal = 0
        var missing: Set<CurrencyCode> = []
        for account in accounts {
            let balance = balances[account.id] ?? account.openingBalance
            if let converted = rates.convert(Money(balance, account.currency), to: baseCurrency, on: day) {
                total += converted.converted.amount
            } else {
                missing.insert(account.currency)
            }
        }
        return NetWorth(baseCurrency: baseCurrency, total: total, missingCurrencies: missing.sorted())
    }
}
