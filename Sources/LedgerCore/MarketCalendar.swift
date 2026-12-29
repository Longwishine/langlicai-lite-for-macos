import Foundation

public struct MarketCalendar: Sendable {
    public enum Session: String, Sendable {
        case regular = "盘中"
        case lunch = "午休"
        case premarket = "盘前"
        case postmarket = "盘后"
        case overnight = "夜盘"
        case closed = "休市"
        case unavailable = "日历待更新"
    }

    public let currency: Currency
    private let calendar: Calendar

    public init(currency: Currency) {
        self.currency = currency
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: Self.zone(for: currency)) ?? .gmt
        self.calendar = calendar
    }

    public static func zone(for currency: Currency) -> String {
        switch currency {
        case .USD: return "America/New_York"
        case .CNY: return "Asia/Shanghai"
        case .HKD: return "Asia/Hong_Kong"
        }
    }

    public func tradingDay(_ date: Date) -> Bool? {
        let day = calendar.startOfDay(for: date)
        let year = calendar.component(.year, from: day)
        guard currency == .USD || [2026, 2027].contains(year) else { return nil }
        guard ![1, 7].contains(calendar.component(.weekday, from: day)) else { return false }
        switch currency {
        case .USD: return !usHolidays(year).contains(day)
        case .CNY: return !(year == 2026 ? Self.a2026 : Self.a2027).contains(key(day))
        case .HKD: return !(year == 2026 ? Self.hk2026 : Self.hk2027).contains(key(day))
        }
    }

    public func session(at now: Date) -> Session {
        let day = calendar.startOfDay(for: now)
        guard let isTradingDay = tradingDay(day) else { return .unavailable }
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        if currency == .USD {
            let tomorrow = shift(day, by: 1)
            if (minute >= 1200 && tradingDay(tomorrow) == true) || (minute < 240 && isTradingDay) {
                return .overnight
            }
            guard isTradingDay else { return .closed }
            if (240..<570).contains(minute) { return .premarket }
            let close = closeMinute(day)
            if (570..<close).contains(minute) { return .regular }
            if (close..<(close == 780 ? 1020 : 1200)).contains(minute) { return .postmarket }
            return .closed
        }
        guard isTradingDay else { return .closed }
        let close = closeMinute(day)
        if close == 730 {
            return (570..<close).contains(minute) ? .regular : .closed
        }
        let middayStart = currency == .CNY ? 690 : 720
        if (middayStart..<780).contains(minute) { return .lunch }
        if (570..<middayStart).contains(minute) || (780..<close).contains(minute) { return .regular }
        return .closed
    }

    public func latestRegularClose(asOf now: Date) -> Date? {
        var day = calendar.startOfDay(for: now)
        for _ in 0..<14 {
            guard let trading = tradingDay(day) else { return nil }
            let minutes = closeMinute(day)
            if trading, let close = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
               close <= now { return close }
            day = shift(day, by: -1)
        }
        return nil
    }

    public struct USMarketClosure: Equatable, Sendable {
        public let start: Date
        public let end: Date
        public let spotClose: Date

        public func contains(_ date: Date) -> Bool { start <= date && date < end }
    }

    /// From the last trading day's extended close until the next eligible overnight opens.
    public func usMarketClosure(at now: Date) -> USMarketClosure? {
        guard currency == .USD, let close = latestRegularClose(asOf: now) else { return nil }
        let day = calendar.startOfDay(for: close)
        let cutoff = closeMinute(day) == 780 ? 17 : 20
        guard let start = calendar.date(bySettingHour: cutoff, minute: 0, second: 0, of: day),
              now >= start else { return nil }
        var next = shift(day, by: 1)
        guard tradingDay(next) == false else { return nil }
        for _ in 0..<14 {
            next = shift(next, by: 1)
            if tradingDay(next) == true {
                let evening = shift(next, by: -1)
                guard let end = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: evening),
                      now < end else { return nil }
                return USMarketClosure(start: start, end: end, spotClose: close)
            }
        }
        return nil
    }

    private func closeMinute(_ day: Date) -> Int {
        switch currency {
        case .CNY: return 900
        case .HKD: return Self.hkhalfdays.contains(key(day)) ? 730 : 970
        case .USD:
            let year = calendar.component(.year, from: day)
            let thanksgiving = weekday(5, occurrence: 4, month: 11, year: year)
            let early = day == date(year, 7, 3) || day == date(year, 12, 24) || day == shift(thanksgiving, by: 1)
            return early ? 780 : 960
        }
    }

    private func usHolidays(_ year: Int) -> Set<Date> {
        let newYear = date(year, 1, 1)
        let memorial = date(year, 5, 31)
        let offset = (calendar.component(.weekday, from: memorial) + 5) % 7
        return [
            calendar.component(.weekday, from: newYear) == 7 ? newYear : observed(newYear),
            weekday(2, occurrence: 3, month: 1, year: year),
            weekday(2, occurrence: 3, month: 2, year: year),
            shift(easter(year), by: -2), shift(memorial, by: -offset),
            observed(date(year, 6, 19)), observed(date(year, 7, 4)),
            weekday(2, occurrence: 1, month: 9, year: year),
            weekday(5, occurrence: 4, month: 11, year: year),
            observed(date(year, 12, 25))
        ]
    }

    private func observed(_ day: Date) -> Date {
        switch calendar.component(.weekday, from: day) {
        case 7: return shift(day, by: -1)
        case 1: return shift(day, by: 1)
        default: return day
        }
    }

    private func weekday(_ weekday: Int, occurrence: Int, month: Int, year: Int) -> Date {
        let first = date(year, month, 1)
        let offset = (weekday - calendar.component(.weekday, from: first) + 7) % 7
        return shift(first, by: offset + 7 * (occurrence - 1))
    }

    private func easter(_ year: Int) -> Date {
        let cycle = year % 19
        let century = year / 100
        let remainder = year % 100
        let correction = (century + 8) / 25
        let moon = (19 * cycle + century - century / 4 - (century - correction + 1) / 3 + 15) % 30
        let weekday = (32 + 2 * (century % 4) + 2 * (remainder / 4) - moon - remainder % 4) % 7
        let leap = (cycle + 11 * moon + 22 * weekday) / 451
        let day = moon + weekday - 7 * leap + 114
        return date(year, day / 31, day % 31 + 1)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    private func shift(_ day: Date, by days: Int) -> Date {
        calendar.date(byAdding: .day, value: days, to: day) ?? day
    }

    private func key(_ day: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    private static let a2026: Set<String> = [
        "2026-01-01", "2026-01-02", "2026-02-16", "2026-02-17", "2026-02-18", "2026-02-19", "2026-02-20", "2026-02-23", "2026-04-06", "2026-05-01", "2026-05-04", "2026-05-05", "2026-06-19", "2026-09-25", "2026-10-01", "2026-10-02", "2026-10-05", "2026-10-06", "2026-10-07"
    ]
    private static let hk2026: Set<String> = [
        "2026-01-01", "2026-02-17", "2026-02-18", "2026-02-19", "2026-04-03", "2026-04-06", "2026-04-07", "2026-05-01", "2026-05-25", "2026-06-19", "2026-07-01", "2026-10-01", "2026-10-19", "2026-12-25"
    ]
    private static let a2027: Set<String> = [
        "2027-01-01", "2027-02-05", "2027-02-08", "2027-02-09", "2027-02-10", "2027-02-11", "2027-02-12", "2027-04-05", "2027-05-03", "2027-05-04", "2027-05-05", "2027-06-09", "2027-09-15", "2027-10-01", "2027-10-04", "2027-10-05", "2027-10-06", "2027-10-07"
    ]
    private static let hk2027: Set<String> = [
        "2027-01-01", "2027-02-08", "2027-02-09", "2027-03-26", "2027-03-29", "2027-04-05", "2027-05-13", "2027-06-09", "2027-07-01", "2027-09-16", "2027-10-01", "2027-10-08", "2027-12-27"
    ]
    private static let hkhalfdays: Set<String> = [
        "2026-02-16", "2026-12-24", "2026-12-31", "2027-02-05", "2027-12-24", "2027-12-31"
    ]
}
