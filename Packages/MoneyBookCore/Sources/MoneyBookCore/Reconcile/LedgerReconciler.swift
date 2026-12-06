import Foundation

/// 가계부 쪽 한 건(대사 대상 계좌의 지출).
public struct LedgerEntry: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var day: LocalDay
    public var amount: Decimal
    public var content: String

    public init(id: UUID = UUID(), day: LocalDay, amount: Decimal, content: String) {
        self.id = id
        self.day = day
        self.amount = amount
        self.content = content
    }
}

public struct LedgerMatch: Hashable, Sendable {
    public enum Method: Hashable, Sendable {
        case oneToOne
        /// 영수증 1장을 가계부에 품목별로 나눠 적은 경우.
        case subsetSum
    }

    public var bank: StatementRow
    public var entries: [LedgerEntry]
    public var method: Method
}

public struct BankOnly: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// 가맹점이 교통·식대 사전에 있음 → 아직 청구 안 한 회사 경비일 수 있음.
        case companyExpenseCandidate
        /// 개인 지출인데 가계부에 안 적음.
        case missingInLedger
    }

    public var row: StatementRow
    public var kind: Kind
    public var merchant: MerchantRule?
}

public struct LedgerOnly: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// 명세서 기간 밖(정상) → 다음 명세서에서 잡힌다.
        case outOfRange
        /// 오기입 의심 → 비슷한 은행 거래를 같이 보여 준다.
        case suspicious
    }

    public var entry: LedgerEntry
    public var kind: Kind
    public var similarBank: [StatementRow]
}

public struct LedgerReconciliation: Sendable {
    public var matches: [LedgerMatch]
    public var bankOnly: [BankOnly]
    public var ledgerOnly: [LedgerOnly]
}

/// 상계 후 남은 은행 출금(=실제 개인 지출)을 가계부 지출과 대조한다.
/// 1단계 1:1(금액 같고 ±1일) → 2단계 합산(±1일 안의 가계부 항목 중 합이 정확히 같은 부분집합) → 3단계 분류.
public enum LedgerReconciler {
    public static func reconcile(expenses: [StatementRow], ledger: [LedgerEntry], minorUnits: Int,
                                 merchants: [MerchantRule] = MerchantRule.defaults,
                                 dayTolerance: Int = 1) -> LedgerReconciliation {
        // 날짜 오름차순으로 돌아야 앞선 기록이 뒤의 거래를 선점하지 않는다.
        let bankRows = expenses.filter { $0.withdrawal > 0 }.sorted { ($0.day, $0.id) < ($1.day, $1.id) }
        var free = ledger.sorted { ($0.day, $0.content) < ($1.day, $1.content) }
        var matches: [LedgerMatch] = []
        var unmatchedBank: [StatementRow] = []

        func near(_ entry: LedgerEntry, _ row: StatementRow) -> Bool {
            abs(entry.day.dayNumber - row.day.dayNumber) <= dayTolerance
        }

        for row in bankRows {
            let candidates = free.enumerated().filter { $0.element.amount == row.withdrawal && near($0.element, row) }
            if let best = candidates.min(by: { abs($0.element.day.dayNumber - row.day.dayNumber) < abs($1.element.day.dayNumber - row.day.dayNumber) }) {
                matches.append(LedgerMatch(bank: row, entries: [best.element], method: .oneToOne))
                free.remove(at: best.offset)
            } else {
                unmatchedBank.append(row)
            }
        }

        var stillBank: [StatementRow] = []
        for row in unmatchedBank {
            let pool = free.filter { near($0, row) }
            if pool.count >= 2, let subset = subsetSum(pool, target: row.withdrawal, minorUnits: minorUnits) {
                matches.append(LedgerMatch(bank: row, entries: subset, method: .subsetSum))
                let ids = Set(subset.map(\.id))
                free.removeAll { ids.contains($0.id) }
            } else {
                stillBank.append(row)
            }
        }

        let bankOnly = stillBank.map { row -> BankOnly in
            let rule = MerchantRule.match(row, in: merchants)
            return BankOnly(row: row, kind: rule?.isCompanyExpenseCandidate == true ? .companyExpenseCandidate : .missingInLedger,
                            merchant: rule)
        }
        let range = bankRows.isEmpty ? nil : bankRows.map(\.day).min()!...bankRows.map(\.day).max()!
        let ledgerOnly = free.map { entry -> LedgerOnly in
            if let range, !range.contains(entry.day) {
                return LedgerOnly(entry: entry, kind: .outOfRange, similarBank: [])
            }
            let similar = bankRows.filter { abs($0.day.dayNumber - entry.day.dayNumber) <= dayTolerance }
                .sorted { abs($0.withdrawal - entry.amount) < abs($1.withdrawal - entry.amount) }
            return LedgerOnly(entry: entry, kind: .suspicious, similarBank: Array(similar.prefix(2)))
        }
        return LedgerReconciliation(matches: matches, bankOnly: bankOnly, ledgerOnly: ledgerOnly)
    }

    /// 금액 DP: 도달 가능한 합 → 마지막에 더한 항목. 조합 전수조사가 아니라 개수 제한 없이 끝난다.
    static func subsetSum(_ items: [LedgerEntry], target: Decimal, minorUnits: Int) -> [LedgerEntry]? {
        func units(_ value: Decimal) -> Int? {
            let scaled = (value * pow(10, minorUnits)).rounded(scale: 0)
            return Int(exactly: NSDecimalNumber(decimal: scaled).int64Value)
        }
        guard let goal = units(target), goal > 0 else { return nil }
        let values = items.map { units($0.amount) ?? 0 }
        var parent: [Int: (previous: Int, item: Int)] = [0: (-1, -1)]
        for (index, value) in values.enumerated() where value > 0 && value <= goal {
            for sum in parent.keys.sorted(by: >) {
                let next = sum + value
                if next <= goal && parent[next] == nil { parent[next] = (sum, index) }
            }
            if parent[goal] != nil { break }
        }
        guard parent[goal] != nil else { return nil }
        var result: [LedgerEntry] = []
        var cursor = goal
        while cursor != 0, let step = parent[cursor] {
            result.append(items[step.item])
            cursor = step.previous
        }
        return result.sorted { $0.amount > $1.amount }
    }
}
