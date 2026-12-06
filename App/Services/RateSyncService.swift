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

    /// 기본 출처: ECB(Frankfurter)를 먼저 쓰고, ECB가 고시하지 않는 통화(VND 등)는 Currency API로 채운다.
    static let defaultProviders: [any ExchangeRateProvider] = [FrankfurterProvider(), CurrencyAPIProvider()]

    static func sync(context: ModelContext, providers: [any ExchangeRateProvider] = defaultProviders,
                     today: LocalDay = LocalDay(Date())) async throws -> Result {
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let ledgers = try context.fetch(FetchDescriptor<Ledger>())
        var remaining = Set(accounts.map(\.currency))
        remaining.insert(ledgers.baseCurrency)

        var earliest = FetchDescriptor<TransactionItem>(sortBy: [SortDescriptor(\.dayNumber)])
        earliest.fetchLimit = 1
        let earliestDay = try context.fetch(earliest).first?.day
        let existing = try context.fetch(FetchDescriptor<ExchangeRateRecord>(predicate: #Predicate { !$0.isManual }))
        var stored = Set(existing.map { key($0.dayNumber, $0.baseCode, $0.quoteCode) })

        var inserted = 0
        var firstError: Error?
        for provider in providers {
            remaining.remove(provider.baseCurrency)
            let symbols = remaining.filter { provider.supportedCurrencies?.contains($0) ?? true }
            guard !symbols.isEmpty else { continue }
            remaining.subtract(symbols)

            var needed = RateSyncPlanner.neededRange(earliestTransaction: earliestDay, today: today)
            if let first = provider.earliestDay {
                guard first <= needed.upperBound else { continue }
                needed = max(first, needed.lowerBound)...needed.upperBound
            }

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

            // 한 출처가 실패해도 다른 출처의 환율은 저장한다.
            do {
                for (range, wanted) in requests {
                    for rate in try await provider.fetchRates(from: range.lowerBound, to: range.upperBound, symbols: wanted) {
                        let k = key(rate.day.dayNumber, rate.base.rawValue, rate.quote.rawValue)
                        guard !stored.contains(k) else { continue }
                        stored.insert(k)
                        context.insert(ExchangeRateRecord(rate: rate, source: provider.name))
                        inserted += 1
                    }
                }
            } catch {
                firstError = firstError ?? error
            }
        }
        try context.save()
        if inserted == 0, let firstError { throw firstError }
        return Result(inserted: inserted, unsupported: remaining.sorted())
    }

    private static func key(_ day: Int, _ base: String, _ quote: String) -> String { "\(day)|\(base)|\(quote)" }
}
