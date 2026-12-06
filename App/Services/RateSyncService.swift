import Foundation
import MoneyBookCore
import SwiftData

/// 환율 자동 갱신(F24). 앱을 열 때 하루 한 번, 또는 사용자가 '지금 갱신'을 누를 때.
@MainActor
enum RateSyncService {
    struct Result {
        var inserted: Int
        /// 출처가 지원하지 않아 수동 입력이 필요한 통화.
        var unsupported: [CurrencyCode]
    }

    static func sync(context: ModelContext, provider: some ExchangeRateProvider = FrankfurterProvider(),
                     today: LocalDay = LocalDay(Date())) async throws -> Result {
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let ledgers = try context.fetch(FetchDescriptor<Ledger>())
        var currencies = Set(accounts.map(\.currency))
        currencies.insert(ledgers.baseCurrency)
        currencies.remove(provider.baseCurrency)

        let supported = provider.supportedCurrencies
        let symbols = currencies.filter { supported?.contains($0) ?? true }
        let unsupported = currencies.subtracting(symbols).sorted()

        var earliest = FetchDescriptor<TransactionItem>(sortBy: [SortDescriptor(\.dayNumber)])
        earliest.fetchLimit = 1
        let earliestDay = try context.fetch(earliest).first?.day
        let needed = RateSyncPlanner.neededRange(earliestTransaction: earliestDay, today: today)

        let existing = try context.fetch(FetchDescriptor<ExchangeRateRecord>(predicate: #Predicate { !$0.isManual }))
        var stored = Set(existing.map { key($0.dayNumber, $0.baseCode, $0.quoteCode) })

        // 통화마다 이미 받은 구간이 다르므로(나중에 추가한 통화) 통화별로 빠진 구간을 구해 묶어서 요청한다.
        var requests: [ClosedRange<LocalDay>: [CurrencyCode]] = [:]
        for symbol in symbols {
            let days = existing.filter { $0.baseCode == provider.baseCurrency.rawValue && $0.quoteCode == symbol.rawValue }
                .map(\.dayNumber)
            let covered = days.min().flatMap { low in days.max().map { LocalDay(dayNumber: low)...LocalDay(dayNumber: $0) } }
            for range in RateSyncPlanner.missingRanges(covered: covered, needed: needed) {
                requests[range, default: []].append(symbol)
            }
        }

        var inserted = 0
        for (range, wanted) in requests {
            for rate in try await provider.fetchRates(from: range.lowerBound, to: range.upperBound, symbols: wanted) {
                let k = key(rate.day.dayNumber, rate.base.rawValue, rate.quote.rawValue)
                guard !stored.contains(k) else { continue }
                stored.insert(k)
                context.insert(ExchangeRateRecord(rate: rate, source: provider.name))
                inserted += 1
            }
        }
        try context.save()
        return Result(inserted: inserted, unsupported: unsupported)
    }

    private static func key(_ day: Int, _ base: String, _ quote: String) -> String { "\(day)|\(base)|\(quote)" }
}
