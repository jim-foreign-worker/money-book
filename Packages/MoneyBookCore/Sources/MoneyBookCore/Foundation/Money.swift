import Foundation

/// 통화가 붙은 금액.
public struct Money: Hashable, Sendable, CustomStringConvertible {
    public var amount: Decimal
    public var currency: CurrencyCode

    public init(_ amount: Decimal, _ currency: CurrencyCode) {
        self.amount = amount
        self.currency = currency
    }

    /// 표시용 문자열. 반올림은 여기서만 한다(KRW 0자리, USD 2자리).
    public func formatted(locale: Locale = .current) -> String {
        amount.formatted(
            .currency(code: currency.rawValue)
                .locale(locale)
                .precision(.fractionLength(currency.minorUnits))
        )
    }

    /// 표시 자리수로 반올림한 값(내보내기 등 최종 결과용).
    public var roundedForDisplay: Decimal { amount.rounded(scale: currency.minorUnits) }

    public var description: String { "\(amount) \(currency)" }
}
