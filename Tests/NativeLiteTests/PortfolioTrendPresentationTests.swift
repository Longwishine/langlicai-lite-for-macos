import XCTest
@testable import NativeLite

final class PortfolioTrendPresentationTests:XCTestCase {
    @MainActor func testExpansionPreservesRangeAndLoadedBars() async {
        let presentation=PortfolioTrendPresentation()
        let bar=TrendBar(date:Date(timeIntervalSince1970:100),open:10,high:12,low:9,close:11)
        presentation.range="周K"
        presentation.bars=[bar]
        presentation.isExpanded=true
        XCTAssertEqual(presentation.range,"周K")
        XCTAssertEqual(presentation.bars,[bar])
        presentation.range="月K"
        presentation.isExpanded=false
        XCTAssertEqual(presentation.range,"月K")
        XCTAssertEqual(presentation.bars,[bar])
    }

    func testFullscreenChartRespondsToWindowHeight() {
        XCTAssertEqual(PortfolioTrendFullscreen.chartHeight(availableHeight:480),254)
        XCTAssertEqual(PortfolioTrendFullscreen.chartHeight(availableHeight:800),574)
        XCTAssertEqual(PortfolioTrendFullscreen.chartHeight(availableHeight:100),80)
    }
}
