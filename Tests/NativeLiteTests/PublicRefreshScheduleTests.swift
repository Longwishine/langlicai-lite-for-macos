import XCTest
@testable import NativeLite

final class PublicRefreshScheduleTests:XCTestCase {
    func testPublicRefreshInterval() {
        let start=Date(timeIntervalSince1970:1_800_000_000)
        XCTAssertTrue(PublicRefreshSchedule.due(last:nil,now:start))
        XCTAssertFalse(PublicRefreshSchedule.due(last:start,now:start.addingTimeInterval(59)))
        XCTAssertTrue(PublicRefreshSchedule.due(last:start,now:start.addingTimeInterval(60)))
        XCTAssertTrue(PublicRefreshSchedule.due(last:start,now:start.addingTimeInterval(-1)))
    }
}
