import XCTest
@testable import NativeLite

final class PortfolioFixedCoverageTests:XCTestCase {
    private func date(_ month:Int,_ day:Int) -> Date {
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=TimeZone(secondsFromGMT:0)!
        return cal.date(from:DateComponents(year:2026,month:month,day:day,hour:12))!
    }
    private func bar(_ date:Date,_ value:Double) -> TrendBar {
        TrendBar(date:date,open:value,high:value,low:value,close:value)
    }
    func testNewListingUsesLabeledFirstAvailableEstimateWithoutRetiming() {
        let jan=date(1,15), feb=date(2,15), mar=date(3,15)
        let old=[bar(jan,100),bar(mar,110)]
        let new=[bar(feb,20),bar(mar,30)]
        let rows=FinancialPlot.weightedCandles(series:[old,new],factors:[1,2],cash:10,
            range:.monthly,markets:[.usd,.hkd],currencies:[.usd,.hkd],allowPartial:true,backfillLeading:true)
        XCTAssertEqual(rows.map(\.date),[jan,feb,mar])
        XCTAssertEqual(rows.map(\.close),[150,150,180])
        XCTAssertEqual(rows.first?.source,"含首期回填估值")
        XCTAssertEqual(rows.first?.valuationInputs?.last?.observedAt,feb)
        XCTAssertEqual(rows.first?.valuationInputs?.last?.backfilled,true)
        XCTAssertEqual(rows.last?.valuationInputs?.last?.backfilled,false)
        XCTAssertTrue(rows.allSatisfy {$0.valuationInputs?.map(\.positionIndex)==[0,1]})
    }
    func testSuspensionCarriesOnlyPastCloseAcrossCurrencies() {
        let jan=date(1,15), feb=date(2,15), mar=date(3,15)
        let usd=[bar(jan,100),bar(mar,110)]
        let hkd=[bar(jan,20),bar(feb,25),bar(mar,30)]
        let rows=FinancialPlot.weightedCandles(series:[usd,hkd],factors:[1,2],cash:10,
            range:.monthly,markets:[.usd,.hkd],currencies:[.usd,.hkd],allowPartial:true,backfillLeading:true)
        XCTAssertEqual(rows.map(\.close),[150,160,180])
        XCTAssertEqual(rows[1].open,160)
        XCTAssertEqual(rows[1].valuationInputs?.map(\.currency),[.usd,.hkd])
        XCTAssertEqual(rows[1].valuationInputs?.first?.observedAt,jan)
        XCTAssertEqual(rows[1].valuationInputs?.first?.carried,true)
        XCTAssertTrue(rows.allSatisfy {$0.source==nil})
    }
    func testMissingProviderDoesNotChangeCoverageAcrossWindow() {
        let a=date(1,15), b=date(2,15)
        let rows=FinancialPlot.weightedCandles(series:[[bar(a,100),bar(b,90)],[]],factors:[2,3],cash:5,
            range:.monthly,markets:[.usd,.cny],currencies:[.usd,.cny],allowPartial:true,backfillLeading:true)
        XCTAssertEqual(rows.map(\.close),[205,185])
        XCTAssertTrue(rows.allSatisfy {$0.source=="部分估值 1/2"})
        XCTAssertEqual(rows.last?.valuationInputs?.map(\.positionIndex),[0])
        XCTAssertTrue(FinancialPlot.weightedCandles(series:[[bar(a,100)],[]],factors:[1,1],cash:0,
            range:.monthly,markets:[.usd],backfillLeading:true).isEmpty)
    }
    func testIntradayScaleUsesPlottedValuesOnly() {
        let t=date(1,15), u=t.addingTimeInterval(60)
        let rows=[TrendBar(date:t,open:100,high:1000,low:1,close:100),
                  TrendBar(date:u,open:100,high:2000,low:2,close:110)]
        let plot=FinancialPlot(bars:rows,range:.hour,markets:[.usd])
        XCTAssertEqual(plot.priceLow,100)
        XCTAssertEqual(plot.priceHigh,110)
        XCTAssertEqual(plot.lower,99.1,accuracy:0.000001)
        XCTAssertEqual(plot.upper,110.9,accuracy:0.000001)
    }
}
