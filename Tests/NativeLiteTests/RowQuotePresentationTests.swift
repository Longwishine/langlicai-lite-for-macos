import XCTest
@testable import NativeLite

final class RowQuotePresentationTests:XCTestCase {
    func testWeekendRowsPreferFreshPerpWhileValuationRemainsSpot() throws {
        let dates=ISO8601DateFormatter()
        let close=try XCTUnwrap(dates.date(from:"2026-12-04T21:00:00Z"))
        let now=try XCTUnwrap(dates.date(from:"2026-12-05T12:00:00Z"))
        let context=try XCTUnwrap(WeekendMarket.context(now:now))
        let regular=Quote(symbol:"QQQ",name:"Invesco QQQ",price:500,previousClose:495,sourceTime:close,fetchedAt:close)
        let live=WeekendQuote(price:515,time:now.addingTimeInterval(-10),source:"Trade.xyz 标记价",
                              spotPrice:505,spotTime:close.addingTimeInterval(3600),spotSource:"腾讯自选股")
        let spot=try XCTUnwrap(WeekendMarket.valuationQuote(regular:regular,live:live,archive:[:],now:now))
        let row=try XCTUnwrap(RowQuotePresentation.select(regular:regular,standard:spot,activeExtended:false,
            regularOnly:false,live:live,context:context,now:now))
        XCTAssertEqual(spot.price,505)
        XCTAssertEqual(row.price,515)
        XCTAssertEqual(row.previousClose,500)
        XCTAssertEqual(row.sourceTime,live.time)
        XCTAssertEqual(row.vendor,live.source)
        XCTAssertEqual(SessionBadgeKind.weekendQuote(row,now:now),.weekend)
        let later=now.addingTimeInterval(51)
        XCTAssertEqual(RowQuotePresentation.select(regular:regular,standard:spot,activeExtended:false,
            regularOnly:false,live:live,context:context,now:later)?.price,505)
        XCTAssertEqual(RowQuotePresentation.select(regular:regular,standard:spot,activeExtended:false,
            regularOnly:true,live:live,context:context,now:now)?.price,500)
        XCTAssertEqual(RowQuotePresentation.select(regular:regular,standard:spot,activeExtended:true,
            regularOnly:false,live:live,context:context,now:now)?.price,505)
    }
}
