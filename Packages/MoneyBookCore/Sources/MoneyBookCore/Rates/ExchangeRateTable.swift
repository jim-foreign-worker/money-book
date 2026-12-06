import Foundation

public enum RateSource: String, Codable, Sendable {
    /// 환율 API에서 받은 값.
    case provider
    /// 사용자가 직접 입력한 값. 같은 날짜면 API 값보다 우선한다.
    case manual
}

/// 고시일 하루치 환율 한 건. `1 base = rate quote`.
public struct ExchangeRate: Hashable, Codable, Sendable {
    public var day: LocalDay
    public var base: CurrencyCode
    public var quote: CurrencyCode
    public var rate: Decimal
    public var source: RateSource

    public init(day: LocalDay, base: CurrencyCode, quote: CurrencyCode, rate: Decimal, source: RateSource = .provider) {
        self.day = day
        self.base = base
        self.quote = quote
        self.rate = rate
        self.source = source
    }
}

/// 실제로 적용된 환율과 그 근거.
public struct AppliedRate: Hashable, Sendable {
    /// `1 from = rate to`.
    public let rate: Decimal
    /// 적용한 고시일. 같은 통화면 nil. 교차 환율이면 두 고시일 중 이른 날.
    public let publishedDay: LocalDay?
    public let isManual: Bool
    /// 계산 경로. 직접 [USD, KRW], 교차 [USD, EUR, KRW].
    public let path: [CurrencyCode]

    public var isCross: Bool { path.count > 2 }

    static func identity(_ currency: CurrencyCode) -> AppliedRate {
        AppliedRate(rate: 1, publishedDay: nil, isManual: false, path: [currency])
    }
}

/// 환산 결과.
public struct ConvertedAmount: Hashable, Sendable {
    public let original: Money
    public let converted: Money
    public let applied: AppliedRate
}

/// 날짜별 환율표. 기획서 F24 규칙을 구현한다.
///
/// 거래일 d의 환율 = 고시일 ≤ d 인 가장 최근 고시일 d* 의 환율.
/// 1. 같은 고시일이면 수동 입력 값이 API 값보다 우선한다.
/// 2. 직접 환율(A→B)이 없으면 역환율(B→A의 역수)을 쓴다.
/// 3. 둘 다 없으면 기준 통화(EUR, USD)를 거친 교차 환율을 쓴다. 예: USD→KRW = (EUR→KRW) / (EUR→USD)
/// 4. 후보가 여럿이면 고시일이 최근인 것 → 수동 입력 → 경로가 짧은 것 순으로 고른다.
/// 5. 거래일보다 `maxLookbackDays`일 넘게 오래된 환율은 쓰지 않는다(누락으로 보고 사용자에게 알린다).
public struct ExchangeRateTable: Sendable {
    public var pivots: [CurrencyCode]
    public var maxLookbackDays: Int

    private var series: [Pair: Series] = [:]

    public init(rates: some Sequence<ExchangeRate> = [], pivots: [CurrencyCode] = [.eur, .usd], maxLookbackDays: Int = 14) {
        self.pivots = pivots
        self.maxLookbackDays = maxLookbackDays
        for rate in rates { insert(rate) }
    }

    public var isEmpty: Bool { series.isEmpty }

    /// 같은 쌍·날짜·출처가 이미 있으면 덮어쓴다.
    public mutating func insert(_ rate: ExchangeRate) {
        guard rate.rate > 0, rate.base != rate.quote else { return }
        series[Pair(base: rate.base, quote: rate.quote), default: Series()]
            .set(rate.rate, on: rate.day, manual: rate.source == .manual)
    }

    /// 해당 쌍에서 가장 최근 API 고시일.
    public func latestProviderDay(base: CurrencyCode, quote: CurrencyCode) -> LocalDay? {
        series[Pair(base: base, quote: quote)]?.days.last { day in
            series[Pair(base: base, quote: quote)]?.values[day]?.provider != nil
        }
    }

    public func rate(from: CurrencyCode, to: CurrencyCode, on day: LocalDay) -> AppliedRate? {
        if from == to { return .identity(from) }

        var candidates: [Leg] = []
        if let leg = leg(from: from, to: to, on: day) { candidates.append(leg) }
        for pivot in pivots where pivot != from && pivot != to {
            guard let a = leg(from: from, to: pivot, on: day),
                  let b = leg(from: pivot, to: to, on: day) else { continue }
            candidates.append(Leg(rate: a.rate * b.rate, day: min(a.day, b.day),
                                  manual: a.manual || b.manual, path: [from, pivot, to]))
        }
        guard let best = candidates.min(by: { $0.isBetter(than: $1) }) else { return nil }
        return AppliedRate(rate: best.rate, publishedDay: best.day, isManual: best.manual, path: best.path)
    }

    public func convert(_ money: Money, to target: CurrencyCode, on day: LocalDay) -> ConvertedAmount? {
        guard let applied = rate(from: money.currency, to: target, on: day) else { return nil }
        return ConvertedAmount(original: money, converted: Money(money.amount * applied.rate, target), applied: applied)
    }

    // MARK: - 내부

    private struct Pair: Hashable, Sendable {
        let base: CurrencyCode
        let quote: CurrencyCode
    }

    private struct DayRates: Sendable {
        var provider: Decimal?
        var manual: Decimal?
    }

    private struct Series: Sendable {
        var days: [LocalDay] = []
        var values: [LocalDay: DayRates] = [:]

        mutating func set(_ rate: Decimal, on day: LocalDay, manual: Bool) {
            if values[day] == nil {
                days.insert(day, at: Self.upperBound(days, day))
                values[day] = DayRates()
            }
            if manual { values[day]!.manual = rate } else { values[day]!.provider = rate }
        }

        func latest(onOrBefore day: LocalDay) -> (day: LocalDay, rates: DayRates)? {
            let index = Self.upperBound(days, day)
            guard index > 0 else { return nil }
            let found = days[index - 1]
            return (found, values[found]!)
        }

        /// day보다 큰 첫 원소의 위치.
        static func upperBound(_ days: [LocalDay], _ day: LocalDay) -> Int {
            var low = 0, high = days.count
            while low < high {
                let mid = (low + high) / 2
                if days[mid] <= day { low = mid + 1 } else { high = mid }
            }
            return low
        }
    }

    private struct Leg {
        let rate: Decimal
        let day: LocalDay
        let manual: Bool
        let path: [CurrencyCode]

        func isBetter(than other: Leg) -> Bool {
            if day != other.day { return day > other.day }
            if manual != other.manual { return manual }
            return path.count < other.path.count
        }
    }

    private func directLeg(from: CurrencyCode, to: CurrencyCode, on day: LocalDay) -> Leg? {
        guard let found = series[Pair(base: from, quote: to)]?.latest(onOrBefore: day),
              day.dayNumber - found.day.dayNumber <= maxLookbackDays
        else { return nil }
        if let manual = found.rates.manual { return Leg(rate: manual, day: found.day, manual: true, path: [from, to]) }
        if let provider = found.rates.provider { return Leg(rate: provider, day: found.day, manual: false, path: [from, to]) }
        return nil
    }

    /// 직접 또는 역환율 한 구간.
    private func leg(from: CurrencyCode, to: CurrencyCode, on day: LocalDay) -> Leg? {
        let direct = directLeg(from: from, to: to, on: day)
        let inverse = directLeg(from: to, to: from, on: day).map {
            Leg(rate: 1 / $0.rate, day: $0.day, manual: $0.manual, path: [from, to])
        }
        switch (direct, inverse) {
        case let (d?, i?): return i.isBetter(than: d) ? i : d
        case let (d?, nil): return d
        case let (nil, i?): return i
        case (nil, nil): return nil
        }
    }
}
