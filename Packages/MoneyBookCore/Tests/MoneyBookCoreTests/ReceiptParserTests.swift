import Foundation
import Testing
@testable import MoneyBookCore

private let today = LocalDay(iso: "2026-12-06")!

@Suite struct ReceiptParserTests {
    @Test func koreanCardReceipt() {
        let draft = ReceiptParser.parse(lines: [
            "[고객용]",
            "스타벅스 강남역점",
            "사업자번호: 123-45-67890 대표: 홍길동",
            "TEL: 02-123-4567",
            "2024-03-15 14:22:31",
            "아메리카노 2 9,000",
            "카페라떼 1 5,000",
            "합계 14,000",
            "부가세 1,273",
            "받을금액 14,000",
            "카드승인 14,000",
        ], today: today)
        #expect(draft.day?.iso == "2024-03-15")
        #expect(draft.amount == 14_000)
        #expect(draft.amountSource == .totalKeyword)
        #expect(draft.currency == .krw)
        #expect(draft.merchant == "스타벅스 강남역점")
    }

    @Test func koreanPOSWithAmountOnNextLine() {
        let draft = ReceiptParser.parse(lines: [
            "이마트 성수점",
            "영수증",
            "24/11/02 18:05",
            "우유 2,980",
            "결제금액",
            "52,300원",
            "받은금액 60,000",
            "거스름돈 7,700",
        ], today: today)
        #expect(draft.day?.iso == "2024-11-02")
        #expect(draft.amount == 52_300)
        #expect(draft.currency == .krw)
        #expect(draft.merchant == "이마트 성수점")
    }

    @Test func merchantLabel() {
        let draft = ReceiptParser.parse(lines: ["신용카드 매출전표", "가맹점명: 김밥천국 성수점", "2026.12.01", "합계금액 8,000원"],
                                        today: today)
        #expect(draft.merchant == "김밥천국 성수점")
        #expect(draft.day?.iso == "2026-12-01")
        #expect(draft.amount == 8_000)
    }

    @Test func vietnameseReceipt() {
        let draft = ReceiptParser.parse(lines: [
            "HÓA ĐƠN BÁN HÀNG",
            "Phở Thìn Bờ Hồ",
            "Đ/c: 13 Lò Đúc, Hà Nội",
            "Ngày: 05/12/2026 12:30",
            "Phở bò 2 x 50.000 100.000",
            "Trà đá 2 x 5.000 10.000",
            "Tổng cộng: 110.000đ",
            "Tiền khách đưa: 200.000",
            "Tiền thừa: 90.000",
        ], today: today)
        #expect(draft.day?.iso == "2026-12-05")
        #expect(draft.amount == 110_000)
        #expect(draft.currency == .vnd)
        #expect(draft.merchant == "Phở Thìn Bờ Hồ")
    }

    @Test func vietnameseWithoutDiacritics() {
        // OCR이 성조를 빠뜨려도 읽는다.
        let draft = ReceiptParser.parse(lines: ["Highlands Coffee", "Ngay 01/12/2026", "TONG CONG 65.000 VND"], today: today)
        #expect(draft.amount == 65_000)
        #expect(draft.currency == .vnd)
        #expect(draft.day?.iso == "2026-12-01")
    }

    @Test func usReceipt() {
        let draft = ReceiptParser.parse(lines: [
            "TRADER JOE'S",
            "123 MAIN ST",
            "12/05/2026 3:15 PM",
            "BANANA 0.99",
            "MILK 3.49",
            "SUBTOTAL 4.48",
            "TAX 0.27",
            "TOTAL $4.75",
            "CASH $10.00",
            "CHANGE $5.25",
        ], today: today)
        #expect(draft.day?.iso == "2026-12-05")  // 미국식 월/일
        #expect(draft.amount == Decimal(string: "4.75"))
        #expect(draft.currency == .usd)
        #expect(draft.merchant == "TRADER JOE'S")
    }

    @Test func fallsBackToLargestAmount() {
        let draft = ReceiptParser.parse(lines: ["동네마트", "2024.05.01", "사과 3,000", "배 12,000원", "거스름돈 88,000"],
                                        today: today)
        #expect(draft.amount == 12_000)
        #expect(draft.amountSource == .largestAmount)
    }

    @Test func ignoresFutureDatesAndPhoneNumbers() {
        let draft = ReceiptParser.parse(lines: ["유효기간 2030-01-01", "TEL 010-1234-5678", "2026-11-30", "합계 5,500"],
                                        today: today)
        #expect(draft.day?.iso == "2026-11-30")
        #expect(draft.amount == 5_500)
    }

    @Test func nothingFound() {
        let draft = ReceiptParser.parse(lines: ["감사합니다"], today: today)
        #expect(draft.day == nil)
        #expect(draft.amount == nil)
        #expect(draft.merchant == nil)
    }

    @Test(arguments: [
        ("12,000", "12000"), ("110.000", "110000"), ("1,234.56", "1234.56"), ("4.75", "4.75"), ("1.234,5", "1234.5"),
    ])
    func tokens(input: String, expected: String) {
        #expect(ReceiptParser.amountTokens(in: "x \(input) y").first?.value == Decimal(string: expected))
    }

    @Test func tokensSkipDatesTimesPhones() {
        #expect(ReceiptParser.amountTokens(in: "2024-03-15 14:22 02-123-4567").isEmpty)
    }
}
