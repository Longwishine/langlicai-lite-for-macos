import XCTest
@testable import NativeLite

final class LiteContentLayoutTests: XCTestCase {
    func testSplitBeginsOnlyWhenBothColumnsHaveRoom() {
        XCTAssertFalse(LiteContentLayout.isSplit(959))
        XCTAssertTrue(LiteContentLayout.isSplit(960))
        XCTAssertFalse(LiteContentLayout.isSplit(LiteContentLayout.contentWidth(341,page:.overview)))
        XCTAssertFalse(LiteContentLayout.isSplit(LiteContentLayout.contentWidth(720,page:.holdings)))
        XCTAssertTrue(LiteContentLayout.isSplit(LiteContentLayout.contentWidth(1100,page:.overview)))
    }

    func testOnlyPortfolioPagesUseExpandedWidth() {
        XCTAssertEqual(LiteContentLayout.contentWidth(1600,page:.overview),1440)
        XCTAssertEqual(LiteContentLayout.contentWidth(1600,page:.holdings),1440)
        XCTAssertEqual(LiteContentLayout.contentWidth(1600,page:.market),1080)
        XCTAssertEqual(LiteContentLayout.contentWidth(20,page:.overview),0)
    }
}
