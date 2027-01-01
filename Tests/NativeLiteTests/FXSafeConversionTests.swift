import Foundation
import XCTest
@testable import NativeLite

final class FXSafeConversionTests:XCTestCase {
    func testOnlyRequiredRatesAreValidated() {
        let fx=FX(cny:7,hkd:0,sourceTime:Date(timeIntervalSince1970:0))
        XCTAssertEqual(fx.safeConvert(14,from:.cny,to:.usd),2)
        XCTAssertEqual(fx.safeConvert(2,from:.usd,to:.cny),14)
        XCTAssertNil(fx.safeConvert(2,from:.usd,to:.hkd))
        XCTAssertNil(fx.safeConvert(14,from:.cny,to:.hkd))
        let other=FX(cny:-1,hkd:8,sourceTime:Date())
        XCTAssertEqual(other.safeConvert(16,from:.hkd,to:.usd),2)
        XCTAssertNil(other.safeConvert(1,from:.usd,to:.cny))
    }

    func testZeroAndSameCurrencyDoNotRequireRates() {
        let fx=FX(cny:0,hkd:0,sourceTime:Date())
        XCTAssertEqual(fx.safeConvert(0,from:.cny,to:.hkd),0)
        XCTAssertEqual(fx.safeConvert(-12,from:.cny,to:.cny),-12)
        XCTAssertEqual(fx.safeConvert(5,from:.usd,to:.usd),5)
        XCTAssertNil(fx.safeConvert(Decimal.nan,from:.usd,to:.usd))
    }

    func testCrossCurrencyAndNegativeAmounts() {
        let fx=FX(cny:7,hkd:8,sourceTime:Date())
        XCTAssertEqual(fx.safeConvert(14,from:.cny,to:.hkd),16)
        XCTAssertEqual(fx.safeConvert(-16,from:.hkd,to:.cny),-14)
        let invalid=FX(cny:.nan,hkd:8,sourceTime:Date())
        XCTAssertNil(invalid.safeConvert(1,from:.cny,to:.usd))
        XCTAssertEqual(invalid.safeConvert(8,from:.hkd,to:.usd),1)
    }
}
