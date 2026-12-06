import Foundation
import Testing
@testable import MoneyBookCore

@Suite struct LocalDayTests {
    @Test func isoRoundTrip() {
        let day = LocalDay(iso: "2024-02-29")!
        #expect(day.iso == "2024-02-29")
        #expect(LocalDay(iso: "2023-02-29") == nil)
        #expect(LocalDay(iso: "2024-13-01") == nil)
    }

    @Test func dayArithmetic() {
        let day = LocalDay(iso: "2024-12-31")!
        #expect(day.adding(days: 1).iso == "2025-01-01")
        #expect(LocalDay(dayNumber: day.dayNumber) == day)
        #expect(LocalDay(iso: "1970-01-01")!.dayNumber == 0)
    }

    @Test func dateInTimeZone() {
        // 2024-01-01 15:30 UTC = 하노이 22:30 = 서울 다음 날 00:30
        let instant = Date(timeIntervalSince1970: 1_704_123_000)
        var seoul = Calendar(identifier: .gregorian)
        seoul.timeZone = TimeZone(identifier: "Asia/Seoul")!
        var hanoi = Calendar(identifier: .gregorian)
        hanoi.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        #expect(LocalDay(instant, calendar: seoul).iso == "2024-01-02")
        #expect(LocalDay(instant, calendar: hanoi).iso == "2024-01-01")
    }

    @Test func yearMonth() {
        let feb = YearMonth(year: 2024, month: 2)
        #expect(feb.lastDay.iso == "2024-02-29")
        #expect(YearMonth(year: 2024, month: 12).next == YearMonth(year: 2025, month: 1))
        #expect(YearMonth(year: 2024, month: 1).previous == YearMonth(year: 2023, month: 12))
    }
}

@Suite struct CurrencyTests {
    @Test func parsing() {
        #expect(CurrencyCode(String(" usd "))?.rawValue == "USD")
        #expect(CurrencyCode(String("US")) == nil)
        #expect(CurrencyCode(String("12A")) == nil)
    }

    @Test func minorUnits() {
        #expect(CurrencyCode.krw.minorUnits == 0)
        #expect(CurrencyCode.vnd.minorUnits == 0)
        #expect(CurrencyCode.usd.minorUnits == 2)
        #expect(CurrencyCode(String("KWD"))!.minorUnits == 3)
    }

    @Test func displayRounding() {
        #expect(Money(Decimal(string: "1234.5")!, .krw).roundedForDisplay == 1235)
        #expect(Money(Decimal(string: "1.005")!, .usd).roundedForDisplay == Decimal(string: "1.01")!)
    }
}

@Suite struct DecimalTextTests {
    @Test func storage() {
        #expect(DecimalText.decode("12345.67") == Decimal(string: "12345.67"))
        #expect(DecimalText.decode("12abc") == nil)
        #expect(DecimalText.decode("1,000") == nil)
        #expect(DecimalText.encode(Decimal(string: "0.1")! + Decimal(string: "0.2")!) == "0.3")
    }

    @Test(arguments: [
        ("12,000", "12000"), ("₩12,000", "12000"), ("12,000원", "12000"), ("$1.50", "1.5"),
        ("1,000 KRW", "1000"), ("(1,000)", "-1000"), ("−500", "-500"), ("-1,234.5", "-1234.5"),
        ("1.234.567", "1234567"), ("1.234.567 ₫", "1234567"), ("1.234,56", "1234.56"),
        ("12,5", "12.5"), ("+300", "300"), ("0.05", "0.05"),
    ])
    func amounts(input: String, expected: String) {
        #expect(DecimalText.parseAmount(input) == Decimal(string: expected))
    }

    @Test(arguments: ["", "abc", "1,2,3", "1.2.3", "--5"])
    func invalidAmounts(input: String) {
        #expect(DecimalText.parseAmount(input) == nil)
    }
}
