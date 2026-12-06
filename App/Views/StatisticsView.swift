import Charts
import MoneyBookCore
import SwiftData
import SwiftUI

/// 통계·리포트(F25): 월간 / 연간. 모든 거래를 기준 통화로, 각 거래일의 환율로 환산해 합산한다.
struct StatisticsView: View {
    enum Period: String, CaseIterable, Identifiable {
        case month, year
        var id: String { rawValue }
        var title: LocalizedStringKey { self == .month ? "월간" : "연간" }
    }

    @Query private var transactions: [TransactionItem]
    @Query private var ledgers: [Ledger]
    @Query private var rateRecords: [ExchangeRateRecord]

    @State private var period: Period = .month
    @State private var month = LocalDay(Date()).yearMonth
    @State private var year = LocalDay(Date()).year
    @State private var kind: TransactionKind = .expense

    var body: some View {
        let calculator = StatisticsCalculator(baseCurrency: ledgers.baseCurrency, rates: rateRecords.table)
        let records = transactions.compactMap(\.record)
        let range = period == .month ? month.days
            : YearMonth(year: year, month: 1).firstDay...YearMonth(year: year, month: 12).lastDay
        let summary = calculator.summarize(records, in: range)
        let months = period == .month
            ? (0..<6).reversed().map { offset in (0..<offset).reduce(month) { m, _ in m.previous } }
            : (1...12).map { YearMonth(year: year, month: $0) }
        let trend = calculator.trend(records, months: months)
        let categories = summary.categories.filter { $0.kind == kind }
        let base = summary.baseCurrency

        List {
            Section {
                Picker("기간", selection: $period) {
                    ForEach(Period.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("수입") { AmountText(money: Money(summary.income, base), kind: .income) }
                LabeledContent("지출") { AmountText(money: Money(summary.expense, base), kind: .expense) }
                LabeledContent("합계") { AmountText(money: Money(summary.net, base)) }
                if period == .year {
                    let counted = Decimal(monthsElapsed)
                    LabeledContent("월평균 지출") { AmountText(money: Money(summary.expense / counted, base), kind: .expense) }
                    LabeledContent("월평균 수입") { AmountText(money: Money(summary.income / counted, base), kind: .income) }
                    if summary.income > 0 {
                        LabeledContent("저축률") {
                            Text((NSDecimalNumber(decimal: summary.net / summary.income).doubleValue)
                                .formatted(.percent.precision(.fractionLength(1))))
                        }
                    }
                }
            } footer: {
                Text("기준 통화 \(base.rawValue) · 거래마다 그날의 환율로 환산 · 이체 제외")
            }

            if !summary.missingRates.isEmpty {
                Section("환율이 없어 빠진 거래") {
                    ForEach(summary.missingRates, id: \.self) { missing in
                        Text("\(missing.day.iso) · \(missing.currency.rawValue)")
                    }
                    Text("환율 화면에서 갱신하거나 직접 입력하세요.").font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section {
                Picker("구분", selection: $kind) {
                    Text("지출").tag(TransactionKind.expense)
                    Text("수입").tag(TransactionKind.income)
                }
                .pickerStyle(.segmented)

                if categories.isEmpty {
                    Text("이 기간 \(kind.localizedTitle) 내역이 없습니다.").foregroundStyle(.secondary)
                } else {
                    Chart(categories) { item in
                        SectorMark(angle: .value("금액", NSDecimalNumber(decimal: item.amount).doubleValue),
                                   innerRadius: .ratio(0.6))
                            .foregroundStyle(by: .value("분류", item.name))
                    }
                    .frame(height: 220)

                    ForEach(categories) { item in
                        HStack {
                            Text(item.name)
                            Spacer()
                            Text(item.share.formatted(.percent.precision(.fractionLength(1))))
                                .foregroundStyle(.secondary).monospacedDigit()
                            AmountText(money: Money(item.amount, base))
                                .frame(minWidth: 110, alignment: .trailing)
                        }
                    }
                }
            } header: {
                Text("분류별")
            }

            Section(period == .month ? "최근 6개월" : "월별") {
                Chart(trend) { point in
                    let label = point.month.firstDay.startDate().formatted(.dateTime.month(.abbreviated))
                    BarMark(x: .value("월", label), y: .value("지출", NSDecimalNumber(decimal: point.expense).doubleValue))
                        .foregroundStyle(.red.opacity(0.7))
                        .position(by: .value("구분", String(localized: "지출")))
                    BarMark(x: .value("월", label), y: .value("수입", NSDecimalNumber(decimal: point.income).doubleValue))
                        .foregroundStyle(.blue.opacity(0.7))
                        .position(by: .value("구분", String(localized: "수입")))
                }
                .frame(height: 220)
                if period == .year {
                    ForEach(trend.reversed(), id: \.month) { point in
                        HStack {
                            Text(point.month.firstDay.startDate().formatted(.dateTime.month(.wide)))
                            Spacer()
                            AmountText(money: Money(point.income, base), kind: .income).font(.caption)
                            AmountText(money: Money(point.expense, base), kind: .expense)
                                .frame(minWidth: 110, alignment: .trailing)
                        }
                    }
                }
            }
        }
        .navigationTitle("통계")
        .toolbar {
            ToolbarItem(placement: .principal) {
                if period == .month { MonthPicker(month: $month) } else { YearPicker(year: $year) }
            }
        }
    }

    /// 올해는 지난 달 수(이번 달 포함), 지난 해는 12.
    private var monthsElapsed: Int {
        let today = LocalDay(Date())
        if year < today.year { return 12 }
        if year > today.year { return 1 }
        return today.month
    }
}

extension TransactionKind {
    /// 앱 언어로 옮긴 이름(핵심 패키지의 title은 엑셀 열 값이라 한국어로 고정).
    var localizedTitle: String {
        switch self {
        case .expense: String(localized: "지출")
        case .income: String(localized: "수입")
        case .transfer: String(localized: "이체")
        }
    }
}
