import MoneyBookCore
import SwiftData
import SwiftUI

struct TransactionsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\TransactionItem.dayNumber, order: .reverse),
                  SortDescriptor(\TransactionItem.createdAt, order: .reverse)])
    private var items: [TransactionItem]
    @Query private var ledgers: [Ledger]
    @Query private var rateRecords: [ExchangeRateRecord]

    @State private var month = LocalDay(Date()).yearMonth
    @State private var editing: TransactionItem?
    @State private var isCreating = false
    @State private var searchText = ""
    @State private var receiptScan: ReceiptScan?

    var body: some View {
        let monthItems = filtered
        let summary = StatisticsCalculator(baseCurrency: ledgers.baseCurrency, rates: rateRecords.table)
            .summarize(monthItems.compactMap(\.record), in: month.days)

        List {
            Section {
                HStack {
                    summaryCell("수입", Money(summary.income, summary.baseCurrency), .income)
                    summaryCell("지출", Money(summary.expense, summary.baseCurrency), .expense)
                    summaryCell("합계", Money(summary.net, summary.baseCurrency), nil)
                }
                if !summary.missingRates.isEmpty {
                    Label("환율이 없는 거래 \(summary.missingRates.count)건은 합계에서 빠졌습니다", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            ForEach(groupedByDay(monthItems), id: \.day) { group in
                Section(group.day.displayTitle) {
                    ForEach(group.items) { item in
                        Button { editing = item } label: { TransactionRow(item: item) }
                            .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        for index in offsets { context.delete(group.items[index]) }
                        try? context.save()
                    }
                }
            }
        }
        .overlay {
            if monthItems.isEmpty {
                ContentUnavailableView("거래가 없습니다", systemImage: "tray", description: Text("+ 버튼으로 거래를 추가하세요."))
            }
        }
        .searchable(text: $searchText, prompt: "내용·메모 검색")
        .navigationTitle("거래")
        .toolbar {
            ToolbarItem(placement: .principal) { MonthPicker(month: $month) }
            ToolbarItem(placement: .primaryAction) { ReceiptMenu(scan: $receiptScan) }
            ToolbarItem(placement: .primaryAction) {
                Button { isCreating = true } label: { Label("추가", systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $isCreating) { TransactionEditorView(item: nil) }
        .sheet(item: $editing) { item in TransactionEditorView(item: item) }
        .sheet(item: $receiptScan) { scan in TransactionEditorView(item: nil, scan: scan) }
    }

    private var filtered: [TransactionItem] {
        let range = month.firstDay.dayNumber...month.lastDay.dayNumber
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return items.filter { item in
            range.contains(item.dayNumber)
                && (query.isEmpty || item.content.localizedCaseInsensitiveContains(query)
                    || item.memo.localizedCaseInsensitiveContains(query))
        }
    }

    private func groupedByDay(_ items: [TransactionItem]) -> [(day: LocalDay, items: [TransactionItem])] {
        Dictionary(grouping: items, by: \.day)
            .map { ($0.key, $0.value) }
            .sorted { $0.0 > $1.0 }
    }

    private func summaryCell(_ title: LocalizedStringKey, _ money: Money, _ kind: TransactionKind?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            AmountText(money: money, kind: kind).font(.subheadline.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TransactionRow: View {
    let item: TransactionItem

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                AmountText(money: Money(item.amount, item.currency), kind: item.kind)
                if item.kind == .transfer, let incoming = item.incomingAmount, let counter = item.counterAccount,
                   counter.currency != item.currency {
                    Text("→ " + Money(incoming, counter.currency).formatted())
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
    }

    private var title: String {
        if !item.content.isEmpty { return item.content }
        if item.kind == .transfer { return String(localized: "이체") }
        return item.category?.name ?? String(localized: "미분류")
    }

    private var subtitle: String {
        let account = item.account?.name ?? String(localized: "계좌 없음")
        if item.kind == .transfer { return "\(account) → \(item.counterAccount?.name ?? "?")" }
        let category = item.category.map { $0.parent.map { "\($0.name) · " } ?? "" + $0.name } ?? String(localized: "미분류")
        return "\(category) · \(account)"
    }
}
