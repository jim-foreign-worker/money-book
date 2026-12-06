import Foundation

/// ISO 4217 통화 코드(예: KRW, USD, VND).
public struct CurrencyCode: Hashable, Comparable, Codable, Sendable, CustomStringConvertible, ExpressibleByStringLiteral {
    public let rawValue: String

    public init?(_ value: String) {
        let code = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count == 3, code.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        rawValue = code
    }

    public init(stringLiteral value: String) {
        guard let code = CurrencyCode(value) else { preconditionFailure("잘못된 통화 코드: \(value)") }
        self = code
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let code = CurrencyCode(raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "잘못된 통화 코드: \(raw)"))
        }
        self = code
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var description: String { rawValue }

    public static func < (lhs: CurrencyCode, rhs: CurrencyCode) -> Bool { lhs.rawValue < rhs.rawValue }

    /// 표시할 때 쓰는 소수 자리수(ISO 4217 보조 단위). 계산은 반올림 없이 하고 표시할 때만 쓴다.
    public var minorUnits: Int { Self.minorUnitOverrides[rawValue] ?? 2 }

    public func localizedName(locale: Locale = .current) -> String {
        locale.localizedString(forCurrencyCode: rawValue) ?? rawValue
    }

    private static let minorUnitOverrides: [String: Int] = [
        "KRW": 0, "JPY": 0, "VND": 0, "CLP": 0, "ISK": 0, "PYG": 0, "UGX": 0, "XAF": 0, "XOF": 0,
        "BHD": 3, "IQD": 3, "JOD": 3, "KWD": 3, "LYD": 3, "OMR": 3, "TND": 3,
    ]

    public static let krw: CurrencyCode = "KRW"
    public static let usd: CurrencyCode = "USD"
    public static let eur: CurrencyCode = "EUR"
    public static let jpy: CurrencyCode = "JPY"
    public static let vnd: CurrencyCode = "VND"

    /// 통화 선택 화면의 기본 목록.
    public static let common: [CurrencyCode] = [
        "KRW", "USD", "EUR", "JPY", "CNY", "VND", "GBP", "AUD", "CAD", "SGD",
        "HKD", "THB", "TWD", "PHP", "IDR", "MYR", "CHF", "NZD",
    ]
}

extension Decimal {
    /// 주어진 소수 자리수로 반올림한다.
    public func rounded(scale: Int, mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
        var source = self
        var result = Decimal()
        NSDecimalRound(&result, &source, scale, mode)
        return result
    }
}
