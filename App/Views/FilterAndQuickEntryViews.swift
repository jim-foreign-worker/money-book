import MoneyBookCore
import SwiftData
import SwiftUI

// MARK: - 필터

/// 거래 필터. 비어 있는 조건은 '전부'.
struct TransactionFilter: Equatable {
    var kinds: Set<TransactionKind> = []
    var accountIDs: Set<UUID> = []
    /// 대분류 ID. 소분류 거래도 대분류로 맞춘다.
    var categoryIDs: Set<UUID> = []
    /// '미분류'(분류 없는 수입·지출)를 분류 하나처럼 고른다. 분류를 하나도 고르지 않으면 전체.
    var includeUncategorized = false
    var minAmountText = ""
    var maxAmountText = ""
    var photosOnly = false

    var isActive: Bool { self != TransactionFilter() }

    func matches(_ item: TransactionItem) -> Bool {
        if !kinds.isEmpty && !kinds.contains(item.kind) { return false }
        if !accountIDs.isEmpty {
            let ids = [item.account?.id, item.counterAccount?.id].compactMap { $0 }
            if !ids.contains(where: accountIDs.contains) { return false }
        }
        if !categoryIDs.isEmpty || includeUncategorized {
            // 분류 조건을 고르면 분류가 없는 이체는 뺀다.
            if item.kind == .transfer { return false }
            if let top = item.category?.topLevel {
                if !categoryIDs.contains(top.id) { return false }
            } else if !includeUncategorized {
                return false
            }
        }
        if let min = DecimalText.parseAmount(minAmountText), item.amount < min { return false }
        if let max = DecimalText.parseAmount(maxAmountText), item.amount > max { return false }
        if photosOnly && (item.attachments ?? []).isEmpty { return false }
        return true
    }
}

struct TransactionFilterView: View {
    @Binding var filter: TransactionFilter
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \CategoryItem.sortOrder) private var categories: [CategoryItem]

    var body: some View {
        NavigationStack {
            Form {
                Section("구분") {
                    ForEach(TransactionKind.allCases) { kind in
                        Toggle(kind.localizedTitle, isOn: member(kind, in: \.kinds))
                    }
                }
                Section {
                    TextField("최소", text: $filter.minAmountText)
                    TextField("최대", text: $filter.maxAmountText)
                } header: {
                    Text("금액")
                } footer: {
                    Text("거래 통화 그대로의 금액입니다.")
                }
                Section("계좌") {
                    ForEach(accounts) { account in
                        Toggle("\(account.name) (\(account.currency.rawValue))", isOn: member(account.id, in: \.accountIDs))
                    }
                }
                ForEach([TransactionKind.expense, .income], id: \.self) { kind in
                    Section(kind == .expense ? "지출 분류" : "수입 분류") {
                        ForEach(categories.filter { $0.parent == nil && $0.kind == kind }) { category in
                            Toggle(category.name, isOn: member(category.id, in: \.categoryIDs))
                        }
                    }
                }
                Section {
                    Toggle("미분류", isOn: $filter.includeUncategorized)
                } footer: {
                    Text("분류를 하나도 고르지 않으면 모든 거래를 보여 줍니다. 고른 분류(미분류 포함)의 수입·지출만 남기고, 이체는 뺍니다.")
                }
                Section {
                    Toggle("사진 있는 거래만", isOn: $filter.photosOnly)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("필터")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("초기화") { filter = TransactionFilter() }.disabled(!filter.isActive)
                }
                ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 560)
        #endif
    }

    private func member<T: Hashable>(_ value: T, in path: WritableKeyPath<TransactionFilter, Set<T>>) -> Binding<Bool> {
        Binding(get: { filter[keyPath: path].contains(value) },
                set: { on in if on { filter[keyPath: path].insert(value) } else { filter[keyPath: path].remove(value) } })
    }
}

// MARK: - 빠른 입력줄

/// 화면 아래 입력줄: "커피 4,000원" 입력 · 문자 붙여넣기 · 모아서 붙여넣기 · 추가.
struct QuickEntryBar: View {
    @Binding var text: String
    let onSubmit: () -> Void
    let onPaste: () -> Void
    let onBulk: () -> Void
    let onAdd: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            TextField("커피 4,000원", text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { onSubmit(); focused = false }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            Button(action: onPaste) { Image(systemName: "doc.on.clipboard").font(.title3) }
                .accessibilityLabel("문자 붙여넣기")
                .help("복사한 카드 문자 붙여넣기")
            Button(action: onBulk) { Image(systemName: "list.bullet.rectangle.portrait").font(.title3) }
                .accessibilityLabel("모아서 붙여넣기")
                .help("여러 문자를 한꺼번에 붙여넣기")
            Button(action: onAdd) {
                Image(systemName: "plus").font(.title3.bold()).foregroundStyle(.white)
                    .frame(width: 44, height: 40)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 10))
            }
            .accessibilityLabel("거래 추가")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal).padding(.vertical, 8)
        .background(.bar)
    }
}

// MARK: - 모아서 붙여넣기

/// 카드·은행 문자 여러 건을 한꺼번에 붙여 넣고, 확인한 뒤 저장한다.
struct MessagePasteView: View {
    let initialText: String

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query private var existing: [TransactionItem]

    @State private var text = ""
    @State private var rows: [Row] = []
    @State private var loaded = false
    @State private var savedMessage: String?
    @State private var saveError: String?

    struct Row: Identifiable {
        let id = UUID()
        var draft: MessageDraft
        var accountID: UUID?
        var include: Bool
        var isDuplicate = false
        /// 승인 취소: 지울 원래 승인 거래(이미 저장된 것).
        var cancels: TransactionItem?
        /// 승인 취소: 같이 붙여 넣은 승인과 서로 상쇄돼 둘 다 뺐다.
        var offsetInBatch = false

        /// 저장하면 무엇을 하는지 정해졌는지(계좌를 골랐거나, 지울 원래 거래가 있음).
        var isReady: Bool { accountID != nil || cancels != nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .font(.callout)
                        .frame(minHeight: 140)
                    Button { text = Clipboard.string ?? text } label: { Label("클립보드에서 붙여넣기", systemImage: "doc.on.clipboard") }
                } header: {
                    Text("문자")
                } footer: {
                    Text("카드 승인·취소, 은행 입출금 문자를 여러 건 붙여 넣으세요. [Web발신]이나 빈 줄로 나눕니다.")
                }
                Section("읽은 거래 \(rows.count)건") {
                    if rows.isEmpty { Text("읽은 거래가 없습니다").foregroundStyle(.secondary) }
                    ForEach($rows) { $row in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Toggle(isOn: $row.include) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(row.draft.merchant ?? String(localized: "(가맹점 없음)")).lineLimit(1)
                                        Text([row.draft.day?.iso ?? String(localized: "날짜 없음 → 오늘"), row.draft.issuer]
                                            .compactMap { $0 }.joined(separator: " · "))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                AmountText(money: Money(row.draft.amount, row.draft.currency),
                                           kind: row.draft.kind == .expense ? .expense : .income)
                            }
                            if let approval = row.cancels {
                                Text("승인 취소 → 원래 거래(\(MessageMatching.describe(approval)))를 지웁니다")
                                    .font(.caption).foregroundStyle(.orange)
                            } else {
                                Picker("계좌", selection: $row.accountID) {
                                    Text("선택").tag(nil as UUID?)
                                    ForEach(accounts.filter { !$0.isHidden && $0.currency == row.draft.currency }) { account in
                                        Text(account.name).tag(Optional(account.id))
                                    }
                                }
                                .font(.caption)
                                if row.offsetInBatch {
                                    Text(row.draft.kind == .cancel ? "같이 붙여 넣은 승인과 상쇄되어 둘 다 뺐습니다"
                                                                   : "같이 붙여 넣은 승인 취소와 상쇄되어 둘 다 뺐습니다")
                                        .font(.caption).foregroundStyle(.orange)
                                } else if row.draft.kind == .cancel {
                                    Text("원래 승인을 찾지 못해 수입으로 기록합니다").font(.caption).foregroundStyle(.orange)
                                }
                                if row.accountID == nil {
                                    Text("계좌를 고르세요(\(row.draft.currency.rawValue))").font(.caption).foregroundStyle(.red)
                                }
                            }
                            if row.isDuplicate {
                                Text("이미 기록했거나 같이 붙여 넣은 문자와 같아 뺐습니다").font(.caption).foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("모아서 붙여넣기")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("\(saveCount)건 저장", action: save).disabled(saveCount == 0)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                text = initialText
                reparse()
            }
            .onChange(of: text) { _, _ in reparse() }
            .alert("저장했습니다", isPresented: Binding(get: { savedMessage != nil }, set: { if !$0 { savedMessage = nil; dismiss() } })) {
                Button("확인") { savedMessage = nil; dismiss() }
            } message: {
                Text(savedMessage ?? "")
            }
            .alert("저장하지 못했습니다", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("확인") { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 620)
        #endif
    }

    private var saveCount: Int { rows.filter { $0.include && $0.isReady }.count }

    private func reparse() {
        let today = LocalDay(Date())
        let candidates = MessageMatching.candidates(accounts)
        var result: [Row] = []
        var claimed: Set<UUID> = []
        for draft in CardMessageParser.parseMany(text, today: today) {
            let accountID = MessageAccountMatcher.match(draft, in: candidates)
            let day = draft.day ?? today
            var row = Row(draft: draft, accountID: accountID, include: true)
            // 이미 저장된 거래, 또는 이번에 앞서 붙여 넣은 문자와 같으면 중복.
            let sameInBatch = result.contains { other in
                let otherDay = other.draft.day ?? today
                if MessageMatching.normalize(other.draft.original) == MessageMatching.normalize(draft.original) { return true }
                return other.accountID != nil && other.accountID == accountID && otherDay == day
                    && other.draft.amount == draft.amount && MessageMatching.kind(of: other.draft) == MessageMatching.kind(of: draft)
                    && other.draft.kind == draft.kind
            }
            if sameInBatch || MessageMatching.isDuplicate(draft, day: day, accountID: accountID, in: existing) {
                row.isDuplicate = true
                row.include = false
            } else if draft.kind == .cancel {
                // 같이 붙여 넣은 승인을 먼저(바로 앞 승인일수록 원래 거래일 가능성이 높다), 없으면 저장된 거래에서.
                if let index = result.lastIndex(where: { other in
                    other.include && MessageMatching.isApproval(other.draft, approvalAccountID: other.accountID, for: draft,
                                                                cancelAccountID: accountID, today: today)
                }) {
                    result[index].include = false
                    result[index].offsetInBatch = true
                    row.include = false
                    row.offsetInBatch = true
                } else if let approval = MessageMatching.approval(for: draft, day: day, accountID: accountID, in: existing,
                                                                  excluding: claimed) {
                    row.cancels = approval
                    claimed.insert(approval.id)
                }
            }
            result.append(row)
        }
        rows = result
    }

    private func save() {
        let today = LocalDay(Date())
        var months: Set<YearMonth> = []
        var saved = 0
        for row in rows where row.include {
            if let approval = row.cancels {
                context.delete(approval)
                MessageMatching.rememberCancellation(row.draft)
                saved += 1
                continue
            }
            guard let account = accounts.first(where: { $0.id == row.accountID }) else { continue }
            let prefill = TransactionPrefill(message: row.draft, accounts: accounts)
            let day = row.draft.day ?? today
            let item = TransactionItem(day: day, kind: prefill.kind, amount: row.draft.amount, account: account)
            item.content = prefill.content
            item.sourceMessage = prefill.sourceMessage
            context.insert(item)
            if prefill.kind == .expense { months.insert(day.yearMonth) }
            saved += 1
        }
        do {
            try context.save()
        } catch {
            saveError = error.localizedDescription
            return
        }
        // 저장은 막지 않고, 예산을 넘었으면 알려 준다(예산이 없으면 조용히).
        let overruns = months.sorted().flatMap { month in
            BudgetService.overruns(amount: 0, currency: .krw, day: month.firstDay, category: nil, excluding: nil, context: context)
        }
        if overruns.isEmpty {
            dismiss()
        } else {
            savedMessage = String(localized: "\(saved)건을 저장했습니다.") + "\n" + BudgetService.message(overruns)
        }
    }
}
