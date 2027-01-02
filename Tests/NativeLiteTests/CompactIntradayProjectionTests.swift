import XCTest
@testable import NativeLite

final class CompactIntradayProjectionTests:XCTestCase {
    private func date(_ hour:Int,_ minute:Int,market:Currency,day:Int=2) -> Date {
        ExchangeCalendar.calendar(market).date(from:DateComponents(year:2026,month:6,day:day,hour:hour,minute:minute))!
    }
    private func bar(_ date:Date,_ price:Double=100) -> TrendBar {
        TrendBar(date:date,open:price,high:price,low:price,close:price)
    }
    func testSparklineFillsAvailableWidthAndHandlesFlatPrices() {
        for width:CGFloat in [40,100,320,800] {
            XCTAssertEqual(CompactSparklineGeometry.x(0,width:width),CompactSparklineGeometry.left,accuracy:0.0001)
            XCTAssertEqual(CompactSparklineGeometry.x(1,width:width),width-CompactSparklineGeometry.right,accuracy:0.0001)
            XCTAssertEqual(CompactSparklineGeometry.x(0.5,width:width),
                           (width+CompactSparklineGeometry.left-CompactSparklineGeometry.right)/2,accuracy:0.0001)
        }
        XCTAssertEqual(CompactSparklineGeometry.y(100,lower:100,upper:100,height:32),
                       CompactSparklineGeometry.vertical,accuracy:0.0001)
        XCTAssertEqual(CompactSparklineGeometry.y(90,lower:90,upper:110,height:32),
                       32-CompactSparklineGeometry.vertical,accuracy:0.0001)
    }
    func testLunchSeamAndMissingMinutes() {
        let market=Currency.cny
        let bars=[date(11,29,market:market),date(11,30,market:market),
                  date(13,0,market:market),date(13,10,market:market)].map {bar($0)}
        let plot=CompactIntradayProjection(bars:bars,currency:market)
        XCTAssertEqual(plot.points.map(\.startsSegment),[true,false,false,true])
        XCTAssertEqual(plot.points[1].fraction,plot.points[2].fraction,accuracy:0.0001)
        XCTAssertEqual(plot.points.last?.fraction,1)
    }
    func testLatestSessionAndVerifiedPreviousClose() {
        let old=date(10,0,market:.usd,day:1), current=date(10,1,market:.usd)
        let plot=CompactIntradayProjection(bars:[bar(current),bar(old)],currency:.usd)
        XCTAssertEqual(plot.points.count,1)
        XCTAssertEqual(plot.previousClose(99,quoteDate:current,currency:.usd),99)
        XCTAssertNil(plot.previousClose(99,quoteDate:old,currency:.usd))
        XCTAssertNil(plot.previousClose(nil,quoteDate:current,currency:.usd))
    }
    func testUSMissingMinutesKeepTheirRelativeSpacing() {
        let times=[date(9,30,market:.usd),date(9,31,market:.usd),date(9,40,market:.usd)]
        let plot=CompactIntradayProjection(bars:times.map {bar($0)},currency:.usd)
        XCTAssertEqual(plot.points[1].fraction,0.1,accuracy:0.0001)
        XCTAssertEqual(plot.points.map(\.startsSegment),[true,false,true])
    }
    func testIndexProjectionIncludesReferenceAndHandlesFlatPrices() {
        let t=date(10,0,market:.usd)
        let plot=IndexSparklineProjection(bars:[bar(t,100),bar(t.addingTimeInterval(60),102)],previous:90)
        XCTAssertEqual(plot.values[0],2.0/12,accuracy:0.0001)
        XCTAssertEqual(plot.previous,1)
        let flat=IndexSparklineProjection(bars:[bar(t),bar(t.addingTimeInterval(60))])
        XCTAssertEqual(flat.values,[0,0])
        XCTAssertNil(flat.previous)
    }
}
