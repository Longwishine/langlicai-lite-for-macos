import XCTest
@testable import NativeLite

final class StockPriceFormatTests:XCTestCase {
    func testAndroidPricePrecision() {
        XCTAssertEqual(StockPriceFormat.number(235),"235.00")
        XCTAssertEqual(StockPriceFormat.number(0.001),"0.001")
        XCTAssertEqual(StockPriceFormat.number(12.345),"12.345")
        XCTAssertEqual(StockPriceFormat.number(.nan),"—")
        XCTAssertEqual(StockPriceFormat.number(.infinity),"—")
    }
}
