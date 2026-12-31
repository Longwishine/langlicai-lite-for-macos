import XCTest
@testable import NativeLite

final class RealizedAnalysisTests:XCTestCase {
    func testGroupingAndCurrencyOrdering() throws {
        let entries=[
            Entry(kind:.buy,currency:.usd,symbol:"AAPL",name:"Apple",amount:200,shares:2,price:100),
            Entry(kind:.sell,currency:.usd,symbol:"AAPL",name:"Apple",amount:120,shares:1,price:120),
            Entry(kind:.sell,currency:.usd,symbol:"AAPL",name:"Apple",amount:90,shares:1,price:90),
            Entry(kind:.buy,currency:.cny,symbol:"600519",name:"贵州茅台",amount:1000,shares:1,price:1000),
            Entry(kind:.sell,currency:.cny,symbol:"600519",name:"贵州茅台",amount:1100,shares:1,price:1100)
        ]
        let sales=try LedgerState.replay(entries).sales
        let fx=FX(cny:7,hkd:8,sourceTime:Date())
        let groups=RealizedAnalysis.groups(sales,fx:fx,currency:.usd)
        XCTAssertEqual(groups.map(\.symbol),["600519","AAPL"])
        XCTAssertEqual(groups.first?.pnl,100)
        XCTAssertEqual(groups.last?.pnl,10)
        XCTAssertEqual(sales.first?.releasedCost,100)
        XCTAssertEqual(sales.first?.averageCost,100)
        XCTAssertEqual(RealizedAnalysis.sorted(sales,fx:fx,currency:.usd).first?.symbol,"AAPL")
        XCTAssertEqual(RealizedAnalysis.groups(sales,fx:nil,currency:.usd).count,2)
    }
}
