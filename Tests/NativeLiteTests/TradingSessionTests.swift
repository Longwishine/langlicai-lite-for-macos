import XCTest
@testable import NativeLite

final class TradingSessionTests:XCTestCase {
    private func ny(_ value:String) -> Date {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX")
        f.timeZone=TimeZone(identifier:"America/New_York")
        f.dateFormat="yyyy-MM-dd HH:mm"
        return f.date(from:value)!
    }
    func testSessionBoundariesAndCountdown() {
        let regular=TradingSession.resolve(ny("2026-12-30 11:00"))
        XCTAssertEqual(regular.title,"盘中")
        XCTAssertEqual(regular.next,"盘后")
        XCTAssertEqual(regular.countdown(at:ny("2026-12-30 11:00")),"05:00:00")
        XCTAssertEqual(regular.progress(at:ny("2026-12-30 09:30")),0,accuracy:0.001)
        XCTAssertEqual(TradingSession.resolve(ny("2026-12-30 08:00")).title,"盘前")
        XCTAssertEqual(TradingSession.resolve(ny("2026-12-30 19:00")).title,"盘后")
        XCTAssertEqual(TradingSession.resolve(ny("2026-12-30 21:00")).title,"夜盘")
        XCTAssertEqual(TradingSession.resolve(ny("2026-12-26 12:00")).title,"周末")
        XCTAssertEqual(TradingSession.resolve(ny("2026-12-25 12:00")).title,"休市")
    }
    func testHalfDayAndDST() {
        let half=TradingSession.resolve(ny("2026-11-27 14:00"))
        XCTAssertEqual(half.title,"盘后")
        XCTAssertEqual(half.end,ny("2026-11-27 17:00"))
        let spring=TradingSession.resolve(ny("2027-03-15 10:00"))
        XCTAssertEqual(spring.title,"盘中")
        XCTAssertEqual(spring.end,ny("2027-03-15 16:00"))
    }
}
