import MoneyBookCore
import SwiftData
import SwiftUI

/// 자산 화면. 잔액은 계좌 통화로, 총자산은 오늘 환율로 환산한다.
struct AccountsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query private var transactions: [TransactionItem]
    @Query private var ledgers: [Ledger]
    @Query private var rateRecords: [ExchangeRateRecord]

    @State private var editing: Account?
    @State private var isCreating = false
    @State private var adjusting: Account?

    var body: some View {
        let records = accounts.map(\.record)
        let balances = BalanceCalculator.balances(accounts: records, transactions: transactions.compactMap(\.record))
        let worth = BalanceCalculator.netWorth(balances: balances, accounts: records, baseCurrency: ledgers.baseCurrency,
                                               rates: rateRecords.table, on: LocalDay(Date()))
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("총자산 (오늘 환율)").font(.caption).foregroundStyle(.secondary)
                    AmountText(money: Money(worth.total, worth.baseCurrency)).font(.title2.bold())
                    if !worth.missingCurrencies.isEmpty {
                        Text("환율이 없어 빠진 통화: \(worth.missingCurrencies.map(\.rawValue).joined(separator: ", "))")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                }
            }
            ForEach(groupedKinds, id: \.self) { kind in
                let members = accounts.filter { $0.kind == kind }
                let subtotal = BalanceCalculator.netWorth(balances: balances, accounts: members.map(\.record),
                                                          baseCurrency: ledgers.baseCurrency, rates: rateRecords.table,
                                                          on: LocalDay(Date()))
                Section {
                    ForEach(members) { account in
                        accountRow(account, balance: balances[account.id] ?? 0)
                    }
                } header: {
                    HStack {
                        Label(kind.title, systemImage: kind.systemImage)
                        Spacer()
                        AmountText(money: Money(subtotal.total, subtotal.baseCurrency))
                    }
                }
            }
        }
        .navigationTitle("자산")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { isCreating = true } label: { Label("계좌 추가", systemImage: "plus") }
            }
        }
        .sheet(isPresented: $isCreating) { AccountEditorView(account: nil, defaultCurrency: ledgers.baseCurrency) }
        .sheet(item: $editing) { AccountEditorView(account: $0, defaultCurrency: ledgers.baseCurrency) }
        .sheet(item: $adjusting) { account in
            BalanceAdjustView(account: account, currentBalance: balances[account.id] ?? 0)
        }
    }

    /// 계좌가 있는 종류만, AccountKind 순서대로.
    private var groupedKinds: [AccountKind] {
        AccountKind.allCases.filter { kind in accounts.contains { $0.kind == kind } }
    }

    private func accountRow(_ account: Account, balance: Decimal) -> some View {
        Button { editing = account } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(account.name)
                    Text(account.currency.rawValue).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                AmountText(money: Money(balance, account.currency), kind: balance < 0 ? .expense : nil)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(account.isHidden ? 0.5 : 1)
        .contextMenu {
            Button { adjusting = account } label: { Label("잔액 수정", systemImage: "equal.circle") }
            Button { editing = account } label: { Label("계좌 수정", systemImage: "pencil") }
        }
        .swipeActions(edge: .leading) {
            Button { adjusting = account } label: { Label("잔액 수정", systemImage: "equal.circle") }.tint(.blue)
        }
    }
}

struct AccountEditorView: View {
    let account: Account?
    let defaultCurrency: CurrencyCode

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var currency: CurrencyCode = .krw
    @State private var openingText = "0"
    @State private var isHidden = false
    @State private var kind: AccountKind = .bank
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("이름", text: $name)
                Picker("종류", selection: $kind) {
                    ForEach(AccountKind.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                }
                if kind.isLiability {
                    Text("부채 계좌입니다. 갚을 금액은 시작 잔액에 마이너스(-)로 넣으세요.").font(.footnote).foregroundStyle(.secondary)
                }
                CurrencyPicker(title: "통화", selection: $currency)
                    .disabled(account?.hasTransactions == true)
                if account?.hasTransactions == true {
                    Text("거래가 있는 계좌는 통화를 바꿀 수 없습니다.").font(.footnote).foregroundStyle(.secondary)
                }
                TextField("시작 잔액", text: $openingText)
                if account != nil { Toggle("숨기기", isOn: $isHidden) }
                if let account, !account.hasTransactions {
                    Button("계좌 삭제", role: .destructive) {
                        context.delete(account)
                        try? context.save()
                        dismiss()
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(account == nil ? "계좌 추가" : "계좌 수정")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || DecimalText.parseAmount(openingText) == nil)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                name = account?.name ?? ""
                currency = account?.currency ?? defaultCurrency
                openingText = account.map { DecimalText.encode($0.openingBalance) } ?? "0"
                isHidden = account?.isHidden ?? false
                kind = account?.kind ?? .bank
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 300)
        #endif
    }

    private func save() {
        let opening = DecimalText.parseAmount(openingText) ?? 0
        let target = account ?? Account(name: name, currency: currency)
        target.name = name.trimmingCharacters(in: .whitespaces)
        if !target.hasTransactions { target.currency = currency }
        target.openingBalance = opening
        target.isHidden = isHidden
        target.kind = kind
        if account == nil { context.insert(target) }
        try? context.save()
        dismiss()
    }
}
