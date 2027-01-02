import XCTest
@testable import NativeLite

final class CompactSessionTests:XCTestCase {
    func testWeekendRequestsIncludeWatchlistWithoutHoldings() throws {
        let parse=ISO8601DateFormatter()
        let close=try XCTUnwrap(parse.date(from:"2026-12-04T21:00:00Z"))
        let now=try XCTUnwrap(parse.date(from:"2026-12-05T05:00:00Z"))
        let qqq=Quote(symbol:"QQQ",name:"Invesco QQQ",price:500,previousClose:495,sourceTime:close,fetchedAt:now)
        let stale=Quote(symbol:"SPY",name:"SPY",price:400,previousClose:395,
                        sourceTime:close.addingTimeInterval(-86400),fetchedAt:now)
        let universe=QuoteUniverse.symbols(entries:[],holdings:[],watchlist:["QQQ","SPY","600519"],now:now)
        let closes=WeekendMarket.closes(symbols:universe,quotes:["QQQ":qqq,"SPY":stale],now:now)
        XCTAssertEqual(closes,["QQQ":500])
        let live=WeekendQuote(price:505,time:now.addingTimeInterval(-10),source:"PERP")
        XCTAssertNil(WeekendMarket.valuationQuote(regular:qqq,live:live,archive:[:],now:now))
        var withSpot=live
        withSpot.spotPrice=505; withSpot.spotTime=close.addingTimeInterval(3600); withSpot.spotSource="盘后"
        let valuation=try XCTUnwrap(WeekendMarket.valuationQuote(regular:qqq,live:withSpot,archive:[:],now:now))
        XCTAssertEqual(valuation.price,505)
        XCTAssertEqual(SessionBadgeKind.compact(advanced:true,regularOnly:false,currency:.usd,phase:nil,
                                                weekend:true,realWeekend:WeekendMarket.isRealWeekend(now)),.weekend)
        XCTAssertTrue(WeekendMarket.closes(symbols:universe,quotes:["QQQ":qqq],now:close.addingTimeInterval(-60)).isEmpty)
    }
    func testWeekendPostSnapshotRequiresMatchingInstrumentAndSession() throws {
        let parse=ISO8601DateFormatter()
        let close=try XCTUnwrap(parse.date(from:"2026-12-04T21:00:01Z"))
        let now=try XCTUnwrap(parse.date(from:"2026-12-05T05:00:00Z"))
        let quote=Quote(symbol:"QQQ",name:"Invesco QQQ",price:500,previousClose:495,sourceTime:close,fetchedAt:now)
        func payload(symbol:String="QQQ.OQ",time:String="2026-12-04 20:01:00",volume:String="100") throws -> Data {
            var fields=Array(repeating:"",count:36)
            fields[2]=symbol; fields[3]="500"; fields[30]="2026-12-04 16:00:01"; fields[35]="USD"
            return try JSONSerialization.data(withJSONObject:[
                "code":0,"data":["usQQQ":["qt":["usQQQ":fields],
                    "pandata":["tag":"after","last":"501","volume":volume,"time":time]]]
            ])
        }
        let mark=try XCTUnwrap(WeekendMarket.parsePost(data:payload(),code:"usQQQ",regular:quote,now:now))
        XCTAssertEqual(mark.quote.price,501)
        XCTAssertEqual(mark.phase,.post)
        XCTAssertEqual(WeekendMarket.valuationQuote(regular:quote,live:nil,archive:["post":mark],now:now)?.price,501)
        let quotes=["QQQ":quote]
        XCTAssertEqual(WeekendMarket.postCandidates(quotes:quotes,live:[:],archive:[:],attempts:[:],now:now).count,1)
        XCTAssertTrue(WeekendMarket.postCandidates(quotes:quotes,live:[:],archive:["QQQ":["post":mark]],
            attempts:[:],now:now).isEmpty)
        XCTAssertTrue(WeekendMarket.postCandidates(quotes:quotes,
            live:["QQQ":WeekendQuote(price:502,time:now.addingTimeInterval(-10),source:"测试",
                                     spotPrice:501,spotTime:close.addingTimeInterval(3600))],
            archive:[:],attempts:[:],now:now).isEmpty)
        XCTAssertTrue(WeekendMarket.postCandidates(quotes:quotes,live:[:],archive:[:],
            attempts:["QQQ":now.addingTimeInterval(-299)],now:now).isEmpty)
        XCTAssertEqual(WeekendMarket.postCandidates(quotes:quotes,live:[:],archive:[:],
            attempts:["QQQ":now.addingTimeInterval(-300)],now:now).count,1)
        XCTAssertNil(WeekendMarket.parsePost(data:try payload(symbol:"SPY.N"),code:"usQQQ",regular:quote,now:now))
        XCTAssertNil(WeekendMarket.parsePost(data:try payload(volume:"0"),code:"usQQQ",regular:quote,now:now))
        XCTAssertNil(WeekendMarket.parsePost(data:try payload(time:"2026-12-03 20:01:00"),code:"usQQQ",regular:quote,now:now))
        XCTAssertNil(WeekendMarket.parsePost(data:try payload(time:"2026-12-04 21:00:00"),code:"usQQQ",regular:quote,now:now))
    }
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
    @MainActor func testHoldingAndWatchlistSessionChoicePersists() {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store=PortfolioStore(directory:folder)
        store.toggleWatch("AAPL")
        store.toggleRowRegular("AAPL")
        XCTAssertTrue(store.isRowRegular("AAPL"))
        let reopened=PortfolioStore(directory:folder)
        XCTAssertTrue(reopened.isRowRegular("AAPL"))
        reopened.setWatchRegular("AAPL")
        XCTAssertFalse(reopened.isRowRegular("AAPL"))
        XCTAssertFalse(PortfolioStore(directory:folder).isRowRegular("AAPL"))
    }
    @MainActor func testFailedWatchSavePreservesOverride() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store=PortfolioStore(directory:folder)
        store.toggleWatch("AAPL")
        store.rowRegularOverrides["AAPL"]=true
        try FileManager.default.removeItem(at:folder)
        try Data().write(to:folder)
        store.setWatchRegular("AAPL")
        XCTAssertTrue(store.isRowRegular("AAPL"))
        XCTAssertNotNil(store.error)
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
        let live=WeekendQuote(price:115,time:now.addingTimeInterval(-10),source:"Trade.xyz 标记价",
                              spotPrice:110,spotTime:close.addingTimeInterval(3600),spotSource:"盘后")
        let quote=try XCTUnwrap(WeekendMarket.valuationQuote(regular:regular,live:live,archive:[:],now:now))
        XCTAssertEqual(quote.price,110)
        XCTAssertEqual(quote.previousClose,100)
        XCTAssertEqual(quote.sourceTime,live.spotTime)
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
    func testLegacyWeekendMarkNeverBecomesSpot() throws {
        let original=WeekendQuote(price:115,time:Date(timeIntervalSince1970:1_780_000_000),source:"PERP")
        let data=try JSONEncoder().encode(original)
        var legacy=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        legacy.removeValue(forKey:"spotPrice"); legacy.removeValue(forKey:"spotTime"); legacy.removeValue(forKey:"spotSource")
        let decoded=try JSONDecoder().decode(WeekendQuote.self,from:JSONSerialization.data(withJSONObject:legacy))
        XCTAssertEqual(decoded.price,115)
        XCTAssertNil(decoded.spotPrice)
        XCTAssertNil(decoded.spotTime)
    }
}
