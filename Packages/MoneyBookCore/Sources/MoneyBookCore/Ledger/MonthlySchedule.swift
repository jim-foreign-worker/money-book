import Foundation

/// 고정 지출·수입의 '매월 n일' 일정.
public struct MonthlySchedule: Hashable, Sendable {
    /// 1~31. 그 달에 없는 날(31일, 2월 30일 등)은 그 달 마지막 날로 당긴다.
    public var dayOfMonth: Int
    public var start: LocalDay
    public var end: LocalDay?

    public init(dayOfMonth: Int, start: LocalDay, end: LocalDay? = nil) {
        self.dayOfMonth = min(max(dayOfMonth, 1), 31)
        self.start = start
        self.end = end
    }

    /// 그 달의 기록일.
    public func day(in month: YearMonth) -> LocalDay {
        LocalDay(year: month.year, month: month.month, day: min(dayOfMonth, month.lastDay.day))!
    }

    /// after(포함 안 함) 다음부터 through(포함)까지의 기록일. after가 없으면 시작일부터.
    public func occurrences(after: LocalDay?, through: LocalDay) -> [LocalDay] {
        let lower = max(start, after.map { $0.adding(days: 1) } ?? start)
        let upper = min(through, end ?? through)
        guard lower <= upper else { return [] }
        var result: [LocalDay] = []
        var month = lower.yearMonth
        while month <= upper.yearMonth {
            let day = day(in: month)
            if day >= lower && day <= upper { result.append(day) }
            month = month.next
        }
        return result
    }

    /// on(포함) 이후 첫 기록일. 끝났으면 nil.
    public func nextOccurrence(onOrAfter on: LocalDay) -> LocalDay? {
        let from = max(on, start)
        var month = from.yearMonth
        for _ in 0..<2 {
            let day = day(in: month)
            if day >= from { return (end.map { day <= $0 } ?? true) ? day : nil }
            month = month.next
        }
        return nil
    }
}
