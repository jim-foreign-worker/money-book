import MoneyBookCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// 은행 명세서 대사: 명세서를 올리면 잔액을 검증하고, 결제·환불을 상계한 뒤 남은 실제 지출을 가계부와 대조한다.
/// (경비정산 상계 R4~R11은 정산 데이터 입력 경로가 정해지면 붙인다.)
struct ReconcileView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @AppStorage("merchantRules") private var merchantRulesData = Data()

    @State private var account: Account?
    @State private var isPicking = false
    @State private var report: ReconcileReport?
    @State private var errorMessage: String?
    @State private var addedIDs = Set<Int>()

    var body: some View {
        List {
            Section {
                Picker("계좌", selection: $account) {
                    Text("선택").tag(nil as Account?)
                    ForEach(accounts.filter { !$0.isHidden }) { Text("\($0.name) (\($0.currency.rawValue))").tag(Optional($0)) }
                }
                Button { isPicking = true } label: { Label("명세서 파일 선택 (여러 개 가능)", systemImage: "doc.on.doc") }
                    .disabled(account == nil)
                NavigationLink { MerchantRulesView() } label: { Label("가맹점 분류 사전", systemImage: "list.bullet.rectangle") }
                if let account, let checkpoint = Checkpoint.load(account) {
                    Label("지난 확인: \(checkpoint.day.iso)까지 \(Money(checkpoint.balance, account.currency).formatted())",
                          systemImage: "checkmark.seal").font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("지금은 Techcombank 명세서(SaoKeTK_*.xlsx)를 읽습니다. 잔액 체인 검증 → 결제·환불 상계 → 가계부 대조 순서로 진행하고, 정리 후 잔액이 은행 기말잔액과 차이 0인지 확인합니다.")
            }

            if let report { reportSections(report) }
        }
        .navigationTitle("은행 명세서 대사")
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.xlsx, .commaSeparatedText], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            run(urls)
        }
        .onChange(of: account) { _, _ in report = nil }
        .alert("명세서를 읽지 못했습니다", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("확인") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - 결과

    @ViewBuilder
    private func reportSections(_ report: ReconcileReport) -> some View {
        let currency = report.currency
        let money = { (value: Decimal) in Money(value, currency) }

        if !report.warnings.isEmpty {
            Section("확인 필요") {
                ForEach(report.warnings, id: \.self) { warning in
                    Label(warning.message, systemImage: warning.isBlocking ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(warning.isBlocking ? .red : .orange)
                        .font(.callout)
                }
            }
        }

        if report.isBlocked {
            Section {
                Text("잔액 체인이 깨진 명세서가 있어 상계와 대조를 멈췄습니다. 빠진 기간의 명세서를 받거나 은행에 문의하세요.")
                    .foregroundStyle(.red)
            }
        } else if let offset = report.offset {
            Section {
                LabeledContent("기초잔액") { AmountText(money: money(offset.opening)) }
                LabeledContent("입금(상계 후)") { AmountText(money: money(offset.totalDeposit), kind: .income) }
                LabeledContent("출금(상계 후)") { AmountText(money: money(offset.totalWithdrawal), kind: .expense) }
                LabeledContent("정리 후 기말잔액") { AmountText(money: money(offset.cleanClosing)) }
                LabeledContent("은행 기말잔액") { AmountText(money: money(offset.bankClosing)) }
                LabeledContent("차이") {
                    if offset.difference == 0 {
                        Label("0", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        AmountText(money: money(offset.difference)).foregroundStyle(.red)
                    }
                }
                if offset.difference == 0, let last = offset.lines.last {
                    Button { saveCheckpoint(day: last.row.postedDay, balance: last.cleanBalance, report: report) } label: {
                        Label("\(last.row.postedDay.iso)까지 확인됨으로 기록", systemImage: "checkmark.seal")
                    }
                }
            } header: {
                Text("요약 · \(report.fileNames)")
            }

            if let ledger = report.ledger {
                ledgerSections(ledger, currency: currency)
            }

            Section("상계 내역 (\(offset.pairs.count)쌍)") {
                ForEach(offset.pairs, id: \.self) { pair in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(pair.rule.rawValue).font(.caption.bold()).foregroundStyle(.secondary)
                            Text(merchant(pair.payment)).lineLimit(1)
                            Spacer()
                            AmountText(money: money(pair.payment.withdrawal), kind: .expense)
                        }
                        Text("\(pair.payment.day.iso) ↔ \(pair.refund.day.iso) 환불 \(money(pair.refund.deposit).formatted())"
                             + (pair.net.map { " → 순 \(money($0).formatted())" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(pair.reason).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }

            Section("남은 입금 (\(offset.remainingDeposits.count)건)") {
                ForEach(offset.remainingDeposits) { line in
                    statementLine(line.row, balance: line.cleanBalance, currency: currency)
                }
            }

            Section("정리된 거래 · 정리 잔액") {
                ForEach(offset.lines.reversed()) { line in
                    statementLine(line.row, balance: line.cleanBalance, currency: currency)
                }
            }
        }
    }

    @ViewBuilder
    private func ledgerSections(_ ledger: LedgerReconciliation, currency: CurrencyCode) -> some View {
        let missing = ledger.bankOnly.filter { $0.kind == .missingInLedger }
        let company = ledger.bankOnly.filter { $0.kind == .companyExpenseCandidate }
        let suspicious = ledger.ledgerOnly.filter { $0.kind == .suspicious }
        let outOfRange = ledger.ledgerOnly.filter { $0.kind == .outOfRange }

        Section {
            LabeledContent("1:1 매칭", value: "\(ledger.matches.filter { $0.method == .oneToOne }.count)")
            LabeledContent("영수증 합산 매칭", value: "\(ledger.matches.filter { $0.method == .subsetSum }.count)")
            LabeledContent("가계부 누락", value: "\(missing.count)")
            LabeledContent("오기입 의심", value: "\(suspicious.count)")
        } header: {
            Text("가계부 대조")
        } footer: {
            Text("금액이 같고 날짜가 ±1일이면 1:1로, 영수증 한 장을 품목별로 나눠 적었으면 합이 같은 항목들로 묶습니다. 날짜는 상세내용의 실거래일(NGAY)을 씁니다.")
        }

        if !missing.isEmpty {
            Section("가계부 누락 — 개인 지출인데 안 적음") {
                ForEach(missing, id: \.row.id) { item in
                    HStack {
                        statementLine(item.row, balance: nil, currency: currency)
                        Button(addedIDs.contains(item.row.id) ? "추가됨" : "추가") { addToLedger(item) }
                            .buttonStyle(.borderless).disabled(addedIDs.contains(item.row.id))
                    }
                }
            }
        }
        if !suspicious.isEmpty {
            Section("오기입 의심 — 가계부에만 있음") {
                ForEach(suspicious, id: \.entry.id) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("\(item.entry.day.iso) \(item.entry.content)")
                            Spacer()
                            AmountText(money: Money(item.entry.amount, currency), kind: .expense)
                        }
                        ForEach(item.similarBank, id: \.id) { row in
                            Text("은행: \(row.day.iso) \(merchant(row)) \(Money(row.withdrawal, currency).formatted())")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        if !company.isEmpty {
            Section {
                ForEach(company, id: \.row.id) { statementLine($0.row, balance: nil, currency: currency) }
            } header: {
                Text("회사 경비 후보 — 아직 청구 안 한 건")
            } footer: {
                Text("가맹점이 교통·식대 사전에 있습니다. 회사에 청구할 건이면 가계부에 적지 않는 게 맞습니다.")
            }
        }
        if !outOfRange.isEmpty {
            Section("명세서 기간 밖 (정상, \(outOfRange.count)건)") {
                ForEach(outOfRange, id: \.entry.id) { item in
                    HStack {
                        Text("\(item.entry.day.iso) \(item.entry.content)").foregroundStyle(.secondary)
                        Spacer()
                        AmountText(money: Money(item.entry.amount, currency), kind: .expense)
                    }
                }
            }
        }
    }

    private func statementLine(_ row: StatementRow, balance: Decimal?, currency: CurrencyCode) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(merchant(row)).lineLimit(1)
                Text(row.day.iso + (row.tradeDay != nil && row.tradeDay != row.postedDay ? " (기표 \(row.postedDay.iso))" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                AmountText(money: Money(row.withdrawal > 0 ? row.withdrawal : row.deposit, currency),
                           kind: row.withdrawal > 0 ? .expense : .income)
                if let balance { Text(Money(balance, currency).formatted()).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private var merchantRules: [MerchantRule] { MerchantRulesView.load(merchantRulesData) }

    private func merchant(_ row: StatementRow) -> String {
        let label = MerchantRule.match(row, in: merchantRules)?.category
        let text = row.counterparty.isEmpty ? row.detail : row.counterparty
        return label.map { "\($0) · \(text)" } ?? text
    }

    // MARK: - 실행

    private func run(_ urls: [URL]) {
        guard let account else { return }
        addedIDs = []
        do {
            var statements: [BankStatement] = []
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let table = try SpreadsheetService.readTable(from: url)
                guard TechcombankStatementParser.looksLike(table) else {
                    throw ReconcileError.unsupported(url.lastPathComponent)
                }
                statements.append(try TechcombankStatementParser.parse(table: table, fileName: url.lastPathComponent))
            }
            report = ReconcileReport.make(statements: statements, account: account, rules: merchantRules,
                                          knownReferences: Checkpoint.knownReferences(account))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func addToLedger(_ item: BankOnly) {
        guard let account else { return }
        let transaction = TransactionItem(day: item.row.day, kind: .expense, amount: item.row.withdrawal, account: account)
        transaction.content = item.merchant?.category ?? (item.row.counterparty.isEmpty ? String(item.row.detail.prefix(40)) : item.row.counterparty)
        transaction.memo = item.row.detail
        context.insert(transaction)
        try? context.save()
        addedIDs.insert(item.row.id)
    }

    private func saveCheckpoint(day: LocalDay, balance: Decimal, report: ReconcileReport) {
        guard let account else { return }
        Checkpoint.save(account, Checkpoint(day: day, balance: balance), references: report.references)
        self.report = report  // 화면 갱신
    }
}

enum ReconcileError: LocalizedError {
    case unsupported(String)
    var errorDescription: String? {
        switch self {
        case .unsupported(let name): String(localized: "\(name): 지원하는 명세서 형식이 아닙니다(Techcombank SaoKeTK_*.xlsx).")
        }
    }
}

/// 한 번의 대사 결과(화면 표시용).
struct ReconcileReport {
    struct Warning: Hashable {
        var message: String
        var isBlocking: Bool
    }

    var fileNames: String
    var currency: CurrencyCode
    var warnings: [Warning]
    var isBlocked: Bool
    var offset: OffsetResult?
    var ledger: LedgerReconciliation?
    var references: Set<String>

    @MainActor
    static func make(statements: [BankStatement], account: Account, rules: [MerchantRule], knownReferences: Set<String>) -> ReconcileReport {
        let currency = account.currency
        let fmt = { (value: Decimal) in Money(value, currency).formatted() }
        var warnings: [Warning] = []

        let breaks = statements.flatMap(StatementValidator.chainBreaks)
        for b in breaks {
            warnings.append(Warning(message: String(localized: "\(b.fileName) \(b.day.iso): 명세서에 거래가 빠졌습니다(잔액 \(fmt(b.gap)) 차이). 은행 문의가 필요합니다."), isBlocking: true))
        }
        for gap in StatementValidator.gaps(statements) {
            let message = gap.kind == .missingFile
                ? String(localized: "\(gap.from.iso)~\(gap.to.iso) 명세서가 없습니다(잔액 \(fmt(gap.jump)) 점프). 그 기간 명세서를 받으면 해결됩니다.")
                : String(localized: "\(gap.from.iso)~\(gap.to.iso): 명세서 기간 안인데 거래 행이 없습니다(잔액 \(fmt(gap.jump)) 점프). 은행 문의가 필요합니다.")
            warnings.append(Warning(message: message, isBlocking: false))
        }
        var seen = knownReferences
        for statement in statements {
            let check = StatementValidator.duplicates(statement, known: seen)
            if check.isFullDuplicate {
                warnings.append(Warning(message: String(localized: "\(statement.fileName): 이미 확인한 거래뿐입니다(새 거래 0건)."), isBlocking: false))
            }
            seen.formUnion(statement.rows.map(StatementValidator.rowKey))
        }

        guard breaks.isEmpty, let merged = BankStatement.merged(statements) else {
            return ReconcileReport(fileNames: statements.map(\.fileName).joined(separator: ", "), currency: currency,
                                   warnings: warnings, isBlocked: !breaks.isEmpty, references: seen)
        }
        // 여러 파일 사이에 공백이 있으면 합친 잔액은 맞지 않으므로 마지막 파일 기말잔액으로 비교한다.
        var offset = RefundOffsetter.offset(merged)
        if let last = statements.max(by: { ($0.lastDay ?? $0.firstDay!) < ($1.lastDay ?? $1.firstDay!) }) {
            offset.bankClosing = last.closing
        }
        for refund in offset.unmatchedRefunds {
            warnings.append(Warning(message: String(localized: "환불 \(fmt(refund.deposit)) (\(refund.day.iso))의 원 결제를 못 찾았습니다."), isBlocking: false))
        }
        if offset.difference != 0 {
            warnings.append(Warning(message: String(localized: "정리 후 잔액이 은행 기말잔액과 \(fmt(offset.difference)) 다릅니다."), isBlocking: true))
        }

        let entries = (account.transactions ?? []).filter { $0.kind == .expense }
            .map { LedgerEntry(id: $0.id, day: $0.day, amount: $0.amount, content: $0.content.isEmpty ? ($0.category?.name ?? "") : $0.content) }
        let firstDay = merged.firstDay ?? LocalDay(Date())
        // 명세서 시작 전 기록은 대조 대상이 아니다(이미 지난 기간). 끝난 뒤 기록은 '기간 밖'으로 보여 준다.
        let ledger = LedgerReconciler.reconcile(expenses: offset.expenses.map(\.row),
                                                ledger: entries.filter { $0.day >= firstDay.adding(days: -1) },
                                                minorUnits: currency.minorUnits, merchants: rules)
        return ReconcileReport(fileNames: statements.map(\.fileName).joined(separator: ", "), currency: currency,
                               warnings: warnings, isBlocked: false, offset: offset, ledger: ledger, references: seen)
    }
}

/// 검증 기록: 「11/13까지 17,116,711로 확인됨」을 남기고 다음엔 그 뒤부터 본다. 기기 설정에 계좌별로 둔다.
struct Checkpoint: Codable {
    var day: LocalDay
    var balance: Decimal

    private static func key(_ account: Account) -> String { "reconcile.checkpoint.\(account.id.uuidString)" }
    private static func refsKey(_ account: Account) -> String { "reconcile.refs.\(account.id.uuidString)" }

    static func load(_ account: Account) -> Checkpoint? {
        UserDefaults.standard.data(forKey: key(account)).flatMap { try? JSONDecoder().decode(Checkpoint.self, from: $0) }
    }

    static func knownReferences(_ account: Account) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: refsKey(account)) ?? [])
    }

    static func save(_ account: Account, _ checkpoint: Checkpoint, references: Set<String>) {
        UserDefaults.standard.set(try? JSONEncoder().encode(checkpoint), forKey: key(account))
        UserDefaults.standard.set(Array(references), forKey: refsKey(account))
    }
}

/// 가맹점 분류 사전 편집. 새 가맹점은 계속 생기므로 사용자가 고칠 수 있게 둔다.
struct MerchantRulesView: View {
    @AppStorage("merchantRules") private var data = Data()
    @State private var rules: [MerchantRule] = []
    @State private var editing: MerchantRule?

    static func load(_ data: Data) -> [MerchantRule] {
        (try? JSONDecoder().decode([MerchantRule].self, from: data)) ?? MerchantRule.defaults
    }

    var body: some View {
        List {
            Section {
                ForEach(rules) { rule in
                    Button { editing = rule } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.pattern).font(.callout.monospaced())
                            Text(rule.category + (rule.isCompanyExpenseCandidate ? " · " + String(localized: "경비 후보") : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { rules.remove(atOffsets: $0); persist() }
                .onMove { rules.move(fromOffsets: $0, toOffset: $1); persist() }
            } footer: {
                Text("위에서부터 처음 맞는 줄을 씁니다. '+'로 이으면 모두 들어 있어야 맞습니다(예: MOCA.,CORP + TID 31000010).")
            }
            Section {
                Button("기본값으로 되돌리기", role: .destructive) { rules = MerchantRule.defaults; persist() }
            }
        }
        .navigationTitle("가맹점 분류 사전")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = MerchantRule(pattern: "", category: "", isCompanyExpenseCandidate: false) } label: {
                    Label("추가", systemImage: "plus")
                }
            }
        }
        .onAppear { rules = Self.load(data) }
        .sheet(item: $editing) { rule in
            MerchantRuleEditor(rule: rule) { updated in
                if let index = rules.firstIndex(where: { $0.id == updated.id }) { rules[index] = updated } else { rules.insert(updated, at: 0) }
                persist()
            }
        }
    }

    private func persist() { data = (try? JSONEncoder().encode(rules)) ?? Data() }
}

private struct MerchantRuleEditor: View {
    @State var rule: MerchantRule
    let onSave: (MerchantRule) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("패턴 (은행 상세내용에 들어 있는 글자)", text: $rule.pattern)
                TextField("분류 이름", text: $rule.category)
                Toggle("회사 경비 후보 (교통·식대 등)", isOn: $rule.isCompanyExpenseCandidate)
            }
            .formStyle(.grouped)
            .navigationTitle("가맹점 규칙")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { onSave(rule); dismiss() }
                        .disabled(rule.pattern.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 240)
        #endif
    }
}
