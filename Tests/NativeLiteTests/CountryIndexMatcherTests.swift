import XCTest
@testable import NativeLite

final class CountryIndexMatcherTests:XCTestCase {
    func testCountryCapsulesFromAndroidHeadlines() {
        XCTAssertEqual(CountryIndexMatcher.detect("据纽约时报：美国官员和以色列官员表示").map(\.label),["美国"])
        XCTAssertEqual(CountryIndexMatcher.detect("英国央行与美国市场").map(\.label),["英国","美国"])
        XCTAssertEqual(CountryIndexMatcher.detect("US stocks and UK markets").map(\.flagCode),["US","GB"])
        XCTAssertTrue(CountryIndexMatcher.detect("business music").isEmpty)
    }
    func testIndexTakesPrecedenceOverCountryAndRespectsLimit() {
        XCTAssertEqual(CountryIndexMatcher.detect("美国标普500与道指上涨").map(\.label),["标普500","道指"])
        XCTAssertEqual(CountryIndexMatcher.detect("日本、英国、美国",limit:2).count,2)
        XCTAssertTrue(CountryIndexMatcher.detect("美国",limit:0).isEmpty)
    }
}
