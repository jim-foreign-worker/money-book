import MoneyBookCore
import SwiftData
import SwiftUI

/// 환율 화면: 오늘 적용 환율, 자동 갱신, 수동 입력(ECB가 고시하지 않는 VND 등).
struct ExchangeRatesView: View {
    @Environment(\.modelContext) private var context
    @Query private var accounts: [Account]
    @Query private var ledgers: [Ledger]
    @Query(sort: \ExchangeRateRecord.dayNumber, order: .reverse) private var rateRecords: [ExchangeRateRecord]
    @AppStorage("lastRateSyncDay") private var lastRateSyncDay = ""

    @State private var isSyncing = false
    @State private var message: String?
    @State private var isAddingManual = false

    var body: some View {
        let base = ledgers.baseCurrency
        let table = rateRecords.table
        let today = LocalDay(Date())
        let currencies = Set(accounts.map(\.currency)).subtracting([base]).sorted()

        List {
            Section {
                ForEach(currencies, id: \.self) { currency in
                    let applied = table.rate(from: currency, to: base, on: today)
                    let unit = applied.map { Self.displayUnit(rate: $0.rate) } ?? 1
                    HStack {
                        Text(verbatim: "\(unit.formatted()) \(currency.rawValue)")
                        Spacer()
                        if let applied {
                            VStack(alignment: .trailing) {
                                Text(Money(applied.rate * Decimal(unit), base).formatted()).monospacedDigit()
                                Text(detail(applied)).font(.caption).foregroundStyle(.secondary)
                            }
                        } else {
                            Text("환율 없음").foregroundStyle(.orange)
                        }
                    }
                }
                if currencies.isEmpty {
                    Text("기준 통화(\(base.rawValue))와 다른 통화의 계좌가 없습니다.").foregroundStyle(.secondary)
                }
            } header: {
                Text("오늘 적용 환율 → \(base.rawValue)")
            } footer: {
                Text("출처: \(FrankfurterProvider().name), ECB가 고시하지 않는 통화(VND 등)는 \(CurrencyAPIProvider().name). 주말·공휴일은 직전 고시일 환율을 씁니다.")
            }

            Section {
                Button {
                    Task { await sync() }
                } label: {
                    HStack {
                        Label("지금 갱신", systemImage: "arrow.clockwise")
                        if isSyncing { Spacer(); ProgressView() }
                    }
                }
                .disabled(isSyncing)
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                if !lastRateSyncDay.isEmpty {
                    LabeledContent("마지막 자동 갱신", value: lastRateSyncDay)
                }
            }

            Section("직접 입력한 환율") {
                ForEach(rateRecords.filter(\.isManual)) { record in
                    if let rate = record.rate {
                        LabeledContent("\(rate.day.iso) · 1 \(rate.base.rawValue)",
                                       value: "\(DecimalText.encode(rate.rate)) \(rate.quote.rawValue)")
                    }
                }
                .onDelete { offsets in
                    let manual = rateRecords.filter(\.isManual)
                    for index in offsets { context.delete(manual[index]) }
                    try? context.save()
                }
                Button { isAddingManual = true } label: { Label("환율 직접 입력", systemImage: "plus") }
            }
        }
        .navigationTitle("환율")
        .sheet(isPresented: $isAddingManual) { ManualRateEditor(defaultQuote: base) }
    }

    /// 1 VND = 0.05 KRW처럼 반올림하면 0이 되는 환율은 10배씩 키운 단위(1,000 VND = ₩51)로 보여 준다.
    static func displayUnit(rate: Decimal) -> Int {
        var unit = 1
        while rate * Decimal(unit) < 10 && unit < 1_000_000 { unit *= 10 }
        return unit
    }

    private func detail(_ applied: AppliedRate) -> String {
        var parts: [String] = []
        if let day = applied.publishedDay { parts.append("\(day.iso) 고시") }
        if applied.isManual { parts.append("직접 입력") }
        if applied.isCross { parts.append("교차(\(applied.path.map(\.rawValue).joined(separator: "→")))") }
        return parts.joined(separator: " · ")
    }

    private func sync() async {
        isSyncing = true
        defer { isSyncing = false }
        do {
            let result = try await RateSyncService.sync(context: context)
            lastRateSyncDay = LocalDay(Date()).iso
            var text = "새 환율 \(result.inserted)건을 받았습니다."
            if !result.unsupported.isEmpty {
                text += " \(result.unsupported.map(\.rawValue).joined(separator: ", "))는 출처가 고시하지 않아 직접 입력해야 합니다."
            }
            message = text
        } catch {
            message = "갱신하지 못했습니다: \(error.localizedDescription)"
        }
    }
}

struct ManualRateEditor: View {
    let defaultQuote: CurrencyCode

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var base: CurrencyCode = .vnd
    @State private var quote: CurrencyCode = .krw
    @State private var rateText = ""

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("고시일", selection: $date, displayedComponents: .date)
                CurrencyPicker(title: "1 단위 통화", selection: $base)
                CurrencyPicker(title: "환산 통화", selection: $quote)
                TextField("환율 (1 \(base.rawValue) = ? \(quote.rawValue))", text: $rateText)
                Text("같은 날짜에는 직접 입력한 환율이 자동 환율보다 우선합니다. 이후 날짜는 새 고시가 나올 때까지 이 값을 씁니다(최대 14일).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .navigationTitle("환율 직접 입력")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장", action: save).disabled(rate == nil || base == quote)
                }
            }
            .onAppear { quote = defaultQuote }
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 300)
        #endif
    }

    private var rate: Decimal? { DecimalText.parseAmount(rateText).flatMap { $0 > 0 ? $0 : nil } }

    private func save() {
        guard let rate else { return }
        let value = ExchangeRate(day: LocalDay(date), base: base, quote: quote, rate: rate, source: .manual)
        context.insert(ExchangeRateRecord(rate: value, source: "manual"))
        try? context.save()
        dismiss()
    }
}
