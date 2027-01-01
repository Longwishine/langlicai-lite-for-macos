import XCTest
@testable import NativeLite

final class HeatmapToolbarLayoutTests:XCTestCase {
    func testFooterUsesAndroidWidthsAndSmallScreenThreshold() {
        XCTAssertTrue(HeatmapFooterLayout.isSmall(346))
        XCTAssertFalse(HeatmapFooterLayout.isSmall(347))
        XCTAssertEqual(HeatmapFooterLayout.buttonWidth(500),37.5,accuracy:0.001)
        XCTAssertEqual(HeatmapFooterLayout.buttonWidth(320),31.875,accuracy:0.001)
        XCTAssertEqual(HeatmapFooterLayout.statusWidth(500),69.375,accuracy:0.001)
        XCTAssertEqual(HeatmapFooterLayout.statusWidth(320),43.125,accuracy:0.001)
    }
    func testFilterSegmentsFillAvailableWidthAtEverySize() {
        for width:CGFloat in [210,320,560,720,1100,1512] {
            let segments=(0..<3).map { HeatmapToolbarLayout.segmentWidth(width,index:$0) }
            XCTAssertEqual(segments.reduce(0,+)+1,width,accuracy:0.001)
            XCTAssertEqual(segments[0]/segments[2],1.25/1.2,accuracy:0.001)
        }
    }
    func testSmartSessionBadgeUsesMarketClock() {
        let calendar=ExchangeCalendar.calendar(.usd)
        func date(_ day:Int,_ hour:Int,_ minute:Int=0) -> Date {
            calendar.date(from:DateComponents(year:2026,month:6,day:day,hour:hour,minute:minute))!
        }
        XCTAssertEqual(SessionBadgeKind.marketClock(now:date(1,8)),.pre)
        XCTAssertEqual(SessionBadgeKind.marketClock(now:date(1,10)),.regular)
        XCTAssertEqual(SessionBadgeKind.marketClock(now:date(1,17)),.post)
        XCTAssertEqual(SessionBadgeKind.marketClock(now:date(6,12)),.weekend)
    }
}
