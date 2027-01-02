import XCTest
@testable import NativeLite

final class NightSessionPresentationTests:XCTestCase {
    func testOnlyUnresolvedStatusesHaveRowLabels() {
        XCTAssertEqual(NightEvidenceStatus.noTrade.rowLabel,"夜盘暂未成交")
        XCTAssertEqual(NightEvidenceStatus.unavailable.rowLabel,"夜盘暂未获取报价")
        XCTAssertNil(NightEvidenceStatus.trading.rowLabel)
        XCTAssertNil(NightEvidenceStatus.snapshot.rowLabel)
    }
}
