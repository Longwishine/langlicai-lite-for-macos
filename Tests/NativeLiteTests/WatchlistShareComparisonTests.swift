import XCTest
@testable import NativeLite

final class WatchlistShareComparisonTests:XCTestCase {
    func testSecondaryUsesOtherPeriodAndSessionLabel() throws {
        let latest=try XCTUnwrap(WatchlistShareComparison.secondary(sinceAdded:true,price:110,reference:80,
            previousClose:100,held:true,session:"盘后"))
        XCTAssertEqual(latest.label,"盘后涨跌")
        XCTAssertEqual(latest.value,"+10.00%")
        let since=try XCTUnwrap(WatchlistShareComparison.secondary(sinceAdded:false,price:110,reference:80,
            previousClose:100,held:true,session:nil))
        XCTAssertEqual(since.label,"开仓至今")
        XCTAssertEqual(since.value,"+37.50%")
    }
    func testMissingBasisAndNegativeReturn() throws {
        XCTAssertNil(WatchlistShareComparison.secondary(sinceAdded:true,price:10,reference:8,
            previousClose:nil,held:false,session:nil))
        XCTAssertNil(WatchlistShareComparison.secondary(sinceAdded:false,price:10,reference:0,
            previousClose:8,held:false,session:nil))
        let result=try XCTUnwrap(WatchlistShareComparison.secondary(sinceAdded:false,price:90,reference:100,
            previousClose:95,held:false,session:nil))
        XCTAssertEqual(result.label,"加入至今")
        XCTAssertEqual(result.value,"−10.00%")
    }
}
