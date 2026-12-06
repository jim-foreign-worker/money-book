import Foundation
import Testing
@testable import MoneyBookCore

@Suite struct BudgetCheckTests {
    @Test func noBudgetMeansNoCheck() {
        #expect(BudgetCheck.make(budget: nil, spent: 1_000_000) == nil)
        #expect(BudgetCheck.make(budget: 0, spent: 1_000_000) == nil)
        #expect(BudgetCheck.afterAdding(50_000, budget: nil, spentBefore: 0) == nil)
    }

    @Test func levels() {
        #expect(BudgetCheck(budget: 1_000_000, spent: 500_000).level == .ok)
        #expect(BudgetCheck(budget: 1_000_000, spent: 800_000).level == .near)
        #expect(BudgetCheck(budget: 1_000_000, spent: 1_000_000).level == .near)
        #expect(BudgetCheck(budget: 1_000_000, spent: 1_000_001).level == .over)
    }

    @Test func addingCrossesBudget() throws {
        let check = try #require(BudgetCheck.afterAdding(60_000, budget: 1_000_000, spentBefore: 950_000))
        #expect(check.level == .over)
        #expect(check.remaining == -10_000)
    }
}
