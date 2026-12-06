import MoneyBookCore
import SwiftData
import SwiftUI

/// 매월 예산(기준 통화). 사용자는 지출 분류별 예산만 넣고, 전체 예산은 그 합계로 계산한다.
/// 비워 둔 분류는 예산이 없고, 모두 비우면 예산 기능(초과 알림 포함)이 꺼진다.
struct BudgetView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var budgets: [Budget]
    @Query private var ledgers: [Ledger]
    @Query(sort: \CategoryItem.sortOrder) private var categories: [CategoryItem]

    @State private var categoryTexts: [UUID: String] = [:]
    @State private var loaded = false
    @State private var errorMessage: String?

    var body: some View {
        let base = ledgers.baseCurrency
        Form {
            Section {
                LabeledContent("전체 예산") {
                    Text(total > 0 ? Money(total, base).formatted() : String(localized: "없음"))
                        .font(.headline).monospacedDigit()
                }
            } footer: {
                Text("분류별 예산의 합계입니다. 한 달 지출이 예산을 넘으면 저장할 때 알려 드리고, 저장은 막지 않습니다.")
            }
            Section {
                ForEach(expenseCategories) { category in
                    HStack {
                        Text(category.name)
                        Spacer()
                        TextField("없음", text: Binding(get: { categoryTexts[category.id] ?? "" },
                                                      set: { categoryTexts[category.id] = $0 }))
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 160)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                        Text(base.rawValue).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("분류별 예산 (매월)")
            } footer: {
                Text("비워 둔 분류는 예산이 없습니다. 다른 통화 지출은 그날 환율로 기준 통화(\(base.rawValue))로 바꿔 더합니다.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("예산")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("저장", action: save) }
        }
        .onAppear(perform: load)
        .alert("저장하지 못했습니다", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("확인") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var expenseCategories: [CategoryItem] {
        categories.filter { $0.parent == nil && $0.kind == .expense }
    }

    private var total: Decimal {
        expenseCategories.reduce(0) { $0 + (parsed(categoryTexts[$1.id]) ?? 0) }
    }

    private func parsed(_ text: String?) -> Decimal? {
        guard let text, let value = DecimalText.parseAmount(text) else { return nil }
        return abs(value)
    }

    private func everyMonth(_ category: CategoryItem) -> Budget? {
        budgets.first { $0.yearMonthKey == Budget.everyMonthKey && $0.category?.id == category.id }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        for category in expenseCategories {
            if let budget = everyMonth(category), budget.amount > 0 { categoryTexts[category.id] = DecimalText.encode(budget.amount) }
        }
    }

    private func save() {
        // 예전 방식의 '전체 예산'(분류 없음) 값은 이제 쓰지 않는다.
        for legacy in budgets where legacy.category == nil { context.delete(legacy) }
        for category in expenseCategories {
            let amount = parsed(categoryTexts[category.id]) ?? 0
            if let existing = everyMonth(category) {
                if amount > 0 { existing.amount = amount } else { context.delete(existing) }
            } else if amount > 0 {
                let budget = Budget(month: nil, amount: amount, category: nil)
                context.insert(budget)
                budget.category = category
            }
        }
        do {
            try context.save()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
