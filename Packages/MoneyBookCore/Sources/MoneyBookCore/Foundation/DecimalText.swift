import Foundation

/// 금액·환율을 문자열로 저장하고 읽는 규칙, 사람이 입력한 금액을 해석하는 규칙.
///
/// 저장소(SwiftData/CloudKit)에는 금액을 Decimal 문자열("12345.67")로 둔다.
/// Double로 바꾸는 순간 오차가 생기므로 계산은 처음부터 끝까지 Decimal로 한다.
public enum DecimalText {
    private static let posix = Locale(identifier: "en_US_POSIX")

    /// 저장용 문자열 → Decimal. 저장 형식(부호, 숫자, 소수점 하나)이 아니면 nil.
    public static func decode(_ text: String?) -> Decimal? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty,
              text.wholeMatch(of: /-?\d+(\.\d+)?/) != nil
        else { return nil }
        return Decimal(string: text, locale: posix)
    }

    /// Decimal → 저장용 문자열.
    public static func encode(_ value: Decimal) -> String { value.description }

    /// 사람이 입력했거나 엑셀·은행 내역에서 온 금액을 해석한다.
    ///
    /// - "1,234,567", "1.234.567"(베트남·유럽식 천 단위), "1.234,56"(유럽식 소수)
    /// - "₩12,000", "12,000원", "$1.50", "1,000 KRW", "(1,000)"(괄호는 음수), "−500"
    public static func parseAmount(_ raw: String) -> Decimal? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        var negative = false
        if s.hasPrefix("("), s.hasSuffix(")") {
            negative = true
            s = String(s.dropFirst().dropLast())
        }
        s = s.replacingOccurrences(of: "−", with: "-")
        s.removeAll { ch in
            ch.isWhitespace || ch == "_" || "₩$€¥£₫원".contains(ch) || (ch.isASCII && ch.isLetter)
        }
        if s.hasPrefix("+") { s.removeFirst() }
        if s.hasPrefix("-") {
            negative.toggle()
            s.removeFirst()
        }
        guard !s.contains("-") else { return nil }

        let hasComma = s.contains(",")
        let hasDot = s.contains(".")
        if hasComma && hasDot {
            if s.lastIndex(of: ",")! > s.lastIndex(of: ".")! {
                s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                s = s.replacingOccurrences(of: ",", with: "")
            }
        } else if hasComma {
            if s.wholeMatch(of: /\d{1,3}(,\d{3})+/) != nil {
                s = s.replacingOccurrences(of: ",", with: "")
            } else if s.filter({ $0 == "," }).count == 1 {
                s = s.replacingOccurrences(of: ",", with: ".")
            } else {
                return nil
            }
        } else if hasDot, s.filter({ $0 == "." }).count > 1 {
            guard s.wholeMatch(of: /\d{1,3}(\.\d{3})+/) != nil else { return nil }
            s = s.replacingOccurrences(of: ".", with: "")
        }

        guard let value = decode(s) else { return nil }
        return negative ? -value : value
    }
}
