import Foundation

/// 카드·은행 알림 문자 한 건에서 읽은 거래 초안.
public struct MessageDraft: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case expense
        case income
        /// 승인 취소(환불). 수입으로 기록한다.
        case cancel
    }

    public var kind: Kind
    public var amount: Decimal
    public var currency: CurrencyCode
    public var day: LocalDay?
    public var merchant: String?
    /// "신한카드", "KB", "Techcombank" 등 보낸 곳.
    public var issuer: String?
    /// 카드·계좌 끝자리(마스킹 제외 숫자).
    public var cardDigits: String?
    /// 원문(메모에 남긴다).
    public var original: String

    public init(kind: Kind, amount: Decimal, currency: CurrencyCode, day: LocalDay? = nil, merchant: String? = nil,
                issuer: String? = nil, cardDigits: String? = nil, original: String = "") {
        self.kind = kind
        self.amount = amount
        self.currency = currency
        self.day = day
        self.merchant = merchant
        self.issuer = issuer
        self.cardDigits = cardDigits
        self.original = original
    }
}

/// 카드 승인·은행 입출금 알림 문자를 규칙으로 읽는다(AI 없음).
///
/// 지원: 국내 카드사 승인·취소 문자(여러 줄 / 한 줄), 국내 은행 입출금 문자, 베트남 은행 잔액 변동 문자(+/- VND).
/// 여러 문자를 한꺼번에 붙여 넣으면 `[Web발신]`이나 빈 줄을 기준으로 나눈다.
public enum CardMessageParser {
    /// 붙여 넣은 글을 문자 단위로 나눠 읽는다. 금액을 못 찾은 덩어리는 버린다.
    public static func parseMany(_ text: String, today: LocalDay) -> [MessageDraft] {
        split(text).compactMap { parse($0, today: today) }
    }

    /// 문자 단위로 나눈다.
    public static func split(_ text: String) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        var chunks: [String] = []
        var current: [String] = []
        func flush() {
            let joined = current.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { chunks.append(joined) }
            current = []
        }
        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { flush(); continue }
            if trimmed.hasPrefix("[Web발신]") || trimmed.hasPrefix("[web발신]") {
                flush()
                let rest = trimmed.dropFirst("[Web발신]".count).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { current.append(rest) }
                continue
            }
            current.append(trimmed)
        }
        flush()
        return chunks
    }

    /// 빠른 입력줄에 붙여 넣은 글이 '알림 문자'인지("커피 4,000원" 같은 직접 입력과 구분).
    public static func looksLikeAlert(_ text: String) -> Bool {
        if text.contains("\n") { return true }
        let markers = ["Web발신", "승인", "카드", "입금", "출금", "잔액", "누적", "일시불", "SD:", "ND:", "TK "]
        if markers.contains(where: { text.contains($0) }) { return true }
        return text.firstMatch(of: /[+-]\s*\d[\d.,]*\s*(?:VND|đ)/) != nil
    }

    public static func parse(_ message: String, today: LocalDay) -> MessageDraft? {
        let original = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = original.replacingOccurrences(of: "[Web발신]", with: "")
            .replacingOccurrences(of: "￦", with: "₩")
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !lines.isEmpty else { return nil }
        let flat = lines.joined(separator: " ")

        if let vnd = parseVND(flat, original: original, today: today) { return vnd }

        guard let amount = findWonAmount(lines) else { return nil }
        let kind: MessageDraft.Kind
        if flat.contains("취소") { kind = .cancel }
        else if flat.contains("입금") && !flat.contains("출금") { kind = .income }
        else { kind = .expense }

        let (issuer, digits) = findIssuer(lines)
        var draft = MessageDraft(kind: kind, amount: amount, currency: .krw,
                                 day: findKoreanDate(flat, today: today), merchant: nil,
                                 issuer: issuer, cardDigits: digits, original: original)
        draft.merchant = findMerchant(lines, amount: amount)
        return draft
    }

    // MARK: - 원화

    /// "12,000원", "₩12,000", 은행 문자의 '출금 12,000'. 누적·잔액·한도 금액은 건너뛴다.
    static func findWonAmount(_ lines: [String]) -> Decimal? {
        let skip = ["누적", "잔액", "한도", "잔고", "포인트", "이용가능"]
        for line in lines {
            for match in line.matches(of: /(?<sign>₩)?\s*(?<num>\d{1,3}(?:,\d{3})+|\d+)\s*(?<won>원)?/) {
                guard match.output.sign != nil || match.output.won != nil else { continue }
                let before = line[line.startIndex..<match.range.lowerBound].suffix(6)
                if skip.contains(where: { before.contains($0) }) { continue }
                if let value = Decimal(string: String(match.output.num).replacingOccurrences(of: ",", with: "")), value > 0 {
                    return value
                }
            }
        }
        // 은행 입출금: "출금" / "입금" 다음 숫자(원 표시 없음).
        for (index, line) in lines.enumerated() {
            let pattern = /(?:출금|입금|이체)\s*(?<num>\d{1,3}(?:,\d{3})+|\d+)/
            if let match = line.firstMatch(of: pattern),
               let value = Decimal(string: String(match.output.num).replacingOccurrences(of: ",", with: "")), value > 0 {
                return value
            }
            if line == "출금" || line == "입금", index + 1 < lines.count {
                let next = lines[index + 1].replacingOccurrences(of: ",", with: "")
                if let value = Decimal(string: next), value > 0 { return value }
            }
        }
        return nil
    }

    /// "신한카드(1234)", "KB국민카드1*2*승인", "[KB]", "S카드(0*1*)" → (보낸 곳, 끝자리 숫자).
    static func findIssuer(_ lines: [String]) -> (String?, String?) {
        for line in lines.prefix(3) {
            if let match = line.firstMatch(of: /\[(?<bank>[^\]]{1,12})\]/) {
                let bank = String(match.output.bank)
                if !bank.contains("발신") { return (bank, digits(after: line)) }
            }
            if let match = line.firstMatch(of: /(?<name>[A-Za-z가-힣]{0,8}(?:카드|은행|뱅크|페이))/) {
                return (String(match.output.name), digits(after: line))
            }
        }
        return (nil, nil)
    }

    /// 카드 번호 표시 "(1234)", "1*2*", "(0*1*)"에서 숫자만.
    private static func digits(after line: String) -> String? {
        guard let match = line.firstMatch(of: /[\(\s]?(?<mask>[\d*]{4})\)?/) else { return nil }
        let digits = String(match.output.mask).filter(\.isNumber)
        return digits.isEmpty ? nil : digits
    }

    /// "12/05 14:22", "12.05 14:22", "12월05일". 연도가 없으면 올해(미래면 작년).
    static func findKoreanDate(_ text: String, today: LocalDay) -> LocalDay? {
        var month: Int?, day: Int?
        if let m = text.firstMatch(of: /(?:^|[^\d])(?<m>\d{1,2})[\/.](?<d>\d{1,2})(?!\d)(?:\s+\d{1,2}:\d{2})?/) {
            month = Int(m.output.m); day = Int(m.output.d)
        } else if let m = text.firstMatch(of: /(?<m>\d{1,2})월\s*(?<d>\d{1,2})일/) {
            month = Int(m.output.m); day = Int(m.output.d)
        }
        guard let month, let day, let candidate = LocalDay(year: today.year, month: month, day: day) else { return nil }
        return candidate > today ? LocalDay(year: today.year - 1, month: month, day: day) : candidate
    }

    /// 가맹점: 금액·날짜·이름·누적이 아닌 줄 중 날짜 다음 줄을 우선, 한 줄 문자면 시간 뒤 글.
    static func findMerchant(_ lines: [String], amount: Decimal) -> String? {
        let noise = ["누적", "잔액", "승인", "일시불", "할부", "체크", "취소", "출금", "입금", "한도"]
        func clean(_ s: String) -> String? {
            var t = s
            t = t.replacing(/누적.*$/, with: "")
            t = t.replacing(/잔액.*$/, with: "")
            t = t.replacing(/\s*(사용|결제|승인)$/, with: "")
            t = t.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "|·-")))
            return t.isEmpty ? nil : t
        }
        func isNoise(_ s: String) -> Bool {
            if s.contains("원") && s.contains(where: \.isNumber) { return true }
            if s.firstMatch(of: /\d{1,2}[\/.]\d{1,2}/) != nil { return true }
            if s.contains("*") && s.count <= 6 { return true }          // 홍*동
            if s.firstMatch(of: /^[\d,]+$/) != nil { return true }
            if s.contains("카드") || s.contains("은행") || s.firstMatch(of: /^\[.*\]/) != nil { return true }
            return noise.contains { s.hasPrefix($0) }
        }
        if lines.count >= 3 {
            // 날짜 줄 다음의 첫 '의미 있는' 줄.
            if let dateIndex = lines.firstIndex(where: { $0.firstMatch(of: /\d{1,2}[\/.]\d{1,2}\s+\d{1,2}:\d{2}/) != nil }) {
                if let rest = clean(String(lines[dateIndex].replacing(/^.*\d{1,2}:\d{2}/, with: ""))),
                   !isNoise(rest) { return rest }
                for line in lines[(dateIndex + 1)...] where !isNoise(line) { if let c = clean(line) { return c } }
            }
            for line in lines.reversed() where !isNoise(line) { if let c = clean(line) { return c } }
            return nil
        }
        // 한 줄: "...12/05 14:22 스타벅스 누적..."
        let flat = lines.joined(separator: " ")
        if let match = flat.firstMatch(of: /\d{1,2}[\/.]\d{1,2}\s+\d{1,2}:\d{2}\s+(?<rest>.+)$/) {
            return clean(String(match.output.rest))
        }
        return nil
    }

    // MARK: - 베트남 동

    /// "TK 1903xxxx5678: -59,000 VND lúc 05/12/26 14:22. SD: 1,000,000 VND. ND: STARBUCKS"
    /// "Tai khoan 1234 +2,000,000VND 05/12/2026 ... ND: luong"
    static func parseVND(_ flat: String, original: String, today: LocalDay) -> MessageDraft? {
        guard let match = flat.firstMatch(of: /(?<sign>[+-])\s*(?<num>\d{1,3}(?:[.,]\d{3})+|\d+)\s*(?:VND|đ|VNĐ)/) else {
            return nil
        }
        let digits = String(match.output.num).replacingOccurrences(of: ",", with: "").replacingOccurrences(of: ".", with: "")
        guard let amount = Decimal(string: digits), amount > 0 else { return nil }
        let kind: MessageDraft.Kind = match.output.sign == "+" ? .income : .expense

        var day: LocalDay?
        if let d = flat.firstMatch(of: /(?<d>\d{1,2})\/(?<m>\d{1,2})\/(?<y>\d{2,4})/),
           let dd = Int(d.output.d), let mm = Int(d.output.m), var yy = Int(d.output.y) {
            if yy < 100 { yy += 2000 }
            day = LocalDay(year: yy, month: mm, day: dd)
            if let found = day, found > today { day = nil }
        }
        var merchant: String?
        if let nd = flat.firstMatch(of: /(?:ND|Nội dung|Noi dung|ND GD)\s*:\s*(?<text>.+)$/) {
            merchant = String(nd.output.text).trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
        }
        var issuer: String?
        for bank in ["Techcombank", "Vietcombank", "VCB", "TCB", "BIDV", "VPBank", "MB", "ACB", "TPBank", "Sacombank", "Shinhan", "Woori"]
        where flat.range(of: "\\b\(bank)\\b", options: [.regularExpression, .caseInsensitive]) != nil {
            issuer = bank; break
        }
        let account = flat.firstMatch(of: /(?:TK|Tai khoan|Tài khoản)\s*(?<acc>[\dxX*]{4,})/)
            .map { String($0.output.acc).filter(\.isNumber).suffix(4) }.map(String.init)
        return MessageDraft(kind: kind, amount: amount, currency: .vnd, day: day, merchant: merchant,
                            issuer: issuer, cardDigits: account, original: original)
    }
}

/// 빠른 입력: "커피 4,000원", "점심 12000", "택시 59.000đ", "4,500 김밥". 금액 하나 + 나머지는 내용.
public enum QuickEntryParser {
    public struct Result: Equatable, Sendable {
        public var content: String
        public var amount: Decimal
        public var currency: CurrencyCode?
    }

    public static func parse(_ text: String) -> Result? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = /(?<pre>[₩$€]|US\$)?\s*(?<num>\d{1,3}(?:[,.]\d{3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)\s*(?<unit>원|만원|천원|đ|VND|vnd|달러|원정)?/
        // 원·đ·$ 같은 단위가 붙은 숫자를 먼저("9,000원 커피 2잔" → 9,000), 없으면 마지막 숫자.
        let matches = trimmed.matches(of: pattern).filter { !$0.output.num.isEmpty }
        guard let match = matches.last(where: { $0.output.unit != nil || $0.output.pre != nil }) ?? matches.last
        else { return nil }
        var number = String(match.output.num)
        let unit = match.output.unit.map(String.init)
        let prefix = match.output.pre.map(String.init)
        var currency: CurrencyCode?
        switch unit ?? prefix {
        case "원", "만원", "천원", "원정", "₩": currency = .krw
        case "đ", "VND", "vnd": currency = .vnd
        case "달러", "$", "US$": currency = .usd
        case "€": currency = .eur
        default: currency = nil
        }
        // 1,000 / 1.000(VND 관례) 천 단위 구분 처리. 소수점 둘째 자리까지는 소수로 본다.
        if number.firstMatch(of: /^\d{1,3}([.,]\d{3})+$/) != nil {
            number = number.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: ".", with: "")
        } else {
            number = number.replacingOccurrences(of: ",", with: "")
        }
        guard var amount = Decimal(string: number), amount > 0 else { return nil }
        if unit == "만원" { amount *= 10_000 }
        if unit == "천원" { amount *= 1_000 }
        var content = trimmed
        content.removeSubrange(match.range)
        content = content.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return Result(content: content, amount: amount, currency: currency)
    }
}

/// 문자의 보낸 곳·끝자리로 계좌를 고른다. 계좌 이름에 카드사 이름이나 끝자리 숫자가 들어 있으면 맞는 것으로 본다.
/// 카드 문자는 카드 계좌(종류가 카드이거나 이름에 '카드')에서만, 은행 문자는 카드가 아닌 계좌에서만 이름으로 찾는다
/// ('신한카드' 문자가 '신한은행' 계좌로 가지 않게).
public enum MessageAccountMatcher {
    public struct Candidate: Sendable {
        public var id: UUID
        public var name: String
        public var currency: CurrencyCode
        /// 계좌 종류가 신용·체크카드인지.
        public var isCard: Bool
        public init(id: UUID, name: String, currency: CurrencyCode, isCard: Bool = false) {
            self.id = id
            self.name = name
            self.currency = currency
            self.isCard = isCard
        }

        var looksLikeCard: Bool { isCard || name.contains("카드") || name.localizedCaseInsensitiveContains("card") }
    }

    /// 이름 비교에 쓰는 보낸 곳 핵심어의 최소 길이. 'S카드' → 's' 같은 한 글자는 아무 계좌에나 걸린다.
    static let minimumIssuerLength = 2

    public static func match(_ draft: MessageDraft, in accounts: [Candidate]) -> UUID? {
        let sameCurrency = accounts.filter { $0.currency == draft.currency }
        func key(_ s: String) -> String { s.lowercased().filter { !$0.isWhitespace } }
        if let digits = draft.cardDigits, digits.count >= 3,
           let hit = sameCurrency.first(where: { $0.name.contains(digits) }) { return hit.id }
        if let issuer = draft.issuer {
            let isCardIssuer = issuer.contains("카드") || issuer.localizedCaseInsensitiveContains("card")
            let isBankIssuer = issuer.contains("은행") || issuer.contains("뱅크")
            let pool = sameCurrency.filter { isCardIssuer ? $0.looksLikeCard : isBankIssuer ? !$0.looksLikeCard : true }
            let core = key(issuer).replacingOccurrences(of: "카드", with: "").replacingOccurrences(of: "은행", with: "")
                .replacingOccurrences(of: "뱅크", with: "")
            if core.count >= minimumIssuerLength, let hit = pool.first(where: { key($0.name).contains(core) }) { return hit.id }
        }
        return sameCurrency.count == 1 ? sameCurrency.first?.id : nil
    }
}
