import Foundation
import Testing
@testable import MoneyBookCore

private func day(_ iso: String) -> LocalDay { LocalDay(iso: iso)! }
private func dec(_ s: String) -> Decimal { Decimal(string: s)! }

@Suite struct StatisticsTests {
    let krwAccount = AccountRecord(name: "월급통장", currency: .krw, openingBalance: 1_000_000)
    let usdAccount = AccountRecord(name: "달러 통장", currency: .usd, openingBalance: 100)

    /// USD→KRW 직접 환율: 1월 2일 1300, 1월 3일 1350.
    var rates: ExchangeRateTable {
        ExchangeRateTable(rates: [
            ExchangeRate(day: day("2024-01-02"), base: .usd, quote: .krw, rate: 1300),
            ExchangeRate(day: day("2024-01-03"), base: .usd, quote: .krw, rate: 1350),
        ])
    }

    var records: [TransactionRecord] {
        [
            TransactionRecord(day: day("2024-01-02"), kind: .expense, amount: 10, currency: .usd,
                              accountID: usdAccount.id, categoryName: "식비"),
            TransactionRecord(day: day("2024-01-03"), kind: .expense, amount: 10, currency: .usd,
                              accountID: usdAccount.id, categoryName: "식비"),
            TransactionRecord(day: day("2024-01-03"), kind: .expense, amount: 5_000, currency: .krw,
                              accountID: krwAccount.id, categoryName: "교통"),
            TransactionRecord(day: day("2024-01-04"), kind: .income, amount: 3_000_000, currency: .krw,
                              accountID: krwAccount.id, categoryName: "급여"),
            // 이체는 통계에서 빠진다.
            TransactionRecord(day: day("2024-01-04"), kind: .transfer, amount: 135_000, currency: .krw,
                              accountID: krwAccount.id, counterAccountID: usdAccount.id, incomingAmount: 100),
        ]
    }

    @Test func eachTransactionUsesItsOwnDayRate() {
        let summary = StatisticsCalculator(baseCurrency: .krw, rates: rates)
            .summarize(records, in: YearMonth(year: 2024, month: 1).days)
        // 10 USD × 1300 + 10 USD × 1350 + 5,000 = 31,500
        #expect(summary.expense == 31_500)
        #expect(summary.income == 3_000_000)
        #expect(summary.net == 2_968_500)
        #expect(summary.missingRates.isEmpty)
        #expect(summary.transactionCount == 4)
    }

    @Test func categoryBreakdown() {
        let summary = StatisticsCalculator(baseCurrency: .krw, rates: rates)
            .summarize(records, in: YearMonth(year: 2024, month: 1).days)
        let food = summary.categories.first { $0.name == "식비" }!
        #expect(food.amount == 26_500)
        #expect(abs(food.share - 26_500.0 / 31_500.0) < 0.000_001)
        #expect(summary.categories.first?.name == "식비")  // 지출 큰 순
    }

    @Test func otherBaseCurrency() {
        let summary = StatisticsCalculator(baseCurrency: .usd, rates: rates)
            .summarize(records, in: day("2024-01-03")...day("2024-01-03"))
        // 10 USD + 5,000 KRW / 1350
        #expect(summary.expense.rounded(scale: 20) == (10 + 5_000 / dec("1350")).rounded(scale: 20))
    }

    @Test func missingRateIsReportedNotGuessed() {
        let summary = StatisticsCalculator(baseCurrency: .krw, rates: ExchangeRateTable())
            .summarize(records, in: YearMonth(year: 2024, month: 1).days)
        #expect(summary.expense == 5_000)
        #expect(summary.missingRates == [
            MissingRate(currency: .usd, day: day("2024-01-02")),
            MissingRate(currency: .usd, day: day("2024-01-03")),
        ])
    }

    @Test func trend() {
        let trend = StatisticsCalculator(baseCurrency: .krw, rates: rates)
            .trend(records, months: [YearMonth(year: 2023, month: 12), YearMonth(year: 2024, month: 1)])
        #expect(trend.map(\.expense) == [0, 31_500])
    }

    @Test func balancesInAccountCurrency() {
        let balances = BalanceCalculator.balances(accounts: [krwAccount, usdAccount], transactions: records)
        #expect(balances[krwAccount.id] == Decimal(1_000_000 - 5_000 + 3_000_000 - 135_000))
        #expect(balances[usdAccount.id] == Decimal(100 - 20 + 100))
    }

    @Test func netWorthUsesTodayRate() {
        let accounts = [krwAccount, usdAccount]
        let balances = BalanceCalculator.balances(accounts: accounts, transactions: records)
        let worth = BalanceCalculator.netWorth(balances: balances, accounts: accounts, baseCurrency: .krw,
                                               rates: rates, on: day("2024-01-05"))
        #expect(worth.total == Decimal(3_860_000 + 180 * 1350))
        #expect(worth.missingCurrencies.isEmpty)
    }
}
