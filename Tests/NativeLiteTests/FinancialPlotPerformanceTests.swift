import XCTest
@testable import NativeLite

final class FinancialPlotPerformanceTests:XCTestCase {
    private func intraday() -> [TrendBar] {
        let cal=ExchangeCalendar.calendar(.usd)
        let start=cal.date(from:DateComponents(year:2026,month:6,day:1,hour:9,minute:30))!
        return (0..<1950).map { i in
            let day=i/390, minute=i%390
            let date=cal.date(byAdding:.day,value:day,to:start)!.addingTimeInterval(Double(minute)*60)
            let value=1000+sin(Double(i)/31)*12
            return TrendBar(date:date,open:value,high:value+1,low:value-1,close:value)
        }
    }
    func testCachedBoundsAndCursorProjection() {
        let input=intraday()
        let plot=FinancialPlot(bars:input,range:.fiveDays,markets:[.usd])
        XCTAssertEqual(plot.bars.count,1950)
        XCTAssertEqual(plot.priceLow,input.map(\.close).min())
        XCTAssertEqual(plot.priceHigh,input.map(\.close).max())
        let labels=(0...2).map {FinancialPlot.number(plot.upper-(plot.upper-plot.lower)*Double($0)/2).count}
        XCTAssertEqual(plot.axisLabelCharacterCount,labels.max())
        for index in stride(from:0,to:plot.bars.count,by:17) {
            XCTAssertEqual(plot.nearest(plot.fraction(index)),index)
            XCTAssertEqual(plot.nearest(to:plot.bars[index].date),index)
        }
    }
    func testWideChartCursorBenchmark() {
        let plot=FinancialPlot(bars:intraday(),range:.fiveDays,markets:[.usd])
        // A cursor move uses the existing projection and binary search.
        // The measured loop excludes data fetching and SwiftUI rendering.
        measure {
            var checksum=0
            for i in 0..<20_000 {
                checksum += plot.nearest(Double(i%1000)/999) ?? 0
            }
            XCTAssertGreaterThan(checksum,0)
        }
    }
    func testWideCandleProjectionKeepsDensityAndBounds() {
        let cal=ExchangeCalendar.calendar(.usd)
        let start=cal.date(from:DateComponents(year:2020,month:1,day:6))!
        let input=(0..<200).map { i -> TrendBar in
            let price=100+Double(i)
            return TrendBar(date:cal.date(byAdding:.day,value:i,to:start)!,
                open:price,high:price+2,low:price-1,close:price+1)
        }
        for stock in [false,true] {
            let plot=FinancialPlot(bars:input,range:.daily,markets:[.usd],stock:stock)
            XCTAssertEqual(plot.bars.count,stock ? 120 : 60)
            XCTAssertEqual(plot.priceLow,plot.bars.map(\.low).min())
            XCTAssertEqual(plot.priceHigh,plot.bars.map(\.high).max())
            XCTAssertEqual(plot.candleBodyWidth(plotWidth:3000),12)
        }
    }
}
