import MoneyBookCore
import SwiftData
import SwiftUI

/// 거래 화면 위쪽 탭: 일일 · 달력 · 월별 · 요약.
enum LedgerTab: String, CaseIterable, Identifiable {
    case daily, calendar, monthly, summary
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .daily: "일일"
        case .calendar: "달력"
        case .monthly: "월별"
        case .summary: "요약"
        }
    }
}

struct TransactionsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\TransactionItem.dayNumber, order: .reverse),
                  SortDescriptor(\TransactionItem.createdAt, order: .reverse)])
    private var items: [TransactionItem]
    @Query private var ledgers: [Ledger]
    @Query private var rateRecords: [ExchangeRateRecord]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(filter: #Predicate<TransactionItem> { $0.pendingCancelMessage != "" })
    private var pendingCancels: [TransactionItem]

    @AppStorage("ledgerTab") private var tab: LedgerTab = .daily
    @State private var month = LocalDay(Date()).yearMonth
    @State private var editing: TransactionItem?
    @State private var prefill: TransactionPrefill?
    @State private var searchText = ""
    @State private var receiptScan: ReceiptScan?
    @State private var filter = TransactionFilter()
    @State private var showFilter = false
    @State private var selectedDay: LocalDay?
    @State private var quickText = ""
    @State private var paste: PasteRequest?
    @State private var notice: MessageNotice?
    @State private var showPendingCancels = false

    var body: some View {
        let calculator = StatisticsCalculator(baseCurrency: ledgers.baseCurrency, rates: rateRecords.table)
        let range = tab == .monthly
            ? YearMonth(year: month.year, month: 1).firstDay...YearMonth(year: month.year, month: 12).lastDay
            : month.days
        let matching = items.filter { filter.matches($0) && matchesSearch($0) }
        let periodItems = matching.filter { range.contains($0.day) }
        let summary = calculator.summarize(periodItems.compactMap(\.record), in: range)

        List {
            if !pendingCancels.isEmpty {
                Section {
                    Button { showPendingCancels = true } label: {
                        Label("확인할 승인 취소 \(pendingCancels.count)건", systemImage: "exclamationmark.bubble")
                            .foregroundStyle(.orange)
                    }
                } footer: {
                    Text("단축어로 받은 승인 취소 문자입니다. 확인해야 원래 거래를 지웁니다.")
                }
            }
            Section {
                Picker("보기", selection: $tab) {
                    ForEach(LedgerTab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                HStack {
                    summaryCell("수입", Money(summary.income, summary.baseCurrency), .income)
                    summaryCell("지출", Money(summary.expense, summary.baseCurrency), .expense)
                    summaryCell("합계", Money(summary.net, summary.baseCurrency), nil)
                }
                if filter.isActive {
                    HStack {
                        Label("필터 적용 중", systemImage: "line.3.horizontal.decrease.circle.fill").font(.footnote)
                        Spacer()
                        Button("해제") { filter = TransactionFilter() }.font(.footnote).buttonStyle(.borderless)
                    }
                    .foregroundStyle(.tint)
                }
                if !summary.missingRates.isEmpty {
                    Label("환율이 없는 거래 \(summary.missingRates.count)건은 합계에서 빠졌습니다", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            switch tab {
            case .daily:
                DailySections(items: periodItems, calculator: calculator, onEdit: { editing = $0 })
            case .calendar:
                CalendarSection(month: month, items: periodItems, calculator: calculator, selectedDay: $selectedDay)
                if let day = selectedDay, month.days.contains(day) {
                    DailySections(items: periodItems.filter { $0.day == day }, calculator: calculator,
                                  onEdit: { editing = $0 })
                    Section {
                        Button { prefill = TransactionPrefill(day: day) } label: {
                            Label("\(day.displayTitle)에 추가", systemImage: "plus")
                        }
                    }
                }
            case .monthly:
                MonthlySection(year: month.year, items: matching, calculator: calculator) { picked in
                    month = picked
                    tab = .daily
                }
            case .summary:
                SummarySections(month: month, items: periodItems,
                                budgetItems: items.filter { month.days.contains($0.day) }, calculator: calculator)
            }
        }
        .overlay {
            if tab == .daily && periodItems.isEmpty {
                ContentUnavailableView("거래가 없습니다", systemImage: "tray",
                                       description: Text("아래 입력줄에 \"커피 4,000원\"처럼 적거나 + 버튼을 누르세요."))
            }
        }
        .searchable(text: $searchText, prompt: "내용·메모 검색")
        .navigationTitle("거래")
        .toolbar {
            ToolbarItem(placement: .principal) {
                if tab == .monthly { YearPicker(year: Binding(get: { month.year }, set: { month = YearMonth(year: $0, month: month.month) })) }
                else { MonthPicker(month: $month) }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { showFilter = true } label: {
                    Label("필터", systemImage: filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
            }
            ToolbarItem(placement: .primaryAction) { ReceiptMenu(scan: $receiptScan) }
            #if os(macOS)
            ToolbarItem(placement: .primaryAction) {
                Button { prefill = TransactionPrefill(day: defaultDay) } label: { Label("추가", systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: .command)
            }
            #endif
        }
        .safeAreaInset(edge: .bottom) {
            QuickEntryBar(text: $quickText, onSubmit: submitQuick, onPaste: pasteFromClipboard,
                          onBulk: { paste = PasteRequest(text: "") },
                          onAdd: { prefill = TransactionPrefill(day: defaultDay) })
        }
        .sheet(item: $prefill) { prefill in TransactionEditorView(item: nil, prefill: prefill) }
        .sheet(item: $editing) { item in TransactionEditorView(item: item) }
        .sheet(item: $receiptScan) { scan in TransactionEditorView(item: nil, scan: scan) }
        .sheet(item: $paste) { request in MessagePasteView(initialText: request.text) }
        .sheet(isPresented: $showFilter) { TransactionFilterView(filter: $filter) }
        .sheet(isPresented: $showPendingCancels) { PendingCancellationsView() }
        .onChange(of: month) { _, _ in selectedDay = nil }
        .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }),
               presenting: notice) { notice in
            switch notice {
            case .cancel(let draft, let approval):
                Button("원래 거래 지우기", role: .destructive) { deleteApproval(approval, for: draft) }
                Button("수입으로 기록") { prefill = TransactionPrefill(message: draft, accounts: accounts) }
                Button("취소", role: .cancel) {}
            case .duplicate(let draft):
                Button("그래도 추가") { prefill = TransactionPrefill(message: draft, accounts: accounts) }
                Button("취소", role: .cancel) {}
            }
        } message: { notice in
            Text(notice.message)
        }
    }

    /// 카드 문자 한 건: 승인 취소면 원래 승인을 지울지 묻고, 이미 기록한 문자면 알린다. 아니면 입력 화면.
    private func openMessage(_ draft: MessageDraft) {
        let day = draft.day ?? LocalDay(Date())
        let accountID = MessageAccountMatcher.match(draft, in: MessageMatching.candidates(accounts))
        if MessageMatching.isDuplicate(draft, day: day, accountID: accountID, in: items) {
            notice = .duplicate(draft)
        } else if let approval = MessageMatching.approval(for: draft, day: day, accountID: accountID, in: items) {
            notice = .cancel(draft, approval)
        } else {
            prefill = TransactionPrefill(message: draft, accounts: accounts)
        }
    }

    private func deleteApproval(_ approval: TransactionItem, for draft: MessageDraft) {
        context.delete(approval)
        try? context.save()
        MessageMatching.rememberCancellation(draft)
    }

    /// 달력에서 고른 날, 아니면 보고 있는 달이 이번 달이면 오늘, 아니면 그달 1일.
    private var defaultDay: LocalDay {
        if tab == .calendar, let selectedDay { return selectedDay }
        let today = LocalDay(Date())
        return month.days.contains(today) ? today : month.firstDay
    }

    private func matchesSearch(_ item: TransactionItem) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || item.content.localizedCaseInsensitiveContains(query)
            || item.memo.localizedCaseInsensitiveContains(query)
            || (item.category?.name.localizedCaseInsensitiveContains(query) ?? false)
    }

    /// "커피 4,000원" → 금액·내용을 채운 입력 화면.
    private func submitQuick() {
        let text = quickText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        quickText = ""
        if let message = CardMessageParser.parse(text, today: LocalDay(Date())), CardMessageParser.looksLikeAlert(text) {
            openMessage(message)
            return
        }
        var fill = TransactionPrefill(day: defaultDay)
        if let parsed = QuickEntryParser.parse(text) {
            fill.amount = parsed.amount
            fill.currency = parsed.currency
            fill.content = parsed.content
        } else {
            fill.content = text
        }
        prefill = fill
    }

    /// 복사해 둔 카드 문자: 한 건이면 바로 입력 화면, 여러 건이면 모아서 붙여넣기 화면.
    private func pasteFromClipboard() {
        let text = Clipboard.string ?? ""
        let drafts = CardMessageParser.parseMany(text, today: LocalDay(Date()))
        if drafts.count == 1, let draft = drafts.first {
            openMessage(draft)
        } else {
            paste = PasteRequest(text: text)
        }
    }

    private func summaryCell(_ title: LocalizedStringKey, _ money: Money, _ kind: TransactionKind?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            AmountText(money: money, kind: kind).font(.subheadline.bold()).minimumScaleFactor(0.6).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PasteRequest: Identifiable {
    let id = UUID()
    let text: String
}

/// 카드 문자 한 건을 넣기 전에 묻는 것.
@MainActor
enum MessageNotice {
    /// 승인 취소: 원래 승인 거래를 찾았다.
    case cancel(MessageDraft, TransactionItem)
    /// 이미 기록한 문자.
    case duplicate(MessageDraft)

    var title: String {
        switch self {
        case .cancel: String(localized: "승인 취소")
        case .duplicate: String(localized: "이미 기록된 거래입니다")
        }
    }

    var message: String {
        switch self {
        case .cancel(_, let approval):
            String(localized: "원래 승인 거래(\(MessageMatching.describe(approval)))를 지울까요? 지우면 지출과 예산 사용액에서 빠집니다.")
        case .duplicate(let draft):
            String(localized: "같은 문자이거나 같은 날·금액·계좌의 거래가 이미 있습니다. \(Money(draft.amount, draft.currency).formatted())")
        }
    }
}

extension TransactionPrefill {
    /// 카드·은행 문자에서. 원래 승인을 못 찾은 승인 취소는 수입으로 넣는다.
    @MainActor
    init(message: MessageDraft, accounts: [Account]) {
        self.init()
        kind = MessageMatching.kind(of: message)
        day = message.day
        amount = message.amount
        currency = message.currency
        let merchant = message.merchant ?? ""
        content = message.kind == .cancel ? String(localized: "취소 · \(merchant)") : merchant
        sourceMessage = message.original
        accountID = MessageAccountMatcher.match(message, in: MessageMatching.candidates(accounts))
    }
}

// MARK: - 일일

/// 날짜별 묶음. 머리글에 그날 수입·지출(기준 통화).
struct DailySections: View {
    let items: [TransactionItem]
    let calculator: StatisticsCalculator
    let onEdit: (TransactionItem) -> Void
    @Environment(\.modelContext) private var context

    var body: some View {
        ForEach(groups, id: \.day) { group in
            let day = calculator.summarize(group.items.compactMap(\.record), in: group.day...group.day)
            Section {
                ForEach(group.items) { item in
                    Button { onEdit(item) } label: { TransactionRow(item: item) }
                        .buttonStyle(.plain)
                }
                .onDelete { offsets in
                    for index in offsets { context.delete(group.items[index]) }
                    try? context.save()
                }
            } header: {
                HStack {
                    Text(group.day.displayTitle)
                    Spacer()
                    if day.income > 0 { AmountText(money: Money(day.income, day.baseCurrency), kind: .income) }
                    if day.expense > 0 { AmountText(money: Money(day.expense, day.baseCurrency), kind: .expense) }
                }
                .font(.caption)
            }
        }
    }

    private var groups: [(day: LocalDay, items: [TransactionItem])] {
        Dictionary(grouping: items, by: \.day).map { ($0.key, $0.value) }.sorted { $0.0 > $1.0 }
    }
}

struct TransactionRow: View {
    let item: TransactionItem

    var body: some View {
        HStack(spacing: 10) {
            if let data = firstThumbnail, let image = Image(data: data) {
                image.resizable().scaledToFill().frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title).lineLimit(1)
                    if !item.sourceMessage.isEmpty {
                        Image(systemName: "message").font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel("문자로 기록")
                    }
                    if !item.pendingCancelMessage.isEmpty {
                        Image(systemName: "exclamationmark.bubble").font(.caption2).foregroundStyle(.orange)
                            .accessibilityLabel("확인할 승인 취소")
                    }
                    if photoCount > 1 {
                        Label("\(photoCount)", systemImage: "photo").labelStyle(.titleAndIcon)
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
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

    private var sortedAttachments: [Attachment] { (item.attachments ?? []).sorted { $0.sortOrder < $1.sortOrder } }
    private var firstThumbnail: Data? { sortedAttachments.first?.thumbnailData }
    private var photoCount: Int { item.attachments?.count ?? 0 }

    private var title: String {
        if !item.content.isEmpty { return item.content }
        if item.kind == .transfer { return String(localized: "이체") }
        return item.category?.name ?? String(localized: "미분류")
    }

    private var subtitle: String {
        let account = item.account?.name ?? String(localized: "계좌 없음")
        if item.kind == .transfer { return "\(account) → \(item.counterAccount?.name ?? "?")" }
        let category = item.category.map { ($0.parent.map { "\($0.name) · " } ?? "") + $0.name } ?? String(localized: "미분류")
        return "\(category) · \(account)"
    }
}

// MARK: - 클립보드

enum Clipboard {
    static var string: String? {
        #if os(iOS)
        UIPasteboard.general.string
        #else
        NSPasteboard.general.string(forType: .string)
        #endif
    }
}
