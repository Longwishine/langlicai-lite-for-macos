import XCTest
@testable import NativeLite

final class CompactSessionTests:XCTestCase {
    @MainActor func testRowOverrideIsSharedAndPreviewDoesNotWrite() {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store=PortfolioStore(directory:folder)
        store.toggleRowRegular("MSFT")
        store.setPreview(true)
        XCTAssertFalse(store.isRowRegular("MSFT"))
        XCTAssertFalse(store.isRowRegular("AAPL"))
        store.toggleRowRegular("AAPL")
        XCTAssertTrue(store.isRowRegular("AAPL"))
        store.setWatchRegular("AAPL")
        XCTAssertFalse(store.isRowRegular("AAPL"))
        XCTAssertFalse(FileManager.default.fileExists(atPath:folder.appendingPathComponent("portfolio.json").path))
        store.setPreview(false)
        XCTAssertTrue(store.isRowRegular("MSFT"))
    }
    func testOnlyAdvancedUSDMarksHaveCompactGlyphs() {
        XCTAssertEqual(SessionBadgeKind.compact(advanced:true,regularOnly:false,currency:.usd,phase:.night),.night)
        XCTAssertEqual(SessionBadgeKind.compact(advanced:true,regularOnly:false,currency:.usd,phase:.post),.post)
        XCTAssertEqual(SessionBadgeKind.compact(advanced:true,regularOnly:false,currency:.usd,phase:.pre),.pre)
        XCTAssertEqual(SessionBadgeKind.compact(advanced:true,regularOnly:false,currency:.usd,phase:nil,
                                               weekend:true,realWeekend:true),.weekend)
        XCTAssertNil(SessionBadgeKind.compact(advanced:false,regularOnly:false,currency:.usd,phase:.night))
        XCTAssertNil(SessionBadgeKind.compact(advanced:true,regularOnly:true,currency:.usd,phase:.night))
        XCTAssertNil(SessionBadgeKind.compact(advanced:true,regularOnly:false,currency:.hkd,phase:.night))
        XCTAssertNil(SessionBadgeKind.compact(advanced:true,regularOnly:false,currency:.usd,phase:.regular))
    }
    func testWeekendValuationRetainsSourceTime() throws {
        let parse=ISO8601DateFormatter()
        let close=try XCTUnwrap(parse.date(from:"2026-12-04T21:00:00Z"))
        let now=try XCTUnwrap(parse.date(from:"2026-12-05T12:00:00Z"))
        let regular=Quote(symbol:"AAPL",name:"Apple",price:100,previousClose:98,sourceTime:close,fetchedAt:close)
        let live=WeekendQuote(price:115,time:now.addingTimeInterval(-10),source:"Trade.xyz 标记价")
        let quote=try XCTUnwrap(WeekendMarket.valuationQuote(regular:regular,live:live,archive:[:],now:now))
        XCTAssertEqual(quote.price,115)
        XCTAssertEqual(quote.previousClose,100)
        XCTAssertEqual(quote.sourceTime,live.time)
        let postTime=close.addingTimeInterval(3600)
        var post=regular; post.price=110; post.sourceTime=postTime
        let mark=ExtendedMark(quote:post,phase:.post,start:close,source:"盘后")
        let carried=try XCTUnwrap(WeekendMarket.valuationQuote(regular:regular,
            live:WeekendQuote(price:115,time:now.addingTimeInterval(-90),source:"过期"),
            archive:["post":mark],now:now))
        XCTAssertEqual(carried.price,110)
        XCTAssertEqual(carried.sourceTime,postTime)
        XCTAssertNil(WeekendMarket.valuationQuote(regular:regular,live:nil,archive:[:],now:now))
    }
}
