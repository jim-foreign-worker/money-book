import MoneyBookCore
import SwiftData
import SwiftUI

struct TransactionEditorView: View {
    let item: TransactionItem?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \CategoryItem.sortOrder) private var categories: [CategoryItem]

    @State private var kind: TransactionKind = .expense
    @State private var date = Date()
    @State private var amountText = ""
    @State private var account: Account?
    @State private var counterAccount: Account?
    @State private var incomingText = ""
    @State private var category: CategoryItem?
    @State private var content = ""
    @State private var memo = ""
    @State private var tagsText = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Picker("구분", selection: $kind) {
                    ForEach(TransactionKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                Section {
                    DatePicker("날짜", selection: $date, displayedComponents: .date)
                    HStack {
                        TextField("금액", text: $amountText)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Text(account?.currency.rawValue ?? "").foregroundStyle(.secondary)
                    }
                    accountPicker(kind == .transfer ? "출금 계좌" : "계좌", selection: $account)
                    if kind == .transfer {
                        accountPicker("입금 계좌", selection: $counterAccount)
                        if needsIncomingAmount, let counter = counterAccount {
                            HStack {
                                TextField("입금액", text: $incomingText)
                                Text(counter.currency.rawValue).foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Picker("분류", selection: $category) {
                            Text("미분류").tag(nil as CategoryItem?)
                            ForEach(categoryOptions) { option in
                                Text(option.parent == nil ? option.name : "  · \(option.name)").tag(Optional(option))
                            }
                        }
                    }
                }

                Section {
                    TextField("내용(가맹점)", text: $content)
                    TextField("메모", text: $memo, axis: .vertical)
                    TextField("태그(쉼표로 구분)", text: $tagsText)
                }

                if let message = validationMessage {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(item == nil ? "거래 추가" : "거래 수정")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장", action: save).disabled(validationMessage != nil)
                }
            }
            .onAppear(perform: load)
            .onChange(of: kind) { _, _ in
                if category?.kind != kind { category = nil }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    private func accountPicker(_ title: String, selection: Binding<Account?>) -> some View {
        Picker(title, selection: selection) {
            Text("선택").tag(nil as Account?)
            ForEach(accounts.filter { !$0.isHidden }) { account in
                Text("\(account.name) (\(account.currency.rawValue))").tag(Optional(account))
            }
        }
    }

    /// 대분류 다음에 소분류를 붙여 보여 준다.
    private var categoryOptions: [CategoryItem] {
        categories.filter { $0.parent == nil && $0.kind == kind }.flatMap { top in
            [top] + (top.children ?? []).sorted { $0.sortOrder < $1.sortOrder }
        }
    }

    private var amount: Decimal? { DecimalText.parseAmount(amountText).map { abs($0) } }
    private var incomingAmount: Decimal? { DecimalText.parseAmount(incomingText).map { abs($0) } }

    private var needsIncomingAmount: Bool {
        guard let account, let counterAccount else { return false }
        return account.currency != counterAccount.currency
    }

    private var validationMessage: String? {
        guard let amount, amount > 0 else { return "금액을 입력하세요." }
        guard account != nil else { return "계좌를 선택하세요." }
        if kind == .transfer {
            guard let counterAccount else { return "입금 계좌를 선택하세요." }
            if counterAccount == account { return "같은 계좌로는 이체할 수 없습니다." }
            if needsIncomingAmount && (incomingAmount ?? 0) <= 0 {
                return "통화가 다른 계좌로 이체할 때는 입금액(\(counterAccount.currency.rawValue))을 입력하세요."
            }
        }
        return nil
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let item else {
            account = accounts.first { !$0.isHidden }
            return
        }
        kind = item.kind
        date = item.day.startDate()
        amountText = DecimalText.encode(item.amount)
        account = item.account
        counterAccount = item.counterAccount
        incomingText = item.incomingAmount.map(DecimalText.encode) ?? ""
        category = item.category
        content = item.content
        memo = item.memo
        tagsText = item.tags.joined(separator: ", ")
    }

    private func save() {
        guard let amount, let account else { return }
        let target = item ?? TransactionItem(day: LocalDay(date), kind: kind, amount: amount, account: account)
        target.day = LocalDay(date)
        target.kind = kind
        target.amount = amount
        target.account = account
        target.counterAccount = kind == .transfer ? counterAccount : nil
        target.incomingAmount = kind == .transfer && needsIncomingAmount ? incomingAmount : nil
        target.category = kind == .transfer ? nil : category
        target.content = content.trimmingCharacters(in: .whitespaces)
        target.memo = memo
        target.tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        target.updatedAt = Date()
        if item == nil { context.insert(target) }
        try? context.save()
        dismiss()
    }
}
