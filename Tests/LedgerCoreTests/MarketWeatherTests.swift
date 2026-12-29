import LedgerCore
import XCTest

final class MarketWeatherTests: XCTestCase {
    func testWeatherExcludesInvalidSamples() {
        let score = MarketWeather.score([.init(change: 1), .init(change: .nan), .init(change: 5, weight: 0)])
        XCTAssertEqual(score?.count, 1)
        XCTAssertEqual(score?.temperature, 29)
        XCTAssertEqual(score?.label, "晴朗")
        XCTAssertNil(MarketWeather.score([]))
    }

    func testWeakBreadthAndConcentratedLoss() {
        let index = MarketWeather.score([.init(change: 1), .init(change: -4)])
        let holdings = MarketWeather.score([.init(change: 1, weight: 1), .init(change: -4, weight: 9)], holdings: true)
        XCTAssertLessThan(holdings?.temperature ?? 100, index?.temperature ?? -100)
    }
}
