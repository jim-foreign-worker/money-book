import Foundation

/// 시간대와 무관한 '날짜' 값. 거래일과 환율 고시일을 나타낸다.
///
/// 거래일은 입력한 기기의 시간대 기준 날짜로 고정해 저장한다.
/// 나중에 다른 시간대에서 열어도 거래일(=적용 환율 날짜)이 바뀌지 않게 하기 위해서다.
public struct LocalDay: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        guard (1...12).contains(month), (1...31).contains(day),
              let date = LocalDay.utcCalendar.date(from: DateComponents(year: year, month: month, day: day))
        else { return nil }
        let back = LocalDay.utcCalendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == year, back.month == month, back.day == day else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// 주어진 시각을 해당 달력(기본: 기기 시간대)의 날짜로 바꾼다.
    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.year = c.year!
        self.month = c.month!
        self.day = c.day!
    }

    /// "yyyy-MM-dd" 형식.
    public init?(iso: String) {
        let parts = iso.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2])
        else { return nil }
        self.init(year: y, month: m, day: d)
    }

    /// 1970-01-01부터 지난 일수.
    public init(dayNumber: Int) {
        let date = Date(timeIntervalSince1970: TimeInterval(dayNumber) * 86_400)
        self.init(date, calendar: LocalDay.utcCalendar)
    }

    public var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var description: String { iso }

    public var dayNumber: Int {
        let date = LocalDay.utcCalendar.date(from: DateComponents(year: year, month: month, day: day))!
        return Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
    }

    public func adding(days: Int) -> LocalDay { LocalDay(dayNumber: dayNumber + days) }

    /// 해당 날짜 0시(주어진 달력 기준)의 시각.
    public func startDate(calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    public var yearMonth: YearMonth { YearMonth(year: year, month: month) }

    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
}

/// 통계의 월 단위.
public struct YearMonth: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public var description: String { String(format: "%04d-%02d", year, month) }
    public var firstDay: LocalDay { LocalDay(year: year, month: month, day: 1)! }
    public var lastDay: LocalDay { next.firstDay.adding(days: -1) }
    public var days: ClosedRange<LocalDay> { firstDay...lastDay }
    public var next: YearMonth { month == 12 ? YearMonth(year: year + 1, month: 1) : YearMonth(year: year, month: month + 1) }
    public var previous: YearMonth { month == 1 ? YearMonth(year: year - 1, month: 12) : YearMonth(year: year, month: month - 1) }

    public static func < (lhs: YearMonth, rhs: YearMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
}
