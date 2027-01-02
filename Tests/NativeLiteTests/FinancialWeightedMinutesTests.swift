import XCTest
@testable import NativeLite

final class FinancialWeightedMinutesTests:XCTestCase {
    private func date(_ h:Int,_ m:Int,_ currency:Currency) -> Date {
        ExchangeCalendar.calendar(currency).date(from:DateComponents(year:2026,month:11,day:10,hour:h,minute:m))!
    }
    private func point(_ date:Date,_ price:Double) -> TrendBar {
        TrendBar(date:date,open:price,high:price,low:price,close:price)
    }
    func testMixedMarketsUsePrimarySessionAndOnlyPastPrices() {
        let hk=point(date(15,59,.hkd),20)
        let pre=point(date(9,29,.usd),500)
        let a=point(date(9,30,.usd),100)
        let b=point(date(9,31,.usd).addingTimeInterval(15),101)
        let later=point(date(9,31,.usd).addingTimeInterval(40),102)
        let result=FinancialPlot.weightedMinutes(series:[[hk],[pre,a,b,later]],factors:[2,3],cash:10,currencies:[.hkd,.usd])
        XCTAssertEqual(result.count,2)
        XCTAssertEqual(result.map(\.close),[350,356])
        XCTAssertEqual(result.last?.date,date(9,31,.usd).addingTimeInterval(40))
    }
    func testNoFuturePriceAndInvalidInput() {
        let a=point(date(9,30,.usd),100), b=point(date(9,31,.usd),101)
        let result=FinancialPlot.weightedMinutes(series:[[a,b],[b]],factors:[1,1],cash:0,currencies:[.usd,.usd])
        XCTAssertEqual(result.map(\.close),[202])
        XCTAssertTrue(FinancialPlot.weightedMinutes(series:[[a]],factors:[.nan],cash:0,currencies:[.usd]).isEmpty)
        XCTAssertTrue(FinancialPlot.weightedMinutes(series:[[a]],factors:[1],cash:0,currencies:[]).isEmpty)
    }
    func testExplicitLeadingBackfillRetainsObservationTimeInShortWindow() {
        let t=date(9,30,.usd), later=t.addingTimeInterval(120)
        let a=point(t,100), b=point(later,20)
        let result=FinancialPlot.weightedMinutes(series:[[a,point(later,105)],[b]],factors:[1,2],cash:10,
            currencies:[.usd,.usd],allowPartial:true,backfillLeading:true)
        XCTAssertEqual(result.map(\.date),[t,later])
        XCTAssertEqual(result.map(\.close),[150,155])
        XCTAssertEqual(result.first?.valuationInputs?.last?.observedAt,later)
        XCTAssertEqual(result.first?.valuationInputs?.last?.backfilled,true)
        XCTAssertEqual(result.first?.source,"含首期回填估值")
        XCTAssertEqual(result.last?.valuationInputs?.last?.backfilled,false)
        XCTAssertEqual(FinancialPlot(bars:result,range:.minutes5,markets:[.usd]).bars.count,2)
    }
    func testMixedMarketLeadingBackfillDoesNotMovePrimaryAxisToFuture() {
        let us=date(9,30,.usd), nextUS=us.addingTimeInterval(86400)
        let hk=date(9,30,.hkd).addingTimeInterval(86400)
        let rows=FinancialPlot.weightedMinutes(series:[[point(us,100),point(nextUS,105)],[point(hk,20)]],
            factors:[1,2],cash:10,currencies:[.usd,.hkd],activeMarkets:true,allowPartial:true,backfillLeading:true)
        XCTAssertEqual(rows.map(\.date),[us,nextUS])
        XCTAssertEqual(rows.map(\.close),[150,155])
        XCTAssertEqual(rows.first?.valuationInputs?.last?.observedAt,hk)
        XCTAssertEqual(rows.first?.valuationInputs?.last?.backfilled,true)
        XCTAssertEqual(rows.last?.valuationInputs?.last?.backfilled,false)
    }
    func testSourceAttributionSurvivesWeighting() {
        let t=date(9,30,.usd)
        let a=TrendBar(date:t,open:100,high:100,low:100,close:100,source:"腾讯")
        let b=TrendBar(date:t,open:20,high:20,low:20,close:20,source:"百度")
        let result=FinancialPlot.weightedMinutes(series:[[a],[b]],factors:[1,2],cash:0,currencies:[.usd,.usd])
        XCTAssertEqual(result.first?.close,140)
        XCTAssertTrue(result.first?.source?.contains("腾讯")==true)
        XCTAssertTrue(result.first?.source?.contains("百度")==true)
    }
}
