import Foundation
import Testing
@testable import MoneyBookCore

private let today = LocalDay(iso: "2026-12-06")!

@Suite struct CardMessageParserTests {
    @Test func samsungStyleMultiLine() throws {
        let draft = try #require(CardMessageParser.parse("[Web발신]\nS카드(0*1*)\n9/20 15:10\n950,000원\nA호텔 사용", today: today))
        #expect(draft.kind == .expense)
        #expect(draft.amount == 950_000)
        #expect(draft.currency == .krw)
        #expect(draft.day?.iso == "2026-09-20")
        #expect(draft.merchant == "A호텔")
        #expect(draft.issuer == "S카드")
        #expect(draft.cardDigits == "01")
    }

    @Test func kbMultiLineSkipsCumulative() throws {
        let draft = try #require(CardMessageParser.parse("""
        [Web발신]
        KB국민카드1234승인
        홍*동
        12,000원 일시불
        12/05 14:22
        스타벅스강남
        누적1,234,567원
        """, today: today))
        #expect(draft.amount == 12_000)
        #expect(draft.day?.iso == "2026-12-05")
        #expect(draft.merchant == "스타벅스강남")
        #expect(draft.cardDigits == "1234")
    }

    @Test func shinhanSingleLine() throws {
        let draft = try #require(CardMessageParser.parse(
            "[Web발신] 신한카드(1234)승인 홍*동 8,500원(일시불)12/01 12:30 김밥천국 누적300,000원", today: today))
        #expect(draft.amount == 8_500)
        #expect(draft.day?.iso == "2026-12-01")
        #expect(draft.merchant == "김밥천국")
        #expect(draft.issuer == "신한카드")
    }

    @Test func cancelIsCancel() throws {
        let draft = try #require(CardMessageParser.parse("현대카드 승인취소\n홍*동\n30,000원\n11/28 10:00\n쿠팡", today: today))
        #expect(draft.kind == .cancel)
        #expect(draft.amount == 30_000)
    }

    @Test func bankDepositWithoutWon() throws {
        let draft = try #require(CardMessageParser.parse("[KB]11/25 09:00\n123456**789\n홍길동\n입금\n3,000,000\n잔액5,000,000", today: today))
        #expect(draft.kind == .income)
        #expect(draft.amount == 3_000_000)
        #expect(draft.issuer == "KB")
        #expect(draft.day?.iso == "2026-11-25")
    }

    @Test func decemberMessageInJanuaryIsLastYear() throws {
        let draft = try #require(CardMessageParser.parse("S카드\n12/30 10:00\n5,000원\n편의점", today: LocalDay(iso: "2027-01-02")!))
        #expect(draft.day?.iso == "2026-12-30")
    }

    @Test func vietnameseBankSMS() throws {
        let draft = try #require(CardMessageParser.parse(
            "Techcombank: TK 1903xxxx5678 -59,000 VND luc 05/12/26 14:22. SD: 1,000,000 VND. ND: STARBUCKS LIEU GIAI", today: today))
        #expect(draft.kind == .expense)
        #expect(draft.amount == 59_000)
        #expect(draft.currency == .vnd)
        #expect(draft.day?.iso == "2026-12-05")
        #expect(draft.merchant == "STARBUCKS LIEU GIAI")
        #expect(draft.issuer == "Techcombank")
        #expect(draft.cardDigits == "5678")
    }

    @Test func vietnameseIncomeDotSeparators() throws {
        let draft = try #require(CardMessageParser.parse("VCB: TK 0011 +20.000.000VND 01/12/2026 ND: luong thang 11", today: today))
        #expect(draft.kind == .income)
        #expect(draft.amount == 20_000_000)
    }

    @Test func splitsManyMessages() {
        let text = """
        [Web발신]
        S카드(0*1*)
        9/20 15:10
        950,000원
        A호텔 사용
        [Web발신]
        신한카드(1234)승인 홍*동 8,500원(일시불)12/01 12:30 김밥천국

        안녕하세요 광고입니다
        """
        let drafts = CardMessageParser.parseMany(text, today: today)
        #expect(drafts.count == 2)
        #expect(drafts.map(\.amount) == [950_000, 8_500])
    }

    @Test func alertDetection() {
        #expect(CardMessageParser.looksLikeAlert("신한카드(1234)승인 홍*동 8,500원 12/01 12:30 김밥천국"))
        #expect(CardMessageParser.looksLikeAlert("TK 1234 -59,000 VND 05/12/26"))
        #expect(!CardMessageParser.looksLikeAlert("커피 4,000원"))
        #expect(!CardMessageParser.looksLikeAlert("택시 59.000đ"))
    }

    @Test func noAmountIsNil() {
        #expect(CardMessageParser.parse("인증번호 [123456]을 입력하세요", today: today) == nil)
    }
}

@Suite struct QuickEntryParserTests {
    @Test(arguments: [
        ("커피 4,000원", "커피", "4000", "KRW"),
        ("점심 12000", "점심", "12000", ""),
        ("택시 59.000đ", "택시", "59000", "VND"),
        ("4,500 김밥", "김밥", "4500", ""),
        ("주유 5만원", "주유", "50000", "KRW"),
        ("lunch $12.50", "lunch", "12.5", "USD"),
        ("9,000원 커피 2잔", "커피 2잔", "9000", "KRW"),
        ("2인 점심 30,000원", "2인 점심", "30000", "KRW"),
    ])
    func parses(input: String, content: String, amount: String, currency: String) throws {
        let result = try #require(QuickEntryParser.parse(input))
        #expect(result.content == content)
        #expect(result.amount == Decimal(string: amount))
        #expect(result.currency?.rawValue ?? "" == currency)
    }

    @Test func noNumber() {
        #expect(QuickEntryParser.parse("커피") == nil)
    }
}

@Suite struct MessageAccountMatcherTests {
    let shinhan = MessageAccountMatcher.Candidate(id: UUID(), name: "신한카드", currency: .krw)
    let kb = MessageAccountMatcher.Candidate(id: UUID(), name: "국민 1234", currency: .krw)
    let tcb = MessageAccountMatcher.Candidate(id: UUID(), name: "Techcombank_VN", currency: .vnd)

    @Test func byIssuerDigitsAndCurrency() {
        let accounts = [shinhan, kb, tcb]
        #expect(MessageAccountMatcher.match(MessageDraft(kind: .expense, amount: 1, currency: .krw, issuer: "신한카드"), in: accounts) == shinhan.id)
        #expect(MessageAccountMatcher.match(MessageDraft(kind: .expense, amount: 1, currency: .krw, issuer: "KB국민카드", cardDigits: "1234"), in: accounts) == kb.id)
        #expect(MessageAccountMatcher.match(MessageDraft(kind: .expense, amount: 1, currency: .vnd), in: accounts) == tcb.id)
        #expect(MessageAccountMatcher.match(MessageDraft(kind: .expense, amount: 1, currency: .krw, issuer: "현대카드"), in: accounts) == nil)
    }

    @Test func shortIssuerDoesNotMatchUnrelatedAccount() {
        let cash = MessageAccountMatcher.Candidate(id: UUID(), name: "Cash", currency: .krw)
        let samsung = MessageAccountMatcher.Candidate(id: UUID(), name: "삼성", currency: .krw, isCard: true)
        // 'S카드' → 's' 한 글자는 이름 비교에 쓰지 않는다.
        #expect(MessageAccountMatcher.match(MessageDraft(kind: .expense, amount: 1, currency: .krw, issuer: "S카드"), in: [cash, samsung]) == nil)
    }

    @Test func cardMessageGoesToCardAccountNotBank() {
        let bank = MessageAccountMatcher.Candidate(id: UUID(), name: "신한은행", currency: .krw)
        let card = MessageAccountMatcher.Candidate(id: UUID(), name: "신한 체크", currency: .krw, isCard: true)
        #expect(MessageAccountMatcher.match(MessageDraft(kind: .expense, amount: 1, currency: .krw, issuer: "신한카드"), in: [bank, card]) == card.id)
        // 카드 계좌가 없으면 은행 계좌로 보내지 않는다.
        #expect(MessageAccountMatcher.match(MessageDraft(kind: .expense, amount: 1, currency: .krw, issuer: "신한카드"),
                                            in: [bank, MessageAccountMatcher.Candidate(id: UUID(), name: "현금", currency: .krw)]) == nil)
        // 은행 문자는 은행 계좌로.
        #expect(MessageAccountMatcher.match(MessageDraft(kind: .income, amount: 1, currency: .krw, issuer: "신한은행"), in: [bank, card]) == bank.id)
    }
}

@Suite struct VNDIssuerTests {
    let today = LocalDay(year: 2026, month: 12, day: 6)!

    @Test func shortBankNameNeedsWordBoundary() throws {
        let draft = try #require(CardMessageParser.parse("Shinhan: TK 1234 -50,000 VND 05/12/26, December statement. ND: grab", today: today))
        #expect(draft.issuer == "Shinhan")
        let mb = try #require(CardMessageParser.parse("MB: TK 9876 +1,000,000 VND 05/12/26 ND: luong", today: today))
        #expect(mb.issuer == "MB")
    }
}
