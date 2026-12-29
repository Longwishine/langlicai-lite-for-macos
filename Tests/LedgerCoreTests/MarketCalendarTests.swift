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
