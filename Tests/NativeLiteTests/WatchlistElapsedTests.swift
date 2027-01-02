import XCTest
@testable import NativeLite

final class WatchlistElapsedTests:XCTestCase {
    func testMissingAndroidTimestampDoesNotBecomeDecadesOfHolding() {
        let now=Date(timeIntervalSince1970:1_800_000_000)
        XCTAssertEqual(WatchlistElapsed.label(start:nil,now:now),"")
        XCTAssertEqual(WatchlistElapsed.label(start:Date(timeIntervalSince1970:0),now:now),"")
        XCTAssertEqual(WatchlistElapsed.label(start:now.addingTimeInterval(1),now:now),"")
        XCTAssertEqual(WatchlistElapsed.label(start:now,now:now),"（0d）")
        XCTAssertEqual(WatchlistElapsed.label(start:now.addingTimeInterval(-172_801),now:now),"（2d）")
    }
}
