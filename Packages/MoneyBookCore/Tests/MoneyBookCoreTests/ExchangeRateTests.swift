import Foundation
import Testing
@testable import MoneyBookCore

private func day(_ iso: String) -> LocalDay { LocalDay(iso: iso)! }
private func dec(_ s: String) -> Decimal { Decimal(string: s)! }

/// 2024-01-05(금), 2024-01-08(월) ECB 고시를 흉내 낸 표. 주말은 고시가 없다.
private func ecbTable() -> ExchangeRateTable {
    ExchangeRateTable(rates: [
        ExchangeRate(day: day("2024-01-05"), base: .eur, quote: .usd, rate: dec("1.0921")),
        ExchangeRate(day: day("2024-01-05"), base: .eur, quote: .krw, rate: dec("1437.53")),
        ExchangeRate(day: day("2024-01-08"), base: .eur, quote: .usd, rate: dec("1.0946")),
        ExchangeRate(day: day("2024-01-08"), base: .eur, quote: .krw, rate: dec("1441.10")),
    ])
}

@Suite struct ExchangeRateTableTests {
    @Test func sameCurrencyIsIdentity() {
        let applied = ecbTable().rate(from: .krw, to: .krw, on: day("2024-01-06"))!
        #expect(applied.rate == 1)
        #expect(applied.publishedDay == nil)
    }

    @Test func directRateOnPublishedDay() {
        let applied = ecbTable().rate(from: .eur, to: .krw, on: day("2024-01-08"))!
        #expect(applied.rate == dec("1441.10"))
        #expect(applied.publishedDay == day("2024-01-08"))
        #expect(!applied.isCross)
    }

    @Test func weekendFallsBackToPreviousBusinessDay() {
        let table = ecbTable()
        #expect(table.rate(from: .eur, to: .krw, on: day("2024-01-06"))?.publishedDay == day("2024-01-05"))
        #expect(table.rate(from: .eur, to: .krw, on: day("2024-01-07"))?.rate == dec("1437.53"))
    }

    @Test func noRateBeforeFirstPublication() {
        #expect(ecbTable().rate(from: .eur, to: .krw, on: day("2024-01-04")) == nil)
    }

    @Test func lookbackLimit() {
        let table = ecbTable()
        #expect(table.rate(from: .eur, to: .krw, on: day("2024-01-22")) != nil)  // 14일
        #expect(table.rate(from: .eur, to: .krw, on: day("2024-01-23")) == nil)  // 15일
    }

    @Test func inverseRate() {
        let applied = ecbTable().rate(from: .krw, to: .eur, on: day("2024-01-08"))!
        #expect(applied.rate == 1 / dec("1441.10"))
    }

    @Test func crossRateViaEUR() {
        let applied = ecbTable().rate(from: .usd, to: .krw, on: day("2024-01-08"))!
        #expect(applied.path == [.usd, .eur, .krw])
        #expect(applied.publishedDay == day("2024-01-08"))
        // 1441.10 / 1.0946 = 1316.5539...
        #expect(applied.rate.rounded(scale: 4) == dec("1316.5540"))
    }

    @Test func crossUsesOlderOfTwoPublishedDays() {
        var table = ecbTable()
        table.insert(ExchangeRate(day: day("2024-01-09"), base: .eur, quote: .krw, rate: dec("1450")))
        let applied = table.rate(from: .usd, to: .krw, on: day("2024-01-09"))!
        #expect(applied.publishedDay == day("2024-01-08"))
        #expect(applied.rate == 1 / dec("1.0946") * dec("1450"))
    }

    @Test func manualRateWinsOnSameDay() {
        var table = ecbTable()
        table.insert(ExchangeRate(day: day("2024-01-08"), base: .eur, quote: .krw, rate: dec("1500"), source: .manual))
        let applied = table.rate(from: .eur, to: .krw, on: day("2024-01-08"))!
        #expect(applied.rate == dec("1500"))
        #expect(applied.isManual)
    }

    @Test func newerProviderRateBeatsOlderManualRate() {
        var table = ecbTable()
        table.insert(ExchangeRate(day: day("2024-01-05"), base: .eur, quote: .krw, rate: dec("1500"), source: .manual))
        #expect(table.rate(from: .eur, to: .krw, on: day("2024-01-08"))?.rate == dec("1441.10"))
        #expect(table.rate(from: .eur, to: .krw, on: day("2024-01-06"))?.rate == dec("1500"))
    }

    @Test func manualDirectRateForUnsupportedCurrency() {
        // ECB가 고시하지 않는 VND: KRW→VND를 직접 입력하면 VND→USD 같은 교차도 계산된다.
        var table = ecbTable()
        table.insert(ExchangeRate(day: day("2024-01-08"), base: .krw, quote: .vnd, rate: dec("18.5"), source: .manual))
        #expect(table.rate(from: .vnd, to: .krw, on: day("2024-01-10"))?.rate == 1 / dec("18.5"))
        #expect(table.rate(from: .vnd, to: .eur, on: day("2024-01-08")) == nil)  // KRW는 피벗이 아님
        table.pivots = [.eur, .usd, .krw]
        #expect(table.rate(from: .vnd, to: .eur, on: day("2024-01-08")) != nil)
    }

    @Test func insertOverwritesSameDaySameSource() {
        var table = ecbTable()
        table.insert(ExchangeRate(day: day("2024-01-08"), base: .eur, quote: .krw, rate: dec("1442")))
        #expect(table.rate(from: .eur, to: .krw, on: day("2024-01-08"))?.rate == dec("1442"))
    }
}

@Suite struct FrankfurterTests {
    @Test func parsesRangeResponse() throws {
        let json = """
            {"amount":1.0,"base":"EUR","start_date":"2024-01-05","end_date":"2024-01-08",
             "rates":{"2024-01-05":{"KRW":1437.53,"USD":1.0921},"2024-01-08":{"KRW":1441.1,"USD":1.0946}}}
            """
        let rates = try FrankfurterProvider.parse(Data(json.utf8))
        #expect(rates.count == 4)
        #expect(rates.first == ExchangeRate(day: day("2024-01-05"), base: .eur, quote: .krw, rate: dec("1437.53")))
        #expect(rates.last?.rate == dec("1.0946"))
    }

    @Test func requestURL() {
        let url = FrankfurterProvider().requestURL(from: day("2024-01-01"), to: day("2024-01-31"), symbols: [.usd, .krw])
        #expect(url.absoluteString == "https://api.frankfurter.dev/v1/2024-01-01..2024-01-31?from=EUR&to=KRW,USD")
    }

    @Test func rejectsGarbage() {
        #expect(throws: ExchangeRateProviderError.unreadable) {
            try FrankfurterProvider.parse(Data("{\"message\":\"not found\"}".utf8))
        }
    }
}

@Suite struct RateSyncPlannerTests {
    @Test func nothingCovered() {
        let needed = day("2024-01-01")...day("2024-01-31")
        #expect(RateSyncPlanner.missingRanges(covered: nil, needed: needed) == [needed])
    }

    @Test func extendsBothSides() {
        let ranges = RateSyncPlanner.missingRanges(covered: day("2024-01-10")...day("2024-01-20"),
                                                   needed: day("2024-01-01")...day("2024-01-31"))
        #expect(ranges == [day("2024-01-01")...day("2024-01-09"), day("2024-01-21")...day("2024-01-31")])
    }

    @Test func fullyCovered() {
        #expect(RateSyncPlanner.missingRanges(covered: day("2024-01-01")...day("2024-02-01"),
                                              needed: day("2024-01-05")...day("2024-01-31")).isEmpty)
    }

    @Test func neededRangeHasPadding() {
        let range = RateSyncPlanner.neededRange(earliestTransaction: day("2024-03-01"), today: day("2024-03-10"))
        #expect(range == day("2024-02-23")...day("2024-03-10"))
    }
}

@Suite struct CurrencyAPIProviderTests {
    @Test func parsesWantedQuotesOnly() throws {
        let json = #"{"date":"2026-12-01","eur":{"vnd":28250.72843971,"krw":1442.49576157,"btc":0.0000101,"usd":1.05}}"#
        let rates = try CurrencyAPIProvider.parse(Data(json.utf8), base: .eur, wanted: [.vnd, .krw])
        #expect(rates.count == 2)
        #expect(rates.allSatisfy { $0.day.iso == "2026-12-01" && $0.base == .eur })
        #expect(rates.first { $0.quote == .vnd }?.rate == Decimal(string: "28250.72843971"))
    }

    @Test func rejectsGarbage() {
        #expect(throws: (any Error).self) { try CurrencyAPIProvider.parse(Data("nope".utf8), base: .eur, wanted: [.vnd]) }
    }

    @Test func urlsAndEarliestDay() {
        let provider = CurrencyAPIProvider()
        let urls = provider.requestURLs(for: LocalDay(iso: "2026-12-01")!)
        #expect(urls[0].absoluteString == "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@2026-12-01/v1/currencies/eur.min.json")
        #expect(urls[1].host == "2026-12-01.currency-api.pages.dev")
        #expect(provider.earliestDay?.iso == "2024-03-02")
    }

    @Test func vndCrossesThroughEURToKRW() {
        // ECB의 EUR→KRW + Currency API의 EUR→VND → VND→KRW 교차 환율.
        let day = LocalDay(iso: "2026-12-01")!
        let table = ExchangeRateTable(rates: [
            ExchangeRate(day: day, base: .eur, quote: .krw, rate: 1442),
            ExchangeRate(day: day, base: .eur, quote: .vnd, rate: 28250),
        ])
        let applied = table.rate(from: .vnd, to: .krw, on: day)
        #expect(applied?.path == [.vnd, .eur, .krw])
        #expect(applied.map { abs(($0.rate - Decimal(1442) / Decimal(28250)) as Decimal) < Decimal(string: "0.0000001")! } == true)
    }
}
