import XCTest
@testable import NativeLite

/// Independent closure ranges transcribed from the exchange notices.
/// Sources are recorded in PARITY.md under the 2027 calendar audit.
final class Official2027CalendarTests: XCTestCase {
    private struct Range {
        let first: String
        let last: String
        init(_ first: String, _ last: String? = nil) {
            self.first = "2027-" + first
            self.last = "2027-" + (last ?? first)
        }
        func contains(_ key: String) -> Bool { first <= key && key <= last }
    }

    func testEvery2027CivilDateAgainstExchangeNotices() throws {
        let schedules: [(Currency, [Range], Set<String>, Int)] = [
            (.cny, [Range("01-01","01-03"), Range("02-05","02-13"),
                     Range("04-03","04-05"), Range("05-01","05-05"),
                     Range("06-09"), Range("09-15"), Range("10-01","10-07")], [], 900),
            (.hkd, [Range("01-01"), Range("02-08","02-09"), Range("03-26"),
                     Range("03-29"), Range("04-05"), Range("05-13"), Range("06-09"),
                     Range("07-01"), Range("09-16"), Range("10-01"), Range("10-08"),
                     Range("12-27")], ["2027-02-05","2027-12-24","2027-12-31"], 970),
            (.usd, [Range("01-01"), Range("01-18"), Range("02-15"), Range("03-26"),
                     Range("05-31"), Range("06-18"), Range("07-05"), Range("09-06"),
                     Range("11-25"), Range("12-24")], ["2027-11-26"], 960)
        ]
        for (market, closures, shortDays, regularClose) in schedules {
            let cal = ExchangeCalendar.calendar(market)
            var date = ExchangeCalendar.date(2027,1,1,cal)
            let end = ExchangeCalendar.date(2028,1,1,cal)
            var checked = 0
            while date < end {
                let key = ExchangeCalendar.dayKey(date,market)
                let weekday = cal.component(.weekday,from:date)
                let open = weekday != 1 && weekday != 7 && !closures.contains { $0.contains(key) }
                XCTAssertEqual(ExchangeCalendar.tradingDay(date,market),open,"\(market) \(key)")
                if open {
                    let close = ExchangeCalendar.close(date,market)
                    let minute = cal.component(.hour,from:close)*60 + cal.component(.minute,from:close)
                    let expected = shortDays.contains(key) ? (market == .hkd ? 730 : 780) : regularClose
                    XCTAssertEqual(minute,expected,"\(market) \(key)")
                    XCTAssertEqual(ExchangeCalendar.latestClosed(close,market),date,"\(market) \(key)")
                    let before = close.addingTimeInterval(-1)
                    let previous = try XCTUnwrap(ExchangeCalendar.previous(date,market))
                    XCTAssertEqual(ExchangeCalendar.latestClosed(before,market),previous,"\(market) \(key)")
                }
                checked += 1
                date = try XCTUnwrap(cal.date(byAdding:.day,value:1,to:date))
            }
            XCTAssertEqual(checked,365)
        }
    }

    func testUSShortSessionAndHolidayPhases() throws {
        let iso = ISO8601DateFormatter()
        for (stamp, phase) in [
            ("2027-11-26T17:59:59Z",ExchangeCalendar.Phase.regular),
            ("2027-11-26T18:00:00Z",.post),
            ("2027-11-26T21:59:59Z",.post),
            ("2027-11-26T22:00:00Z",.closed),
            ("2027-11-29T01:00:00Z",.night),
            ("2027-12-24T15:00:00Z",.closed),
            ("2027-12-27T14:30:00Z",.regular)
        ] {
            XCTAssertEqual(ExchangeCalendar.phase(try XCTUnwrap(iso.date(from:stamp))),phase,stamp)
        }
    }
}
