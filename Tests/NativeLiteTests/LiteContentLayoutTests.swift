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
        XCTAssertEqual(LiteContentLayout.contentWidth(1600,page:.overview),1578)
        XCTAssertEqual(LiteContentLayout.contentWidth(2200,page:.overview),2178)
        XCTAssertEqual(LiteContentLayout.contentWidth(1600,page:.holdings),1440)
        XCTAssertEqual(LiteContentLayout.contentWidth(1600,page:.market),1080)
        XCTAssertEqual(LiteContentLayout.contentWidth(20,page:.overview),0)
    }

    func testAndroidCardBreakpointsUseReferencePointScale() {
        XCTAssertEqual(LiteContentLayout.androidPoints(600),562.5,accuracy:0.001)
        XCTAssertEqual(LiteContentLayout.androidPoints(540),506.25,accuracy:0.001)
        XCTAssertFalse(LiteContentLayout.isCardSplit(562.49))
        XCTAssertTrue(LiteContentLayout.isCardSplit(562.5))
        XCTAssertFalse(LiteContentLayout.isWatchlistSplit(506.24,windowWidth:540))
        XCTAssertTrue(LiteContentLayout.isWatchlistSplit(506.25,windowWidth:540))
        XCTAssertTrue(LiteContentLayout.isWatchlistSplit(500,windowWidth:543.75))
    }

    func testDesktopPresetPairsCardsWithoutSplittingOverviewHeroAndTrend() {
        let width=LiteContentLayout.contentWidth(720,page:.overview)
        XCTAssertEqual(width,698)
        XCTAssertTrue(LiteContentLayout.isCardSplit(width))
        XCTAssertTrue(LiteContentLayout.isWatchlistSplit(width,windowWidth:720))
        XCTAssertFalse(LiteContentLayout.isSplit(width))
        XCTAssertTrue(LiteContentLayout.isSplit(LiteContentLayout.contentWidth(1100,page:.overview)))
        let compact=LiteContentLayout.contentWidth(341,page:.holdings)
        XCTAssertFalse(LiteContentLayout.isCardSplit(compact))
        XCTAssertFalse(LiteContentLayout.isWatchlistSplit(compact,windowWidth:341))
    }
}
