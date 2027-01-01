import XCTest
@testable import NativeLite

final class EquityFallbackPolicyTests:XCTestCase {
    func testRequiresExplicitOptInAndSupportedUSPeriod() {
        XCTAssertNil(PortfolioHistory.yahooFallbackPeriod(symbol:"AAPL",period:"day",enabled:false))
        XCTAssertNil(PortfolioHistory.yahooFallbackPeriod(symbol:"600000",period:"day",enabled:true))
        XCTAssertNil(PortfolioHistory.yahooFallbackPeriod(symbol:"HK00700",period:"day",enabled:true))
        XCTAssertNil(PortfolioHistory.yahooFallbackPeriod(symbol:"AAPL",period:"m5",enabled:true))
        XCTAssertNil(PortfolioHistory.yahooFallbackPeriod(symbol:"AAPL?x=1",period:"day",enabled:true))
        XCTAssertEqual(PortfolioHistory.yahooFallbackPeriod(symbol:"AAPL",period:"week",enabled:true),.week)
        XCTAssertEqual(PortfolioHistory.yahooFallbackPeriod(symbol:"BRK.B",period:"month",enabled:true),.month)
    }
}
