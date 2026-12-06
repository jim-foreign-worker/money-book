import MoneyBookCore
import SwiftData
import SwiftUI

/// 고정 지출·수입 목록(보험료, 월세, 통신비, 월급 등).
struct RecurringRulesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \RecurringRule.dayOfMonth) private var rules: [RecurringRule]
    @State private var editing: RecurringRule?
    @State private var isCreating = false

    var body: some View {
        let today = LocalDay(Date())
        List {
            Section {
                ForEach(rules) { rule in
                    Button { editing = rule } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.content.isEmpty ? (rule.category?.name ?? String(localized: "고정 지출")) : rule.content)
                                Text(subtitle(rule, today: today)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            AmountText(money: Money(rule.amount, rule.account?.currency ?? .krw), kind: rule.kind)
                        }
                        .contentShape(Rectangle())
                        .opacity(rule.isActive ? 1 : 0.5)
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { offsets in
                    for index in offsets { context.delete(rules[index]) }
                    try? context.save()
                }
            } footer: {
                Text("매월 정한 날이 되면 거래가 자동으로 기록됩니다. 앱을 며칠 안 열었다면 다음에 열 때 밀린 달까지 채웁니다. 규칙을 지워도 이미 기록된 거래는 남습니다.")
            }
        }
        .overlay {
            if rules.isEmpty {
                ContentUnavailableView("고정 지출이 없습니다", systemImage: "repeat",
                                       description: Text("보험료·월세·통신비처럼 매달 나가는 돈을 등록하세요."))
            }
        }
        .navigationTitle("고정 지출·수입")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { isCreating = true } label: { Label("추가", systemImage: "plus") }
            }
        }
        .sheet(isPresented: $isCreating) { RecurringRuleEditorView(rule: nil) }
        .sheet(item: $editing) { RecurringRuleEditorView(rule: $0) }
    }

    private func subtitle(_ rule: RecurringRule, today: LocalDay) -> String {
        let account = rule.account?.name ?? String(localized: "계좌 없음")
        guard rule.isActive else { return String(localized: "매월 \(rule.dayOfMonth)일 · \(account) · 중지됨") }
        let next = rule.schedule.nextOccurrence(onOrAfter: today.adding(days: 1)).map(\.iso) ?? String(localized: "종료")
        return String(localized: "매월 \(rule.dayOfMonth)일 · \(account) · 다음 \(next)")
    }
}

struct RecurringRuleEditorView: View {
    let rule: RecurringRule?
    /// 거래 입력 화면에서 '매월 반복'으로 만들 때 미리 채울 값.
    var template: TransactionItem? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \CategoryItem.sortOrder) private var categories: [CategoryItem]

    @State private var kind: TransactionKind = .expense
    @State private var content = ""
    @State private var amountText = ""
    @State private var dayOfMonth = 1
    @State private var start = Date()
    @State private var hasEnd = false
    @State private var end = Date()
    @State private var account: Account?
    @State private var category: CategoryItem?
    @State private var isActive = true
    @State private var recordThisMonth = true
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Picker("구분", selection: $kind) {
                    Text("지출").tag(TransactionKind.expense)
                    Text("수입").tag(TransactionKind.income)
                }
                .pickerStyle(.segmented)
                Section {
                    TextField("내용 (예: 실손보험료)", text: $content)
                    HStack {
                        TextField("금액", text: $amountText)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Text(account?.currency.rawValue ?? "").foregroundStyle(.secondary)
                    }
                    Picker("매월", selection: $dayOfMonth) {
                        ForEach(1...31, id: \.self) { Text("\($0)일").tag($0) }
                    }
                    Picker("계좌", selection: $account) {
                        Text("선택").tag(nil as Account?)
                        ForEach(accounts.filter { !$0.isHidden }) { Text("\($0.name) (\($0.currency.rawValue))").tag(Optional($0)) }
                    }
                    Picker("분류", selection: $category) {
                        Text("미분류").tag(nil as CategoryItem?)
                        ForEach(categories.filter { $0.parent == nil && $0.kind == kind }) { Text($0.name).tag(Optional($0)) }
                    }
                } footer: {
                    if dayOfMonth > 28 { Text("그 달에 \(dayOfMonth)일이 없으면 마지막 날에 기록합니다.") }
                }
                Section {
                    DatePicker("시작", selection: $start, displayedComponents: .date)
                    Toggle("종료일", isOn: $hasEnd)
                    if hasEnd { DatePicker("종료", selection: $end, displayedComponents: .date) }
                    if rule != nil { Toggle("사용", isOn: $isActive) }
                    if rule == nil, template == nil, startMonthDayPassed {
                        Toggle("이번 달 것도 지금 기록", isOn: $recordThisMonth)
                    }
                }
                if let rule {
                    Section {
                        Button("규칙 삭제", role: .destructive) {
                            context.delete(rule)
                            try? context.save()
                            dismiss()
                        }
                    } footer: {
                        Text("이미 기록된 거래는 지워지지 않습니다.")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(rule == nil ? "고정 지출 추가" : "고정 지출 수정")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("저장", action: save).disabled(!isValid) }
            }
            .onAppear(perform: load)
            .onChange(of: kind) { _, _ in if category?.kind != kind { category = nil } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    private var amount: Decimal? { DecimalText.parseAmount(amountText).map { abs($0) } }
    private var isValid: Bool { (amount ?? 0) > 0 && account != nil }

    /// 시작 달의 기록일이 이미 지났는지(지났으면 이번 달 것을 바로 기록할지 묻는다).
    private var startMonthDayPassed: Bool {
        let s = LocalDay(start)
        let first = MonthlySchedule(dayOfMonth: dayOfMonth, start: s).day(in: s.yearMonth)
        return first < s && s.yearMonth == LocalDay(Date()).yearMonth
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let rule {
            kind = rule.kind
            content = rule.content
            amountText = DecimalText.encode(rule.amount)
            dayOfMonth = rule.dayOfMonth
            start = LocalDay(dayNumber: rule.startDayNumber).startDate()
            hasEnd = rule.endDayNumber != nil
            end = rule.endDayNumber.map { LocalDay(dayNumber: $0).startDate() } ?? Date()
            account = rule.account
            category = rule.category
            isActive = rule.isActive
        } else if let template {
            kind = template.kind
            content = template.content
            amountText = DecimalText.encode(template.amount)
            dayOfMonth = template.day.day
            start = template.day.startDate()
            account = template.account
            category = template.category
        } else {
            dayOfMonth = LocalDay(Date()).day
            account = accounts.first { !$0.isHidden }
        }
    }

    private func save() {
        guard let amount, let account else { return }
        let startDay = LocalDay(start)
        let target = rule ?? RecurringRule(content: "", kind: kind, amount: amount, dayOfMonth: dayOfMonth,
                                           start: startDay, account: account)
        let scheduleChanged = rule != nil && (rule!.dayOfMonth != dayOfMonth || rule!.startDayNumber != startDay.dayNumber)
        target.kind = kind
        target.content = content.trimmingCharacters(in: .whitespaces)
        target.amount = amount
        target.dayOfMonth = dayOfMonth
        target.startDayNumber = startDay.dayNumber
        target.endDayNumber = hasEnd ? LocalDay(end).dayNumber : nil
        target.account = account
        target.category = category
        target.isActive = isActive
        let today = LocalDay(Date())
        if rule == nil {
            context.insert(target)
            if let template {
                // 방금 입력한 거래가 이번 회차다. 다음 달부터 만든다.
                target.lastGeneratedDayNumber = template.day.dayNumber
                template.recurringKey = target.key(for: template.day)
            } else if startMonthDayPassed && !recordThisMonth {
                target.lastGeneratedDayNumber = today.dayNumber
            } else if startMonthDayPassed && recordThisMonth {
                // 시작일보다 앞선 이번 달 기록일도 포함한다.
                target.startDayNumber = startDay.yearMonth.firstDay.dayNumber
            }
        } else if scheduleChanged {
            // 날짜를 바꿔도 지난 달을 다시 만들지 않는다.
            target.lastGeneratedDayNumber = max(target.lastGeneratedDayNumber, today.dayNumber)
        }
        try? context.save()
        RecurringService.generateDue(context: context)
        dismiss()
    }
}
