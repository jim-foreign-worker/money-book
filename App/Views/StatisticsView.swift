import Charts
import MoneyBookCore
import SwiftData
import SwiftUI

/// 통계(F25): 모든 거래를 기준 통화로, 각 거래일의 환율로 환산해 합산한다.
struct StatisticsView: View {
    @Query private var transactions: [TransactionItem]
    @Query private var ledgers: [Ledger]
    @Query private var rateRecords: [ExchangeRateRecord]

    @State private var month = LocalDay(Date()).yearMonth
    @State private var kind: TransactionKind = .expense

    var body: some View {
        let calculator = StatisticsCalculator(baseCurrency: ledgers.baseCurrency, rates: rateRecords.table)
        let records = transactions.compactMap(\.record)
        let summary = calculator.summarize(records, in: month.days)
        let months = (0..<6).reversed().map { offset in (0..<offset).reduce(month) { m, _ in m.previous } }
        let trend = calculator.trend(records, months: months)
        let categories = summary.categories.filter { $0.kind == kind }

        List {
            Section {
                LabeledContent("수입") { AmountText(money: Money(summary.income, summary.baseCurrency), kind: .income) }
                LabeledContent("지출") { AmountText(money: Money(summary.expense, summary.baseCurrency), kind: .expense) }
                LabeledContent("합계") { AmountText(money: Money(summary.net, summary.baseCurrency)) }
            } footer: {
                Text("기준 통화 \(summary.baseCurrency.rawValue) · 거래마다 그날의 환율로 환산 · 이체 제외")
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
                    Text("이번 달 \(kind.title) 내역이 없습니다.").foregroundStyle(.secondary)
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
                            AmountText(money: Money(item.amount, summary.baseCurrency))
                                .frame(minWidth: 110, alignment: .trailing)
                        }
                    }
                }
            }

            Section("최근 6개월") {
                Chart(trend) { point in
                    BarMark(x: .value("월", "\(point.month.month)월"),
                            y: .value("지출", NSDecimalNumber(decimal: point.expense).doubleValue))
                        .foregroundStyle(.red.opacity(0.7))
                        .position(by: .value("구분", "지출"))
                    BarMark(x: .value("월", "\(point.month.month)월"),
                            y: .value("수입", NSDecimalNumber(decimal: point.income).doubleValue))
                        .foregroundStyle(.blue.opacity(0.7))
                        .position(by: .value("구분", "수입"))
                }
                .frame(height: 200)
            }
        }
        .navigationTitle("통계")
        .toolbar {
            ToolbarItem(placement: .principal) { MonthPicker(month: $month) }
        }
    }
}
