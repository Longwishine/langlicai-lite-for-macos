import XCTest
@testable import NativeLite

final class OverviewColumnsTests: XCTestCase {
    func testDesktopTrendReceivesRemainingWidth() {
        for width:CGFloat in [960, 1100, 1440] {
            let columns=OverviewColumns.widths(width)
            XCTAssertEqual(columns.summary+14+columns.trend,width,accuracy:0.001)
            XCTAssertGreaterThan(columns.trend,columns.summary)
            XCTAssertGreaterThanOrEqual(columns.summary,300)
            XCTAssertLessThanOrEqual(columns.summary,420)
        }
    }

    func testSummaryStopsGrowingOnLargeWindows() {
        let small=OverviewColumns.widths(960)
        let large=OverviewColumns.widths(1440)
        XCTAssertEqual(large.summary,420)
        XCTAssertEqual(large.trend-small.trend,480-(large.summary-small.summary),accuracy:0.001)
    }

    func testRowHeightAccommodatesEitherColumn() {
        XCTAssertEqual(OverviewColumns.rowHeight(summary:460,trend:370),460)
        XCTAssertEqual(OverviewColumns.rowHeight(summary:280,trend:370),370)
        XCTAssertEqual(OverviewColumns.rowHeight(summary:370,trend:370),370)
        XCTAssertEqual(OverviewColumns.rowHeight(summary:280,trend:370,available:520),520)
        XCTAssertEqual(OverviewColumns.rowHeight(summary:280,trend:370,available:.infinity),370)
        XCTAssertEqual(OverviewColumns.rowHeight(summary:460,trend:370,available:320),460)
    }
}
