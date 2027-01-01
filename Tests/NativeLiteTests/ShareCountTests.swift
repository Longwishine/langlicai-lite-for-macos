import XCTest
@testable import NativeLite

final class ShareCountTests: XCTestCase {
    func testLargePortfolioRetainsEveryHolding() {
        XCTAssertEqual(HoldingShareLayout.visibleCount(15),15)
        XCTAssertEqual(HoldingShareLayout.visibleCount(50),50)
    }
}
