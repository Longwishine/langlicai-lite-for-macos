import XCTest
@testable import NativeLite

final class PortfolioCoverageTests:XCTestCase {
    func testCandleKeepsKnownTotalCostReferenceWithPartialHistory() {
        XCTAssertEqual(PortfolioCoverage.chartCost(120,candle:true,partial:true),120)
        XCTAssertNil(PortfolioCoverage.chartCost(120,candle:false,partial:true))
        XCTAssertEqual(PortfolioCoverage.chartCost(120,candle:false,partial:false),120)
        XCTAssertNil(PortfolioCoverage.chartCost(nil,candle:true,partial:true))
    }
    private func bar(_ time:Double,_ indices:[Int]?) -> TrendBar {
        let date=Date(timeIntervalSince1970:time)
        return TrendBar(date:date,open:100,high:101,low:99,close:100,
            valuationInputs:indices.map {$0.map {
                TrendValuationInput(positionIndex:$0,currency:.usd,observedAt:date,source:nil,carried:false)
            }})
    }
    func testLatestSegmentDoesNotCompareDifferentHoldings() {
        let bars=[bar(1,[0]),bar(2,[0,1]),bar(3,[0,1]),bar(4,[1,2]),bar(5,[1,2])]
        XCTAssertEqual(PortfolioCoverage.latestSegment(bars,expected:3).map(\.date),
                       bars.suffix(2).map(\.date))
        XCTAssertEqual(PortfolioCoverage.latestSegment(Array(bars.prefix(4)),expected:3).count,1)
    }
    func testUnqualifiedLocalSampleIsFullCoverage() {
        let bars=[bar(1,[0,1]),bar(2,[0,1,2]),bar(3,nil)]
        XCTAssertEqual(PortfolioCoverage.latestSegment(bars,expected:3).count,2)
        XCTAssertTrue(PortfolioCoverage.latestSegment([],expected:3).isEmpty)
    }
    func testSourceIncludesEarlierVisibleCandles() {
        var yahoo=bar(1,[0]), tencent=bar(2,[0])
        yahoo.valuationInputs=[TrendValuationInput(positionIndex:0,currency:.usd,observedAt:yahoo.date,
                                                    source:"Yahoo 前复权",carried:false)]
        tencent.valuationInputs=[TrendValuationInput(positionIndex:0,currency:.usd,observedAt:tencent.date,
                                                      source:"前复权",carried:false)]
        XCTAssertEqual(PortfolioCoverage.candleSource([yahoo]),"Yahoo K 线加权")
        XCTAssertEqual(PortfolioCoverage.candleSource([yahoo,tencent]),"腾讯 / Yahoo K 线加权")
    }
}
