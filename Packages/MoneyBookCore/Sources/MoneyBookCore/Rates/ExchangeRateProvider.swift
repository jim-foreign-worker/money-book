import Foundation

/// 환율 출처. 앱에는 서버가 없으므로 키 없이 부를 수 있는 공개 API를 기본으로 쓴다.
public protocol ExchangeRateProvider: Sendable {
    var name: String { get }
    /// 이 출처가 내려주는 환율의 기준 통화(예: ECB는 EUR).
    var baseCurrency: CurrencyCode { get }
    /// 지원 통화. nil이면 제한 없음.
    var supportedCurrencies: Set<CurrencyCode>? { get }
    /// [start, end] 기간의 고시 환율. 주말·공휴일은 응답에 없어도 된다(환율표가 직전 고시일로 채운다).
    func fetchRates(from start: LocalDay, to end: LocalDay, symbols: [CurrencyCode]) async throws -> [ExchangeRate]
    /// 이 날보다 이른 환율은 출처에 없다. 그 앞 구간은 요청하지 않는다(매번 빈 요청을 되풀이하지 않도록).
    var earliestDay: LocalDay? { get }
}

public extension ExchangeRateProvider {
    var earliestDay: LocalDay? { nil }
}

public enum ExchangeRateProviderError: Error, Equatable {
    case badStatus(Int)
    case unreadable
}

/// Frankfurter: ECB(유럽중앙은행) 고시 환율을 키 없이 주는 공개 API.
/// ECB는 VND 등 일부 통화를 고시하지 않는다 → 그런 통화는 수동 입력으로 채운다(기획서 오픈 이슈).
public struct FrankfurterProvider: ExchangeRateProvider {
    public let name = "Frankfurter (ECB)"
    public let baseCurrency: CurrencyCode = .eur
    public var baseURL: URL

    public init(baseURL: URL = URL(string: "https://api.frankfurter.dev/v1")!) {
        self.baseURL = baseURL
    }

    public static let ecbCurrencies: Set<CurrencyCode> = [
        "AUD", "BGN", "BRL", "CAD", "CHF", "CNY", "CZK", "DKK", "EUR", "GBP", "HKD", "HUF",
        "IDR", "ILS", "INR", "ISK", "JPY", "KRW", "MXN", "MYR", "NOK", "NZD", "PHP", "PLN",
        "RON", "SEK", "SGD", "THB", "TRY", "USD", "ZAR",
    ]

    public var supportedCurrencies: Set<CurrencyCode>? { Self.ecbCurrencies }

    public func requestURL(from start: LocalDay, to end: LocalDay, symbols: [CurrencyCode]) -> URL {
        var components = URLComponents(url: baseURL.appendingPathComponent("\(start.iso)..\(end.iso)"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "from", value: baseCurrency.rawValue),
            URLQueryItem(name: "to", value: symbols.map(\.rawValue).sorted().joined(separator: ",")),
        ]
        return components.url!
    }

    public func fetchRates(from start: LocalDay, to end: LocalDay, symbols: [CurrencyCode]) async throws -> [ExchangeRate] {
        let wanted = Array(Set(symbols.filter { $0 != baseCurrency && Self.ecbCurrencies.contains($0) }))
        guard !wanted.isEmpty, start <= end else { return [] }
        let (data, response) = try await URLSession.shared.data(from: requestURL(from: start, to: end, symbols: wanted))
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw ExchangeRateProviderError.badStatus(http.statusCode)
        }
        return try Self.parse(data)
    }

    /// 응답 예: {"base":"EUR","start_date":"2024-01-02","end_date":"2024-01-03","rates":{"2024-01-02":{"USD":1.0956,"KRW":1430.1}}}
    public static func parse(_ data: Data) throws -> [ExchangeRate] {
        struct RangeResponse: Decodable {
            let base: String
            let rates: [String: [String: Decimal]]
        }
        guard let response = try? JSONDecoder().decode(RangeResponse.self, from: data),
              let base = CurrencyCode(response.base)
        else { throw ExchangeRateProviderError.unreadable }

        var result: [ExchangeRate] = []
        for (dayText, quotes) in response.rates {
            guard let day = LocalDay(iso: dayText) else { continue }
            for (code, rate) in quotes {
                guard let quote = CurrencyCode(code) else { continue }
                // JSON 숫자를 Double로 거쳐 읽은 꼬리 오차를 없앤다(ECB 고시는 유효숫자 5~6자리).
                result.append(ExchangeRate(day: day, base: base, quote: quote, rate: rate.rounded(scale: 10)))
            }
        }
        return result.sorted { ($0.day, $0.quote) < ($1.day, $1.quote) }
    }
}

/// fawazahmed0 Currency API: 키 없이 쓰는 공개 환율(jsDelivr CDN, 하루 한 파일). ECB가 고시하지 않는 VND 등을 채운다.
/// 기준 통화를 EUR로 받아서, ECB 환율과 같은 EUR 축으로 교차 환산된다(VND→EUR→KRW).
/// 2024-03-02 이전 자료는 없다 → 그 전 거래는 수동 입력.
public struct CurrencyAPIProvider: ExchangeRateProvider {
    public let name = "Currency API (fawazahmed0)"
    public let baseCurrency: CurrencyCode = .eur
    public var supportedCurrencies: Set<CurrencyCode>? { nil }
    public var earliestDay: LocalDay? { LocalDay(iso: "2024-03-02") }
    /// 동시에 보내는 요청 수.
    public var concurrency = 6

    public init() {}

    /// 주 주소(jsDelivr)가 실패하면 예비 주소(Cloudflare Pages)를 쓴다.
    public func requestURLs(for day: LocalDay) -> [URL] {
        let file = "v1/currencies/\(baseCurrency.rawValue.lowercased()).min.json"
        return [
            URL(string: "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@\(day.iso)/\(file)")!,
            URL(string: "https://\(day.iso).currency-api.pages.dev/\(file)")!,
        ]
    }

    public func fetchRates(from start: LocalDay, to end: LocalDay, symbols: [CurrencyCode]) async throws -> [ExchangeRate] {
        let wanted = Set(symbols.filter { $0 != baseCurrency })
        let first = max(start, earliestDay ?? start)
        guard !wanted.isEmpty, first <= end else { return [] }
        var days: [LocalDay] = []
        var day = first
        while day <= end { days.append(day); day = day.adding(days: 1) }

        var result: [ExchangeRate] = []
        var failures = 0
        try await withThrowingTaskGroup(of: [ExchangeRate]?.self) { group in
            var next = 0
            func addTask() {
                guard next < days.count else { return }
                let day = days[next]
                next += 1
                group.addTask { try await fetchDay(day, wanted: wanted) }
            }
            for _ in 0..<concurrency { addTask() }
            while let rates = try await group.next() {
                if let rates { result += rates } else { failures += 1 }
                addTask()
            }
        }
        // 전부 실패면 네트워크 문제로 본다(빈 결과로 성공 처리하지 않는다).
        if result.isEmpty && failures > 0 { throw ExchangeRateProviderError.unreadable }
        return result.sorted { ($0.day, $0.quote) < ($1.day, $1.quote) }
    }

    /// 하루치. 그날 파일이 없으면(아직 안 올라온 오늘 등) nil.
    private func fetchDay(_ day: LocalDay, wanted: Set<CurrencyCode>) async throws -> [ExchangeRate]? {
        for url in requestURLs(for: day) {
            guard let (data, response) = try? await URLSession.shared.data(from: url) else { continue }
            if let http = response as? HTTPURLResponse, http.statusCode != 200 { continue }
            if let rates = try? Self.parse(data, base: baseCurrency, wanted: wanted) { return rates }
        }
        return nil
    }

    /// 응답 예: {"date":"2026-12-01","eur":{"vnd":28250.72843971,"krw":1442.49576157, ...}}
    public static func parse(_ data: Data, base: CurrencyCode, wanted: Set<CurrencyCode>) throws -> [ExchangeRate] {
        struct DayResponse: Decodable {
            let date: String
            let quotes: [String: Decimal]

            struct Key: CodingKey {
                var stringValue: String
                var intValue: Int? { nil }
                init(stringValue: String) { self.stringValue = stringValue }
                init?(intValue: Int) { nil }
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: Key.self)
                date = try container.decode(String.self, forKey: Key(stringValue: "date"))
                let baseKey = container.allKeys.first { $0.stringValue != "date" }
                guard let baseKey else { throw ExchangeRateProviderError.unreadable }
                // 암호화폐 등 숫자가 아닌 값이 섞여도 통째로 실패하지 않게 하나씩 읽는다.
                let inner = try container.nestedContainer(keyedBy: Key.self, forKey: baseKey)
                var quotes: [String: Decimal] = [:]
                for key in inner.allKeys {
                    if let value = try? inner.decode(Decimal.self, forKey: key) { quotes[key.stringValue] = value }
                }
                self.quotes = quotes
            }
        }
        guard let response = try? JSONDecoder().decode(DayResponse.self, from: data),
              let day = LocalDay(iso: response.date)
        else { throw ExchangeRateProviderError.unreadable }
        return wanted.sorted().compactMap { quote in
            guard let rate = response.quotes[quote.rawValue.lowercased()], rate > 0 else { return nil }
            return ExchangeRate(day: day, base: base, quote: quote, rate: rate.rounded(scale: 10))
        }
    }
}

/// 어느 기간 환율을 받아야 하는지 계산한다.
public enum RateSyncPlanner {
    /// 필요한 기간 중 아직 받지 않은 구간. covered는 지금까지 받은 [첫 날, 마지막 날].
    public static func missingRanges(covered: ClosedRange<LocalDay>?, needed: ClosedRange<LocalDay>) -> [ClosedRange<LocalDay>] {
        guard let covered else { return [needed] }
        var result: [ClosedRange<LocalDay>] = []
        if needed.lowerBound < covered.lowerBound {
            result.append(needed.lowerBound...min(needed.upperBound, covered.lowerBound.adding(days: -1)))
        }
        if needed.upperBound > covered.upperBound {
            result.append(max(needed.lowerBound, covered.upperBound.adding(days: 1))...needed.upperBound)
        }
        return result
    }

    /// 거래가 있는 가장 이른 날부터 오늘까지. 주말·연휴 앞쪽 고시일을 잡기 위해 앞으로 여유를 둔다.
    public static func neededRange(earliestTransaction: LocalDay?, today: LocalDay, padding: Int = 7) -> ClosedRange<LocalDay> {
        let start = min(earliestTransaction ?? today, today).adding(days: -padding)
        return start...today
    }
}
