import Foundation
import LedgerCore
import XCTest

final class MarketCalendarTests: XCTestCase {
    func testUSFridayHalfDayAndSundayNight() throws {
        let formatter = ISO8601DateFormatter()
        let calendar = MarketCalendar(currency: .USD)
        let afterClose = try XCTUnwrap(formatter.date(from: "2026-11-27T18:01:00Z"))
        XCTAssertEqual(calendar.session(at: afterClose), .postmarket)
        let overnight = try XCTUnwrap(formatter.date(from: "2026-11-30T01:01:00Z"))
        XCTAssertEqual(calendar.session(at: overnight), .overnight)
        XCTAssertEqual(calendar.latestRegularClose(asOf: overnight),
                       formatter.date(from: "2026-11-27T18:00:00Z"))
    }

    func testUnknownCalendarAndHongKongChristmasEve() throws {
        let formatter = ISO8601DateFormatter()
        let hongKong = MarketCalendar(currency: .HKD)
        XCTAssertEqual(hongKong.session(at: try XCTUnwrap(formatter.date(from: "2026-12-24T04:35:00Z"))), .closed)
        XCTAssertEqual(hongKong.session(at: try XCTUnwrap(formatter.date(from: "2028-02-15T02:00:00Z"))), .unavailable)
    }
}

extension MarketCalendarTests {
    func testHolidayAndWeekendReferenceBoundariesUseExchangeTime() throws {
        let formatter = ISO8601DateFormatter()
        func date(_ value: String) throws -> Date { try XCTUnwrap(formatter.date(from: value)) }
        let calendar = MarketCalendar(currency: .USD)
        let fridayStart = try date("2026-11-27T22:00:00Z")
        let sundayEnd = try date("2026-11-30T01:00:00Z")
        let before = fridayStart.addingTimeInterval(-1)
        XCTAssertNil(calendar.usMarketClosure(at: before))
        let window = try XCTUnwrap(calendar.usMarketClosure(at: fridayStart))
        XCTAssertEqual(window.start, fridayStart)
        XCTAssertEqual(window.end, sundayEnd)
        XCTAssertEqual(window.spotClose, try date("2026-11-27T18:00:00Z"))
        XCTAssertFalse(window.contains(sundayEnd))
        XCTAssertNil(calendar.usMarketClosure(at: sundayEnd))

        let holiday = try date("2026-11-26T16:00:00Z")
        let holidayWindow = try XCTUnwrap(calendar.usMarketClosure(at: holiday))
        XCTAssertEqual(holidayWindow.end, try date("2026-11-27T01:00:00Z"))
        XCTAssertNil(MarketCalendar(currency: .CNY).usMarketClosure(at: holiday))
    }
}
