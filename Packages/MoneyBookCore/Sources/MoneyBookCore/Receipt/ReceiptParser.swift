import Foundation

/// 영수증에서 뽑아낸 거래 초안. 저장 전에 사용자가 확인·수정한다.
public struct ReceiptDraft: Equatable, Sendable {
    public enum AmountSource: Equatable, Sendable {
        /// '합계·결제금액' 같은 항목 옆의 금액.
        case totalKeyword
        /// 합계 항목을 못 찾아 영수증에서 가장 큰 금액을 넣었다(확인 필요).
        case largestAmount
    }

    public var day: LocalDay?
    public var amount: Decimal?
    public var amountSource: AmountSource?
    public var currency: CurrencyCode?
    public var merchant: String?

    public init(day: LocalDay? = nil, amount: Decimal? = nil, amountSource: AmountSource? = nil,
                currency: CurrencyCode? = nil, merchant: String? = nil) {
        self.day = day
        self.amount = amount
        self.amountSource = amountSource
        self.currency = currency
        self.merchant = merchant
    }
}

/// OCR로 읽은 영수증 줄에서 날짜·금액·통화·가게 이름을 규칙으로 찾는다(AI 없음).
///
/// 줄은 위에서 아래 순서이고, 같은 높이의 글자(예: "합계 ...... 14,000")는 한 줄로 합쳐져 있어야 한다.
public enum ReceiptParser {
    public static func parse(lines rawLines: [String], today: LocalDay) -> ReceiptDraft {
        let lines = rawLines.map(normalize).filter { !$0.isEmpty }
        let currency = detectCurrency(lines)
        var draft = ReceiptDraft(currency: currency)
        draft.day = findDate(lines, currency: currency, today: today)
        if let total = findTotal(lines) {
            draft.amount = total
            draft.amountSource = .totalKeyword
        } else if let largest = findLargestAmount(lines) {
            draft.amount = largest
            draft.amountSource = .largestAmount
        }
        draft.merchant = findMerchant(lines)
        return draft
    }

    // MARK: - 줄 정리

    static func normalize(_ line: String) -> String {
        var s = line.replacingOccurrences(of: "：", with: ":").replacingOccurrences(of: "￦", with: "₩")
        s = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// 비교용 키: 공백 제거, 대문자, 베트남어 성조 등 발음 기호 제거.
    static func key(_ line: String) -> String {
        line.replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "D")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .uppercased()
            .filter { !$0.isWhitespace }
    }

    // MARK: - 금액

    /// 우선순위가 높은(숫자가 작은) 순서. 영수증에는 합계·결제금액이 여러 번 나오므로 마지막 결제 금액을 고른다.
    private static let totalKeywords: [(key: String, priority: Int)] = [
        ("받을금액", 0), ("결제금액", 0), ("승인금액", 0), ("결제요청금액", 0), ("청구금액", 0),
        ("AMOUNTDUE", 0), ("GRANDTOTAL", 0), ("TONGTHANHTOAN", 0), ("THANHTOAN", 0),
        ("합계금액", 1), ("총합계", 1), ("총금액", 1), ("총액", 1), ("판매합계", 1),
        ("TONGCONG", 1), ("TONGTIEN", 1), ("TOTAL", 1),
        ("합계", 2), ("계", 9),
        ("소계", 3), ("SUBTOTAL", 3), ("TAMTINH", 3),
    ]

    /// 합계처럼 보여도 결제 금액이 아닌 줄(세금, 받은 돈, 거스름돈, 할인 등).
    private static let excludedKeywords = [
        "부가세", "과세", "면세", "공급가", "세액", "거스름", "잔돈", "받은금액", "받은돈", "할인", "포인트", "적립",
        "VAT", "TAX", "CHANGE", "CASH", "TIENTHUA", "KHACHDUA", "TIENKHACH", "THUE", "GIAMGIA", "DISCOUNT",
    ]

    static func totalPriority(_ line: String) -> Int? {
        let k = key(line)
        if excludedKeywords.contains(where: { k.contains($0) }) && !k.contains("포함") && !k.contains("INCL") {
            return nil
        }
        var best: Int?
        for (keyword, priority) in totalKeywords {
            if keyword == "계" { continue }  // '계'는 너무 짧아 단독 사용하지 않는다
            if keyword == "TOTAL" && k.contains("SUBTOTAL") { continue }
            if k.contains(keyword) { best = min(best ?? priority, priority) }
        }
        return best
    }

    static func findTotal(_ lines: [String]) -> Decimal? {
        var best: (priority: Int, index: Int, amount: Decimal)?
        for (index, line) in lines.enumerated() {
            guard let priority = totalPriority(line) else { continue }
            var amount = amountTokens(in: line).last?.value
            // 항목 이름과 금액이 다음 줄로 나뉜 영수증: 다음 줄이 금액만 있을 때만 쓴다.
            if amount == nil, index + 1 < lines.count, isAmountOnly(lines[index + 1]) {
                amount = amountTokens(in: lines[index + 1]).last?.value
            }
            guard let amount, amount > 0 else { continue }
            if best == nil || priority < best!.priority || (priority == best!.priority && index > best!.index) {
                best = (priority, index, amount)
            }
        }
        return best?.amount
    }

    static func findLargestAmount(_ lines: [String]) -> Decimal? {
        let candidates = lines
            .filter { line in !excludedKeywords.contains(where: { key(line).contains($0) }) }
            .flatMap { amountTokens(in: $0) }
        let strong = candidates.filter { $0.hasSeparator || $0.hasCurrencyMark }
        return (strong.isEmpty ? candidates.filter { $0.integerDigits >= 3 } : strong).map(\.value).max()
    }

    struct AmountToken: Equatable {
        let value: Decimal
        let hasSeparator: Bool
        let hasCurrencyMark: Bool
        let integerDigits: Int
    }

    /// 줄에서 금액처럼 보이는 숫자들. 날짜·시각·전화번호·사업자번호는 먼저 지운다.
    static func amountTokens(in line: String) -> [AmountToken] {
        var s = line
        s = s.replacing(/\d{4}\s*년\s*\d{1,2}\s*월\s*\d{1,2}\s*일/, with: " ")
        s = s.replacing(/\d{2,4}[.\-\/]\d{1,2}[.\-\/]\d{1,4}/, with: " ")
        s = s.replacing(/\d{1,2}:\d{2}(:\d{2})?/, with: " ")
        s = s.replacing(/\d{2,6}(-[\d*]{2,6})+/, with: " ")

        var tokens: [AmountToken] = []
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            guard chars[i].isASCII, chars[i].isNumber else { i += 1; continue }
            var j = i
            while j < chars.count, chars[j].isASCII, chars[j].isNumber || chars[j] == "," || chars[j] == "." { j += 1 }
            var run = String(chars[i..<j])
            while let last = run.last, last == "," || last == "." { run.removeLast() }

            let before = i > 0 ? String(chars[max(0, i - 2)..<i]) : ""
            let after = String(chars[j..<min(chars.count, j + 2)])
            let negative = before.last == "-"
            let mark = "₩$€¥£".contains(where: { before.contains($0) })
                || after.hasPrefix("원") || after.hasPrefix("₫") || after.hasPrefix("đ") || after.hasPrefix("Đ")
                || after.trimmingCharacters(in: .whitespaces).hasPrefix("원")

            if !negative, let token = parseToken(run, hasCurrencyMark: mark) { tokens.append(token) }
            i = j
        }
        return tokens
    }

    static func parseToken(_ run: String, hasCurrencyMark: Bool) -> AmountToken? {
        var text = run
        var separator = false
        if run.wholeMatch(of: /\d{1,3}([.,]\d{3})+/) != nil {
            // 12,000 / 110.000(베트남) → 천 단위 구분
            text = run.filter(\.isNumber)
            separator = true
        } else if let match = run.wholeMatch(of: /(\d{1,3}(?:[.,]\d{3})+)[.,](\d{1,2})/) {
            text = String(match.1).filter(\.isNumber) + "." + match.2
            separator = true
        } else if run.wholeMatch(of: /\d+([.,]\d{1,2})?/) != nil {
            text = run.replacingOccurrences(of: ",", with: ".")
        } else {
            return nil
        }
        let integerDigits = text.split(separator: ".").first?.count ?? 0
        guard integerDigits <= 9, let value = DecimalText.decode(text) else { return nil }
        return AmountToken(value: value, hasSeparator: separator, hasCurrencyMark: hasCurrencyMark, integerDigits: integerDigits)
    }

    /// 금액 하나만 있는 줄인지("52,300원", "$4.75", "110.000 đ").
    static func isAmountOnly(_ line: String) -> Bool {
        let rest = line.filter { !($0.isNumber || ",. ₩$€¥£₫đĐ원".contains($0)) }
        return rest.count <= 3 && amountTokens(in: line).count == 1
    }

    // MARK: - 통화

    static func detectCurrency(_ lines: [String]) -> CurrencyCode? {
        let text = lines.joined(separator: "\n")
        let keys = lines.map(key).joined(separator: "\n")
        var scores: [CurrencyCode: Int] = [:]
        func add(_ code: CurrencyCode, _ points: Int) { scores[code, default: 0] += points }

        if text.contains("₩") { add(.krw, 3) }
        if text.contains(/\d\s*원/) { add(.krw, 3) }
        if lines.contains(where: { line in ["합계", "결제금액", "받을금액", "부가세", "사업자"].contains { line.contains($0) } }) { add(.krw, 1) }

        if text.contains("₫") || keys.contains("VND") { add(.vnd, 3) }
        if text.contains(/\d\s*[đĐ](?![A-Za-z])/) { add(.vnd, 3) }
        if ["TONGCONG", "TONGTIEN", "THANHTOAN", "HOADON", "TIENTHUA"].contains(where: { keys.contains($0) }) { add(.vnd, 1) }

        if text.contains("$") || keys.contains("USD") { add(.usd, 3) }
        if text.contains("€") || keys.contains("EUR") { add(.eur, 3) }
        if text.contains("¥") || text.contains("円") || keys.contains("JPY") { add(.jpy, 3) }

        return scores.max { $0.value < $1.value }.map(\.key)
    }

    // MARK: - 날짜

    private static let dateKeywords = ["일시", "일자", "날짜", "거래일", "승인일", "판매일", "DATE", "NGAY"]

    static func findDate(_ lines: [String], currency: CurrencyCode?, today: LocalDay) -> LocalDay? {
        var first: LocalDay?
        for line in lines {
            guard let day = date(in: line, currency: currency), day <= today.adding(days: 1),
                  day >= today.adding(days: -3650) else { continue }
            if dateKeywords.contains(where: { key(line).contains($0) }) { return day }
            if first == nil { first = day }
        }
        return first
    }

    static func date(in line: String, currency: CurrencyCode?) -> LocalDay? {
        if let m = line.firstMatch(of: /(\d{4})\s*[.\-\/년]\s*(\d{1,2})\s*[.\-\/월]\s*(\d{1,2})/),
           let day = LocalDay(year: Int(m.1)!, month: Int(m.2)!, day: Int(m.3)!) {
            return day
        }
        if let m = line.firstMatch(of: /(\d{1,2})[.\-\/](\d{1,2})[.\-\/](\d{4})/), !precededByDigit(line, m.range) {
            let a = Int(m.1)!, b = Int(m.2)!, y = Int(m.3)!
            let monthFirst = currency == .usd
            let primary = monthFirst ? LocalDay(year: y, month: a, day: b) : LocalDay(year: y, month: b, day: a)
            return primary ?? (monthFirst ? LocalDay(year: y, month: b, day: a) : LocalDay(year: y, month: a, day: b))
        }
        // 국내 영수증에 흔한 24-11-02, 24/11/02
        if let m = line.firstMatch(of: /(\d{2})[.\-\/](\d{2})[.\-\/](\d{2})(?!\d)/), !precededByDigit(line, m.range) {
            return LocalDay(year: 2000 + Int(m.1)!, month: Int(m.2)!, day: Int(m.3)!)
        }
        if dateKeywords.contains(where: { key(line).contains($0) }),
           let m = line.firstMatch(of: /(20\d{2})(\d{2})(\d{2})(?!\d)/), !precededByDigit(line, m.range) {
            return LocalDay(year: Int(m.1)!, month: Int(m.2)!, day: Int(m.3)!)
        }
        return nil
    }

    private static func precededByDigit(_ line: String, _ range: Range<String.Index>) -> Bool {
        guard range.lowerBound > line.startIndex else { return false }
        return line[line.index(before: range.lowerBound)].isNumber
    }

    // MARK: - 가게 이름

    private static let merchantLabels = ["상호명", "상호", "가맹점명", "가맹점", "매장명", "점포명", "STORE", "MERCHANT", "TENCUAHANG"]
    private static let headerWords = [
        "영수증", "매출전표", "고객용", "카드전표", "가맹점용", "RECEIPT", "INVOICE", "HOADON", "PHIEU", "WELCOME", "감사합니다",
    ]
    private static let infoWords = [
        "사업자", "TEL", "전화", "주소", "대표", "MST", "D/C", "DIACHI", "SDT", "DT:", "HOTLINE", "WWW", "HTTP",
    ]

    static func findMerchant(_ lines: [String]) -> String? {
        for line in lines {
            let k = key(line)
            guard let label = merchantLabels.first(where: { k.hasPrefix($0) }) else { continue }
            var value = line
            if let colon = line.firstIndex(of: ":") {
                value = String(line[line.index(after: colon)...])
            } else if label.first?.isASCII == false, let range = line.range(of: label) {
                value = String(line[range.upperBound...])
            }
            value = value.trimmingCharacters(in: .whitespaces)
            if value.contains(where: \.isLetter) { return String(value.prefix(40)) }
        }
        for line in lines.prefix(6) {
            let k = key(line)
            if headerWords.contains(where: { k.contains($0) }) || infoWords.contains(where: { k.contains($0) }) { continue }
            if date(in: line, currency: nil) != nil { continue }
            let letters = line.filter(\.isLetter).count
            let digits = line.filter(\.isNumber).count
            guard letters >= 2, letters > digits else { continue }
            return String(line.trimmingCharacters(in: CharacterSet(charactersIn: "[]()* ")).prefix(40))
        }
        return nil
    }
}
