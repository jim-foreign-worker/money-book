import MoneyBookCore
import SwiftData
import SwiftUI

/// 잔액 수정: 실제 잔액을 넣으면 차액을 지출·수입 거래로 남길지, 기록 없이 시작 잔액만 고칠지 묻는다.
struct BalanceAdjustView: View {
    let account: Account
    let currentBalance: Decimal

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CategoryItem.sortOrder) private var categories: [CategoryItem]

    @State private var targetText = ""
    @State private var date = Date()
    @State private var asking = false
    @State private var category: CategoryItem?

    private var target: Decimal? { DecimalText.parseAmount(targetText) }
    private var difference: Decimal? { target.map { $0 - currentBalance } }
    private var kind: TransactionKind { (difference ?? 0) < 0 ? .expense : .income }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("현재 잔액") { AmountText(money: Money(currentBalance, account.currency)) }
                    HStack {
                        TextField("실제 잔액", text: $targetText)
                            #if os(iOS)
                            .keyboardType(.numbersAndPunctuation)
                            #endif
                        Text(account.currency.rawValue).foregroundStyle(.secondary)
                    }
                    if let difference, difference != 0 {
                        LabeledContent("차액") {
                            AmountText(money: Money(abs(difference), account.currency), kind: kind)
                        }
                    }
                } footer: {
                    Text("은행 앱에 찍힌 잔액을 넣으세요. 저장할 때 차액을 지출·수입으로 기록할지 묻습니다.")
                }
                if let difference, difference != 0 {
                    Section("지출·수입으로 기록할 때") {
                        DatePicker("날짜", selection: $date, displayedComponents: .date)
                        Picker("분류", selection: $category) {
                            Text("미분류").tag(nil as CategoryItem?)
                            ForEach(categories.filter { $0.parent == nil && $0.kind == kind }) {
                                Text($0.name).tag(Optional($0))
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("\(account.name) 잔액 수정")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { asking = true }.disabled((difference ?? 0) == 0)
                }
            }
            .onChange(of: kind) { _, _ in category = categories.first { $0.parent == nil && $0.kind == kind && $0.name == "기타" } }
            .onAppear { category = categories.first { $0.parent == nil && $0.kind == kind && $0.name == "기타" } }
            .confirmationDialog(dialogTitle, isPresented: $asking, titleVisibility: .visible) {
                Button(kind == .expense ? "지출로 기록" : "수입으로 기록") { recordTransaction() }
                Button("기록 없이 잔액만 맞추기") { adjustOpening() }
                Button("취소", role: .cancel) {}
            } message: {
                Text(kind == .expense
                     ? "지출로 기록하면 통계에 지출로 잡힙니다. 잔액만 맞추면 통계에는 잡히지 않고 시작 잔액이 바뀝니다."
                     : "수입으로 기록하면 통계에 수입으로 잡힙니다. 잔액만 맞추면 통계에는 잡히지 않고 시작 잔액이 바뀝니다.")
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 380)
        #endif
    }

    private var dialogTitle: String {
        guard let difference else { return "" }
        let money = Money(abs(difference), account.currency).formatted()
        return kind == .expense ? String(localized: "잔액이 \(money) 줄어듭니다") : String(localized: "잔액이 \(money) 늘어납니다")
    }

    private func recordTransaction() {
        guard let difference else { return }
        let item = TransactionItem(day: LocalDay(date), kind: kind, amount: abs(difference), account: account)
        item.category = category
        item.content = String(localized: "잔액 수정")
        context.insert(item)
        try? context.save()
        dismiss()
    }

    private func adjustOpening() {
        guard let difference else { return }
        account.openingBalance += difference
        try? context.save()
        dismiss()
    }
}
