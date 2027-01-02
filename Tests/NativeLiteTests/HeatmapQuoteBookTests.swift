import XCTest
@testable import NativeLite

final class HeatmapQuoteBookTests:XCTestCase {
    @MainActor func testDetailSelectionIgnoresOtherSymbolsAndPublishesOwnChanges() async {
        let now=Date().addingTimeInterval(-5)
        let a=Quote(symbol:"AAPL",name:"Apple",price:100,previousClose:99,sourceTime:now,fetchedAt:now)
        var b=Quote(symbol:"MSFT",name:"Microsoft",price:200,previousClose:199,sourceTime:now,fetchedAt:now)
        let book=HeatmapQuoteBook()
        book.regularQuotes=["AAPL":a,"MSFT":b]
        book.quotes=["AAPL":a,"MSFT":b]
        let selection=HeatmapDetailSelection(book:book,symbol:"AAPL")
        var updates=0
        let subscription=selection.$snapshot.dropFirst().sink { _ in updates+=1 }
        func flush() async {
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
        }
        b.price=201
        book.regularQuotes=["AAPL":a,"MSFT":b]
        book.quotes=["AAPL":a,"MSFT":b]
        await flush()
        XCTAssertEqual(updates,0)
        var changed=a; changed.price=102
        book.regularQuotes=["AAPL":changed,"MSFT":b]
        book.quotes=["AAPL":changed,"MSFT":b]
        await flush()
        XCTAssertEqual(selection.snapshot.quote?.price,102)
        XCTAssertEqual(updates,1)
        book.period="5D"
        await flush()
        XCTAssertEqual(selection.snapshot.period,"5D")
        XCTAssertEqual(updates,2)
        withExtendedLifetime(subscription) {}
    }
    func testHoldingAreaUsesSelectedSpotAndExcludesWeekendPerpetualMark() {
        let time=date(6,1,17,0)
        let regular=quote(time,100), portfolio=quote(time,99)
        var mark=quote(time,110)
        mark.vendor="TradingView"
        XCTAssertEqual(HeatmapHoldingWeight.unitPrice(display:mark,regular:regular,portfolio:portfolio,
            average:80,realWeekend:false),110)
        mark.vendor="Trade.xyz 标记价"
        XCTAssertEqual(HeatmapHoldingWeight.unitPrice(display:mark,regular:regular,portfolio:portfolio,
            average:80,realWeekend:true),100)
        XCTAssertEqual(HeatmapHoldingWeight.unitPrice(display:nil,regular:nil,portfolio:portfolio,
            average:80,realWeekend:true),99)
    }
    @MainActor func testRegularCacheSurvivesSameScopeAndIsolatesPreview() async {
        let book=HeatmapQuoteBook()
        let now=date(6,1,16,1)
        book.prepareRegularCache(scope:"美股",preview:false)
        book.beginDisplayMode("美股|1D|regular|live",smart:false)
        XCTAssertTrue(book.matchesDisplayMode("美股|1D|regular|live"))
        XCTAssertFalse(book.matchesDisplayMode("美股|1D|smart|live"))
        book.applyRegular(["AAPL":quote(date(6,1,16,0))],now:now)
        book.cachedRegularAt=now
        XCTAssertFalse(book.quotes.isEmpty)
        book.prepareRegularCache(scope:"美股",preview:false)
        XCTAssertFalse(book.beginDisplayMode("美股|1D|regular|live",smart:false))
        XCTAssertEqual(book.cachedRegularAt,now)
        XCTAssertNotNil(book.quotes["AAPL"])
        book.beginDisplayMode("美股|1D|regular|preview",smart:false,preview:true)
        book.prepareRegularCache(scope:"美股",preview:true)
        XCTAssertTrue(book.regularQuotes.isEmpty)
        XCTAssertNil(book.cachedRegularAt)
        XCTAssertTrue(book.quotes.isEmpty)
        book.prepareRegularCache(scope:"沪深",preview:true)
        XCTAssertEqual(book.cachedRegularScope,"沪深")
    }
    private func date(_ month:Int,_ day:Int,_ hour:Int,_ minute:Int,_ second:Int=0) -> Date {
        ExchangeCalendar.calendar(.usd).date(from:DateComponents(year:2026,month:month,day:day,
            hour:hour,minute:minute,second:second))!
    }
    private func quote(_ time:Date,_ price:Decimal=100,_ previous:Decimal=90) -> Quote {
        Quote(symbol:"AAPL",name:"Apple",price:price,previousClose:previous,sourceTime:time,
              fetchedAt:time,capitalization:1000,vendor:"AAPL.OQ")
    }
    func testSmartMarksMustMatchCurrentSessionAndFreshness() {
        let pre=date(6,1,8,0)
        XCTAssertEqual(HeatmapQuoteValidity.disposition(quote(date(6,1,7,45)),now:pre),.live)
        XCTAssertNil(HeatmapQuoteValidity.disposition(quote(date(6,1,7,44,59)),now:pre))
        XCTAssertNil(HeatmapQuoteValidity.disposition(quote(date(6,1,8,0,1)),now:pre))
        XCTAssertNil(HeatmapQuoteValidity.disposition(quote(date(6,1,7,59)),now:date(6,1,10,0)))
        XCTAssertNil(HeatmapQuoteValidity.disposition(quote(date(5,29,19,59)),now:pre))
    }
    func testInheritedMarksRetainTheirOriginalTimeAndBoundaries() {
        XCTAssertEqual(HeatmapQuoteValidity.disposition(quote(date(6,1,3,59)),now:date(6,1,6,0)),
                       .inherited("夜盘收盘"))
        XCTAssertNil(HeatmapQuoteValidity.disposition(quote(date(5,29,3,59)),now:date(6,1,6,0)))
        XCTAssertEqual(HeatmapQuoteValidity.disposition(quote(date(5,30,11,59,30)),now:date(5,30,12,0)),.live)
        XCTAssertNil(HeatmapQuoteValidity.disposition(quote(date(5,30,11,58)),now:date(5,30,12,0)))
        XCTAssertEqual(HeatmapQuoteValidity.disposition(quote(date(5,29,19,59)),now:date(5,30,12,0)),
                       .inherited("盘后收盘"))
        XCTAssertNil(HeatmapQuoteValidity.disposition(quote(date(5,28,19,59)),now:date(5,30,12,0)))
    }
    @MainActor func testBookRefreshAndCostReturnFollowCurrentQuote() async {
        let now=date(6,1,8,0)
        let book=HeatmapQuoteBook()
        book.regularQuotes=["AAPL":quote(date(5,29,16,0),100,95)]
        book.smartQuotes=["AAPL":quote(date(6,1,7,59),110,100)]
        book.smart=true; book.scope="持仓"; book.period="开仓至今"
        book.positions=["AAPL":Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:2,cost:200)]
        book.weights=["AAPL":220]
        book.refresh(now:now)
        XCTAssertEqual(book.quotes["AAPL"]?.price,110)
        XCTAssertEqual(book.change(for:"AAPL",now:now),10)
        XCTAssertEqual(book.area(for:"AAPL",now:now),220)
        let later=date(6,1,10,0)
        book.refresh(now:later)
        XCTAssertEqual(book.quotes["AAPL"]?.price,100)
        XCTAssertEqual(book.quotes["AAPL"]?.sourceTime,date(5,29,16,0))
        XCTAssertEqual(book.change(for:"AAPL",now:later),0)
        XCTAssertEqual(book.area(for:"AAPL",now:later),200)
        book.period="1D"
        XCTAssertEqual(book.change(for:"AAPL",now:later)!,(100.0/95-1)*100,accuracy:0.0001)
        book.period="5D"; book.returns=["AAPL":3.5]
        XCTAssertEqual(book.change(for:"AAPL",now:later),3.5)
        var embedded=book.regularQuotes["AAPL"]!
        embedded.fiveDay=4
        book.regularQuotes["AAPL"]=embedded
        XCTAssertEqual(book.change(for:"AAPL",now:later),4)
    }
    @MainActor func testDetailRegularMergeCannotOverwriteSmartOrRegress() async {
        let now=date(6,1,8,0)
        let book=HeatmapQuoteBook()
        book.smart=true
        var smart=quote(date(6,1,7,59),110,100)
        smart.vendor="TradingView"
        book.smartQuotes=["AAPL":smart]
        book.mergeRegular(quote(date(5,29,16,0),100,95),now:now)
        XCTAssertEqual(book.quote(for:"AAPL",now:now)?.price,110)
        book.mergeRegular(smart,now:now)
        XCTAssertEqual(book.regularQuotes["AAPL"]?.price,100)
        book.mergeRegular(quote(date(5,28,16,0),90,85),now:now)
        XCTAssertEqual(book.regularQuotes["AAPL"]?.price,100)
        XCTAssertEqual(book.quote(for:"AAPL",now:date(6,1,10,0))?.price,100)
    }
    @MainActor func testModeSwitchClearsColorsAndOnlyNewModeResponsesRefill() async {
        let now=date(6,1,8,0), close=date(5,29,16,0)
        let book=HeatmapQuoteBook()
        func regular(_ symbol:String) -> Quote {
            Quote(symbol:symbol,name:symbol,price:100,previousClose:95,sourceTime:close,
                  fetchedAt:now,capitalization:1000)
        }
        let a=regular("AAPL"), m=regular("MSFT")
        XCTAssertTrue(book.beginDisplayMode("regular",smart:false))
        book.updateContext(scope:"美股",period:"1D",smart:false,positions:[:],fx:nil,weights:["AAPL":1000,"MSFT":1000])
        book.applyRegular(["AAPL":a,"MSFT":m],now:now)
        XCTAssertEqual(book.quotes.count,2)
        XCTAssertNotNil(book.change(for:"AAPL"))
        book.returns=["AAPL":3]
        XCTAssertTrue(book.beginDisplayMode("smart",smart:true))
        XCTAssertTrue(book.quotes.isEmpty)
        XCTAssertTrue(book.returns.isEmpty)
        XCTAssertEqual(book.weights.count,2,"Layout survives the switch")
        book.refresh(now:now)
        XCTAssertTrue(book.quotes.isEmpty,"Cached regular quotes cannot recolor premarket")
        book.applyRegular(["AAPL":a,"MSFT":m],now:now)
        XCTAssertTrue(book.quotes.isEmpty)
        var mark=a
        mark.price=110; mark.previousClose=100; mark.sourceTime=now.addingTimeInterval(-10); mark.vendor="TradingView"
        book.applySmart(["AAPL":mark],now:now)
        XCTAssertEqual(book.quotes["AAPL"]?.price,110)
        XCTAssertNil(book.change(for:"MSFT"))
        XCTAssertTrue(book.beginDisplayMode("regular",smart:false))
        book.applySmart(["AAPL":mark],now:now)
        book.refresh(now:now)
        XCTAssertTrue(book.quotes.isEmpty,"Late smart responses cannot refill regular mode")
        book.applyRegular(["MSFT":m],now:now)
        XCTAssertEqual(book.quotes.count,1)
        XCTAssertNil(book.change(for:"AAPL"))
        XCTAssertFalse(book.beginDisplayMode("regular",smart:false),"Same mode must not flash gray")
    }
    @MainActor func testHistoricalReturnsDoNotRequireAnExtendedMark() async {
        let now=date(6,1,8,0)
        var regular=quote(date(5,29,16,0))
        regular.fiveDay=4; regular.tenDay=7; regular.year=12
        let book=HeatmapQuoteBook()
        book.beginDisplayMode("smart",smart:true)
        book.regularQuotes=["AAPL":regular]
        book.refresh(now:now)
        XCTAssertNil(book.change(for:"AAPL"))
        for (period,expected) in [("5D",4.0),("10D",7.0),("年初至今",12.0)] {
            book.period=period
            XCTAssertEqual(book.change(for:"AAPL"),expected)
        }
        book.period="本周"; book.returns=["AAPL":2.5]
        XCTAssertEqual(book.change(for:"AAPL"),2.5)
        book.period="5分钟"; book.returns=[:]
        XCTAssertNil(book.change(for:"AAPL"))
    }
    @MainActor func testWeekendPerpExpiresToRetainedSpotWithoutRetiming() async {
        let now=date(5,30,12,0), close=date(5,29,16,0), post=date(5,29,19,59)
        let regular=quote(close)
        let book=HeatmapQuoteBook()
        book.beginDisplayMode("smart",smart:true)
        book.rememberWeekendSpots(["AAPL":WeekendQuote(price:105,time:post,source:"TradingView")],
                                  regular:["AAPL":regular],now:now)
        var perp=regular
        perp.price=110; perp.previousClose=100; perp.sourceTime=now.addingTimeInterval(-10)
        perp.vendor="Trade.xyz 标记价"
        book.applySmart(["AAPL":perp],now:now)
        XCTAssertEqual(book.quotes["AAPL"]?.price,110)
        let later=now.addingTimeInterval(51)
        book.refresh(now:later)
        XCTAssertEqual(book.quotes["AAPL"]?.price,105)
        XCTAssertEqual(book.quotes["AAPL"]?.sourceTime,post)
        XCTAssertEqual(book.smartDisposition(for:"AAPL",now:later),.inherited("盘后收盘"))
    }
}
