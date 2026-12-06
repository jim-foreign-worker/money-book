import Foundation
import MoneyBookCore
import SwiftData

/// 지출을 저장하기 전에 예산을 넘는지 본다. 예산을 정하지 않았으면 아무 경고도 내지 않는다.
@MainActor
enum BudgetService {
    struct Warning: Identifiable {
        let id = UUID()
        /// "전체 예산" 또는 분류 이름.
        let scope: String
        let check: BudgetCheck
        let currency: CurrencyCode
    }

    /// 새(또는 수정한) 지출 한 건을 더했을 때 넘는 예산들.
    static func overruns(amount: Decimal, currency: CurrencyCode, day: LocalDay, category: CategoryItem?,
                         excluding: UUID?, context: ModelContext) -> [Warning] {
        let budgets = (try? context.fetch(FetchDescriptor<Budget>())) ?? []
        guard budgets.contains(where: { $0.amount > 0 }) else { return [] }
        let ledgers = (try? context.fetch(FetchDescriptor<Ledger>())) ?? []
        let rates = ((try? context.fetch(FetchDescriptor<ExchangeRateRecord>())) ?? []).table
        let base = ledgers.baseCurrency
        let month = day.yearMonth
        let calculator = StatisticsCalculator(baseCurrency: base, rates: rates)
        // amount 0: 이미 저장한 거래만으로 넘었는지 확인(모아서 붙여넣기 뒤).
        let converted = amount == 0 ? 0 : rates.convert(Money(amount, currency), to: base, on: day)?.converted.amount
        guard let added = converted else { return [] }

        let first = month.firstDay.dayNumber, last = month.lastDay.dayNumber
        let items = (try? context.fetch(FetchDescriptor<TransactionItem>(
            predicate: #Predicate { $0.dayNumber >= first && $0.dayNumber <= last }))) ?? []
        let others = items.filter { $0.id != excluding && $0.kind == .expense }
        let summary = calculator.summarize(others.compactMap(\.record), in: month.days)

        var warnings: [Warning] = []
        if let check = BudgetCheck.afterAdding(added, budget: budgets.amount(for: month, category: nil),
                                               spentBefore: summary.expense), check.level == .over {
            warnings.append(Warning(scope: String(localized: "전체 예산"), check: check, currency: base))
        }
        if let top = category?.topLevel {
            let spent = summary.categories.first { $0.kind == .expense && $0.name == top.name }?.amount ?? 0
            if let check = BudgetCheck.afterAdding(added, budget: budgets.amount(for: month, category: top), spentBefore: spent),
               check.level == .over {
                warnings.append(Warning(scope: top.name, check: check, currency: base))
            }
        }
        return warnings
    }

    /// 경고 문구 한 줄: "전체 예산 ₩1,000,000 중 ₩1,050,000 사용 (₩50,000 초과)"
    static func message(_ warnings: [Warning]) -> String {
        warnings.map { w in
            let budget = Money(w.check.budget, w.currency).formatted()
            let spent = Money(w.check.spent, w.currency).formatted()
            let over = Money(-w.check.remaining, w.currency).formatted()
            return String(localized: "\(w.scope): 예산 \(budget) 중 \(spent) 사용 (\(over) 초과)")
        }.joined(separator: "\n")
    }
}
