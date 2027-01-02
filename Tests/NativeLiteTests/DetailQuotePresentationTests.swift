import XCTest
@testable import NativeLite

final class DetailQuotePresentationTests:XCTestCase {
    func testSnapshotStampDoesNotInventTradeTimeOrTencentSource() {
        let now=Date(timeIntervalSince1970:1_780_000_000)
        let quote=Quote(symbol:"AAPL",name:"Apple",price:105,previousClose:nil,
                        sourceTime:.distantPast,fetchedAt:now)
        let mark=ExtendedMark(quote:quote,phase:.pre,start:now,source:"东方财富",snapshot:true)
        XCTAssertEqual(DetailQuotePresentation.stamp(quote:quote,mark:mark,weekend:false,now:now),"盘前 · 东方财富快照")
    }
    func testSelectedExtendedQuoteWinsEvenWhenRegularTimestampIsNewer() {
        let now=Date(timeIntervalSince1970:1_780_000_000)
        let regular=Quote(symbol:"AAPL",name:"Apple",price:100,previousClose:98,sourceTime:now,fetchedAt:now)
        var mark=regular
        mark.price=105; mark.sourceTime=now.addingTimeInterval(-20); mark.vendor="TradingView"
        XCTAssertEqual(DetailQuotePresentation.select(regular:[regular],selected:mark)?.price,105)
        XCTAssertEqual(DetailQuotePresentation.select(regular:[mark,regular],selected:nil)?.price,100)
        let extended=ExtendedMark(quote:mark,phase:.night,start:mark.sourceTime,source:"TradingView")
        XCTAssertTrue(DetailQuotePresentation.stamp(quote:mark,mark:extended,weekend:false).hasPrefix("夜盘 · TradingView"))
        XCTAssertTrue(DetailQuotePresentation.stamp(quote:regular,mark:nil,weekend:false).hasPrefix("盘中 · 腾讯行情"))
    }
    func testBadgeUsesSelectedSpotEvenWhenPerpetualIsLive() throws {
        let dates=ISO8601DateFormatter()
        let close=try XCTUnwrap(dates.date(from:"2026-12-04T21:00:00Z"))
        let now=try XCTUnwrap(dates.date(from:"2026-12-05T12:00:00Z"))
        let regular=Quote(symbol:"AAPL",name:"Apple",price:100,previousClose:98,sourceTime:close,fetchedAt:close)
        let live=WeekendQuote(price:115,time:now.addingTimeInterval(-10),source:"Trade.xyz 标记价",
                              spotPrice:110,spotTime:close.addingTimeInterval(3600),spotSource:"盘后参考")
        let selected=try XCTUnwrap(WeekendMarket.valuationQuote(regular:regular,live:live,archive:[:],now:now))
        XCTAssertEqual(SessionBadgeKind.weekendQuote(selected,now:now),.post)
        XCTAssertTrue(DetailQuotePresentation.stamp(quote:selected,mark:nil,weekend:true,now:now).hasPrefix("盘后收盘"))
    }
}
