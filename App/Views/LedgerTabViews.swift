import MoneyBookCore
import SwiftData
import SwiftUI

/// 통화 기호 없이 짧게(달력 칸용). KRW·VND는 소수 없음.
func compactNumber(_ amount: Decimal, _ currency: CurrencyCode) -> String {
    NSDecimalNumber(decimal: amount.rounded(scale: currency.minorUnits)).doubleValue
        .formatted(.number.precision(.fractionLength(0...currency.minorUnits)))
}

/// 날짜별 수입·지출 합계(기준 통화, 그날 환율).
struct DayTotals {
    var income: Decimal = 0
    var expense: Decimal = 0
    var net: Decimal { income - expense }

    static func make(_ items: [TransactionItem], calculator: StatisticsCalculator) -> [Int: DayTotals] {
        var result: [Int: DayTotals] = [:]
        for item in items where item.kind != .transfer {
            guard let record = item.record, let converted = calculator.convert(record) else { continue }
            if item.kind == .income { result[item.dayNumber, default: DayTotals()].income += converted.converted.amount }
            else { result[item.dayNumber, default: DayTotals()].expense += converted.converted.amount }
        }
        return result
    }
}

// MARK: - 달력

/// 한 달 달력. 칸마다 수입(파랑)·지출(빨강)·합계(둘 다 있을 때). 일요일 시작.
struct CalendarSection: View {
    let month: YearMonth
    let items: [TransactionItem]
    let calculator: StatisticsCalculator
    @Binding var selectedDay: LocalDay?

    private static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 1
        return calendar
    }

    var body: some View {
        let totals = DayTotals.make(items, calculator: calculator)
        let base = calculator.baseCurrency
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        Section {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { index, symbol in
                    Text(symbol).font(.caption2).frame(maxWidth: .infinity).padding(.vertical, 4)
                        .foregroundStyle(index == 0 ? .red : index == 6 ? .blue : .secondary)
                }
                ForEach(cells, id: \.self) { day in
                    cell(day, totals: day.flatMap { totals[$0.dayNumber] }, base: base)
                }
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
        }
    }

    private var weekdaySymbols: [String] {
        let formatter = DateFormatter()
        formatter.locale = .current
        return formatter.veryShortStandaloneWeekdaySymbols ?? ["S", "M", "T", "W", "T", "F", "S"]
    }

    /// 1일 앞의 빈칸 + 그달 날짜.
    private var cells: [LocalDay?] {
        let weekday = Self.gregorian.component(.weekday, from: month.firstDay.startDate(calendar: Self.gregorian))
        let leading = Array<LocalDay?>(repeating: nil, count: weekday - 1)
        var days: [LocalDay?] = []
        var day = month.firstDay
        while day <= month.lastDay { days.append(day); day = day.adding(days: 1) }
        return leading + days
    }

    @ViewBuilder
    private func cell(_ day: LocalDay?, totals: DayTotals?, base: CurrencyCode) -> some View {
        if let day {
            let weekday = Self.gregorian.component(.weekday, from: day.startDate(calendar: Self.gregorian))
            let isToday = day == LocalDay(Date())
            let isSelected = day == selectedDay
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(day.day)")
                    .font(.caption.weight(isToday ? .bold : .regular))
                    .foregroundStyle(weekday == 1 ? .red : weekday == 7 ? .blue : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                if let totals {
                    if totals.income > 0 { Text(compactNumber(totals.income, base)).foregroundStyle(.blue) }
                    if totals.expense > 0 { Text(compactNumber(totals.expense, base)).foregroundStyle(.red) }
                    if totals.income > 0 && totals.expense > 0 { Text(compactNumber(totals.net, base)) }
                }
            }
            .font(.system(size: 10).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(3)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .top)
            .background(isSelected ? Color.accentColor.opacity(0.15) : .clear)
            .overlay(Rectangle().stroke(Color.secondary.opacity(0.15), lineWidth: 0.5))
            .contentShape(Rectangle())
            .onTapGesture { selectedDay = isSelected ? nil : day }
            .accessibilityAddTraits(.isButton)
        } else {
            Color.clear.frame(minHeight: 64)
        }
    }
}

// MARK: - 월별

/// 그해 12개월 수입·지출·합계. 누르면 그달 일일 목록으로.
struct MonthlySection: View {
    let year: Int
    let items: [TransactionItem]
    let calculator: StatisticsCalculator
    let onPick: (YearMonth) -> Void

    var body: some View {
        let records = items.compactMap(\.record)
        let base = calculator.baseCurrency
        Section {
            ForEach((1...12).reversed(), id: \.self) { number in
                let month = YearMonth(year: year, month: number)
                let summary = calculator.summarize(records, in: month.days)
                Button { onPick(month) } label: {
                    HStack {
                        Text(month.firstDay.startDate().formatted(.dateTime.month(.abbreviated)))
                            .frame(width: 56, alignment: .leading)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            AmountText(money: Money(summary.income, base), kind: .income).font(.caption)
                            AmountText(money: Money(summary.expense, base), kind: .expense).font(.caption)
                            AmountText(money: Money(summary.net, base)).font(.caption.bold())
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(summary.transactionCount == 0 ? 0.4 : 1)
            }
        }
    }
}

// MARK: - 요약

/// 이번 달 지출을 계좌 종류별로(현금·은행 / 카드 / 체크카드), 그리고 예산 진행 상황.
struct SummarySections: View {
    let month: YearMonth
    /// 필터·검색을 거친 그달 거래(계좌 종류별 지출).
    let items: [TransactionItem]
    /// 필터·검색과 무관한 그달 전체 거래(예산). 저장할 때의 예산 경고와 같은 기준이다.
    let budgetItems: [TransactionItem]
    let calculator: StatisticsCalculator
    @Query private var budgets: [Budget]
    @Query(sort: \CategoryItem.sortOrder) private var categories: [CategoryItem]

    var body: some View {
        let base = calculator.baseCurrency
        let summary = calculator.summarize(budgetItems.compactMap(\.record), in: month.days)
        Section {
            ForEach(spendingByGroup, id: \.name) { row in
                LabeledContent(row.name) { AmountText(money: Money(row.amount, base)) }
            }
            if spendingByGroup.isEmpty { Text("이번 달 지출이 없습니다").foregroundStyle(.secondary) }
        } header: {
            Label("자산", systemImage: "creditcard")
        }

        Section {
            if let total = budgets.amount(for: month, category: nil) {
                BudgetProgressRow(title: String(localized: "전체 예산 (분류별 합계)"),
                                  check: BudgetCheck(budget: total, spent: summary.expense), currency: base)
            } else {
                Text("예산이 없습니다. 분류별 예산을 정하면 넘을 때 알려 드립니다.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(categories.filter { $0.parent == nil && $0.kind == .expense }) { category in
                if let amount = budgets.amount(for: month, category: category) {
                    let spent = summary.categories.first { $0.kind == .expense && $0.name == category.name }?.amount ?? 0
                    BudgetProgressRow(title: category.name, check: BudgetCheck(budget: amount, spent: spent), currency: base)
                }
            }
            NavigationLink { BudgetView() } label: { Label("예산 설정", systemImage: "slider.horizontal.3") }
        } header: {
            Label("예산", systemImage: "chart.bar.doc.horizontal")
        } footer: {
            if budgets.amount(for: month, category: nil) != nil {
                Text("예산은 필터·검색과 상관없이 그달 전체 지출로 계산합니다.")
            }
        }
    }

    private var spendingByGroup: [(name: String, amount: Decimal)] {
        var totals: [String: Decimal] = [:]
        var order: [String] = []
        for item in items where item.kind == .expense {
            guard let record = item.record, let converted = calculator.convert(record) else { continue }
            let name = (item.account?.kind ?? .bank).spendingGroup
            if totals[name] == nil { order.append(name) }
            totals[name, default: 0] += converted.converted.amount
        }
        return order.sorted().map { ($0, totals[$0] ?? 0) }
    }
}

/// 예산 막대: 이름 · 사용 / 예산 · % · 남은 금액(넘으면 빨강).
struct BudgetProgressRow: View {
    let title: String
    let check: BudgetCheck
    let currency: CurrencyCode

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(check.ratio.formatted(.percent.precision(.fractionLength(0))))
                    .font(.subheadline.bold()).foregroundStyle(color)
            }
            ProgressView(value: min(check.ratio, 1)).tint(color)
            HStack {
                Text("\(Money(check.spent, currency).formatted()) / \(Money(check.budget, currency).formatted())")
                Spacer()
                if check.level == .over {
                    Text("\(Money(-check.remaining, currency).formatted()) 초과").foregroundStyle(.red)
                } else {
                    Text("\(Money(check.remaining, currency).formatted()) 남음")
                }
            }
            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 2)
    }

    private var color: Color {
        switch check.level {
        case .ok: .green
        case .near: .orange
        case .over: .red
        }
    }
}
