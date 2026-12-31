import XCTest
@testable import NativeLite

final class PortfolioTrendSignatureTests:XCTestCase {
    func testCashRatesAndPositionsInvalidateHistory() {
        let a=Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:2,cost:300)
        let b=Position(symbol:"MSFT",name:"Microsoft",currency:.usd,shares:3,cost:900)
        let fx=FX(cny:7,hkd:8,sourceTime:Date(timeIntervalSince1970:1))
        func key(_ p:[Position],_ cash:[Currency:Decimal],_ rate:FX?) -> String {
            PortfolioTrendSignature.make(positions:p,cash:cash,fx:rate,currency:.cny,range:"全天",preview:false)
        }
        let baseline=key([a,b],[.usd:10],fx)
        XCTAssertEqual(baseline,key([b,a],[.usd:10],fx))
        XCTAssertNotEqual(baseline,key([a,b],[.usd:11],fx))
        XCTAssertNotEqual(baseline,key([a,b],[.cny:10],fx))
        var changed=fx
        changed.cny=8
        XCTAssertNotEqual(baseline,key([a,b],[.usd:10],changed))
        XCTAssertNotEqual(baseline,key([a,b],[.usd:10],nil))
        changed=fx
        changed.sourceTime=Date(timeIntervalSince1970:2)
        XCTAssertEqual(baseline,key([a,b],[.usd:10],changed))
        var resized=a
        resized.shares=4
        XCTAssertNotEqual(baseline,key([resized,b],[.usd:10],fx))
    }
}
