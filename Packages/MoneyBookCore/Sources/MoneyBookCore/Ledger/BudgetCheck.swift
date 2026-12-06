import Foundation

/// 예산 대비 사용 상태. 예산이 없으면(nil·0) 판정하지 않는다.
public struct BudgetCheck: Equatable, Sendable {
    public enum Level: Equatable, Sendable {
        case ok
        /// 80% 이상.
        case near
        /// 예산 초과.
        case over
    }

    public let budget: Decimal
    public let spent: Decimal
    public var remaining: Decimal { budget - spent }
    public var ratio: Double { budget > 0 ? NSDecimalNumber(decimal: spent / budget).doubleValue : 0 }

    public var level: Level {
        if spent > budget { return .over }
        if ratio >= Self.nearThreshold { return .near }
        return .ok
    }

    public static let nearThreshold = 0.8

    public init(budget: Decimal, spent: Decimal) {
        self.budget = budget
        self.spent = spent
    }

    /// 예산이 정해져 있을 때만 값이 있다.
    public static func make(budget: Decimal?, spent: Decimal) -> BudgetCheck? {
        guard let budget, budget > 0 else { return nil }
        return BudgetCheck(budget: budget, spent: spent)
    }

    /// 새 지출을 더하면 예산을 처음으로 넘는지(이미 넘었으면 계속 넘는 중).
    /// 예산이 없으면 nil → 경고하지 않는다.
    public static func afterAdding(_ amount: Decimal, budget: Decimal?, spentBefore: Decimal) -> BudgetCheck? {
        make(budget: budget, spent: spentBefore + amount)
    }
}
