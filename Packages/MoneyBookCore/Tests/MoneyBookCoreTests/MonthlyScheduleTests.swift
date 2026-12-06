import Testing
@testable import MoneyBookCore

private func d(_ iso: String) -> LocalDay { LocalDay(iso: iso)! }

@Suite struct MonthlyScheduleTests {
    @Test func monthlyFromStart() {
        let s = MonthlySchedule(dayOfMonth: 25, start: d("2026-09-10"))
        #expect(s.occurrences(after: nil, through: d("2026-12-06")).map(\.iso) == ["2026-09-25", "2026-10-25", "2026-11-25"])
    }

    @Test func continuesAfterLastGenerated() {
        let s = MonthlySchedule(dayOfMonth: 25, start: d("2026-09-10"))
        #expect(s.occurrences(after: d("2026-10-25"), through: d("2026-12-25")).map(\.iso) == ["2026-11-25", "2026-12-25"])
        #expect(s.occurrences(after: d("2026-11-25"), through: d("2026-12-06")).isEmpty)
    }

    @Test func clampsToMonthEnd() {
        let s = MonthlySchedule(dayOfMonth: 31, start: d("2026-01-01"))
        #expect(s.occurrences(after: nil, through: d("2026-04-30")).map(\.iso)
                == ["2026-01-31", "2026-02-28", "2026-03-31", "2026-04-30"])
        #expect(MonthlySchedule(dayOfMonth: 30, start: d("2028-02-01")).day(in: YearMonth(year: 2028, month: 2)).iso == "2028-02-29")
    }

    @Test func respectsEnd() {
        let s = MonthlySchedule(dayOfMonth: 5, start: d("2026-01-01"), end: d("2026-03-04"))
        #expect(s.occurrences(after: nil, through: d("2026-12-31")).map(\.iso) == ["2026-01-05", "2026-02-05"])
        #expect(s.nextOccurrence(onOrAfter: d("2026-02-06")) == nil)
    }

    @Test func nextOccurrence() {
        let s = MonthlySchedule(dayOfMonth: 15, start: d("2026-01-01"))
        #expect(s.nextOccurrence(onOrAfter: d("2026-12-06"))?.iso == "2026-12-15")
        #expect(s.nextOccurrence(onOrAfter: d("2026-12-15"))?.iso == "2026-12-15")
        #expect(s.nextOccurrence(onOrAfter: d("2026-12-16"))?.iso == "2027-01-15")
    }
}
