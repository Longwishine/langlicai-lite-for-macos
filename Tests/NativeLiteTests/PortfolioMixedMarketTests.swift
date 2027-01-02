import XCTest
@testable import NativeLite

final class PortfolioMixedMarketTests:XCTestCase {
    func testDayHeaderUsesCompleteLiveValuationOnlyForRegularSpot() {
        var valuation=Valuation()
        valuation.hasData=true; valuation.cash=20; valuation.market=100
        XCTAssertEqual(PortfolioTrendDayChange.displayTotal(regularSpot:true,valuation:valuation),120)
        XCTAssertNil(PortfolioTrendDayChange.displayTotal(regularSpot:false,valuation:valuation))
        valuation.complete=false
        XCTAssertNil(PortfolioTrendDayChange.displayTotal(regularSpot:true,valuation:valuation))
    }
    func testShortWindowNoteUsesUntrimmedHistory() {
        let start=Date(timeIntervalSince1970:1000)
        XCTAssertEqual(PortfolioTrendDayChange.windowNote(first:start,last:start.addingTimeInterval(299),span:300),"从左到右绘制")
        XCTAssertEqual(PortfolioTrendDayChange.windowNote(first:start,last:start.addingTimeInterval(300),span:300),"右对齐最新")
        XCTAssertEqual(PortfolioTrendDayChange.windowNote(first:nil,last:start,span:300),"从左到右绘制")
    }
    func testChartBaselineUsesSessionOpeningWhenComplete() {
        var live=Valuation()
        live.opening=300
        live.day = -20
        XCTAssertEqual(PortfolioTrendDayChange.baseline(live:live,previousClose:200),300)
        live.dayComplete=false
        XCTAssertEqual(PortfolioTrendDayChange.baseline(live:live,previousClose:200),200)
        XCTAssertNil(PortfolioTrendDayChange.baseline(live:live,previousClose:.nan))
    }
    func testLiveTailRequiresCompleteCoverageAndNeverMovesBackwards() {
        let t=Date(timeIntervalSince1970:1_780_000_000)
        var bar=TrendBar(date:t,open:100,high:100,low:100,close:100)
        let sample=AssetSample(date:t.addingTimeInterval(5),usd:110,origin:"regularLive")
        let appended=PortfolioMinuteWindows.appendingLive([bar],sample:sample,positions:2)
        XCTAssertEqual(appended.count,2)
        XCTAssertEqual(appended.last?.close,110)
        XCTAssertEqual(PortfolioMinuteWindows.appendingLive(appended,sample:AssetSample(date:t,usd:90),positions:2),appended)
        bar.valuationInputs=[TrendValuationInput(positionIndex:0,currency:.usd,observedAt:t,source:nil,carried:false)]
        XCTAssertEqual(PortfolioMinuteWindows.appendingLive([bar],sample:sample,positions:2),[bar])
        XCTAssertEqual(PortfolioMinuteWindows.appendingLive([],sample:sample,positions:2),[])
    }
    func testDayChangeUsesSessionProfitAndFallsBackToPreviousClose() throws {
        var live=Valuation()
        live.day=12; live.opening=200
        let session=try XCTUnwrap(PortfolioTrendDayChange.resolve(live:live,previousClose:180,last:230))
        XCTAssertEqual(session.amount,12)
        XCTAssertEqual(session.base,200)
        live.dayComplete=false
        let fallback=try XCTUnwrap(PortfolioTrendDayChange.resolve(live:live,previousClose:180,last:230))
        XCTAssertEqual(fallback.amount,50)
        XCTAssertEqual(fallback.base,180)
        XCTAssertNil(PortfolioTrendDayChange.resolve(live:nil,previousClose:.nan,last:230))
    }
    private func date(_ c:Currency,_ day:Int,_ h:Int,_ m:Int,_ s:Int=0) -> Date {
        ExchangeCalendar.calendar(c).date(from:DateComponents(year:2026,month:11,day:day,hour:h,minute:m,second:s))!
    }
    private func bar(_ t:Date,_ price:Double,_ source:String="腾讯") -> TrendBar {
        TrendBar(date:t,open:price,high:price,low:price,close:price,source:source)
    }

    func testAsiaMondayCarriesFridayUSCloseWithoutFutureValues() {
        let cn=[bar(date(.cny,6,14,59),10),bar(date(.cny,9,9,30),11),bar(date(.cny,9,10,0),12)]
        let us=[bar(date(.usd,6,15,59),100),bar(date(.usd,6,16,0),101),
                bar(date(.usd,9,9,30),105)]
        let full=FinancialPlot.weightedMinutes(series:[cn,us],factors:[2,3],cash:10,
            currencies:[.cny,.usd],activeMarkets:true)
        let monday=PortfolioMinuteWindows.window(full,period:"1d",currencies:[.cny,.usd])
        // The primary US session defines the historical portfolio time axis.
        // Asian observations still update the carried value for the next US open.
        let asia=full.first {$0.date==date(.cny,9,9,30)}
        XCTAssertNil(asia)
        XCTAssertEqual(full.map(\.date),[date(.usd,6,15,59),date(.usd,9,9,30)])
        XCTAssertEqual(monday.last?.valuationInputs?.first?.observedAt,date(.cny,9,10,0))
        XCTAssertEqual(monday.last?.valuationInputs?.first?.carried,true)
        XCTAssertTrue(full.allSatisfy { b in (b.valuationInputs ?? []).allSatisfy {$0.observedAt<=b.date} })
        XCTAssertEqual(monday.last?.close,10+12*2+105*3)
        let beforeUS=FinancialPlot.weightedMinutes(series:[cn,Array(us.prefix(2))],factors:[2,3],cash:10,
            currencies:[.cny,.usd],activeMarkets:true)
        let asiaDay=PortfolioMinuteWindows.window(beforeUS,period:"1d",currencies:[.cny,.usd])
        XCTAssertEqual(asiaDay.map(\.date),[date(.usd,6,15,59)])
        XCTAssertEqual(asiaDay.last?.close,10+10*2+100*3)
        XCTAssertEqual(PortfolioMinuteWindows.window(beforeUS,period:"5m",currencies:[.cny,.usd]).count,1)
        let plot=FinancialPlot(bars:asiaDay,range:.day,markets:[.cny,.usd])
        XCTAssertEqual(plot.start,date(.usd,6,9,30))
        XCTAssertEqual(plot.end,date(.usd,6,16,0))
    }

    func testMixedHistoryExcludesPrimaryLunchAndCloseButCarriesOtherMarket() {
        let cn=[bar(date(.cny,9,9,30),10),bar(date(.cny,9,13,0),11)]
        let hk=[bar(date(.hkd,9,9,30),20),bar(date(.hkd,9,12,30),99),
                bar(date(.hkd,9,13,0),21),bar(date(.hkd,9,16,0),22),bar(date(.hkd,9,16,10),23)]
        let result=FinancialPlot.weightedMinutes(series:[cn,hk],factors:[1,1],cash:0,
            currencies:[.cny,.hkd],activeMarkets:true)
        XCTAssertEqual(result.map(\.date),[date(.hkd,9,9,30),date(.hkd,9,13,0),date(.hkd,9,16,0)])
        XCTAssertEqual(result.map(\.close),[30,32,33])
        let day=PortfolioMinuteWindows.window(result,period:"1d",currencies:[.cny,.hkd])
        XCTAssertEqual(day.map(\.date),result.map(\.date))
        let plot=FinancialPlot(bars:day,range:.day,markets:[.cny,.hkd])
        XCTAssertEqual(plot.start,date(.hkd,9,9,30))
        XCTAssertEqual(plot.end,date(.hkd,9,16,10))
    }

    func testUSMondayUsesKnownAsiaCloseAndPreservesSeconds() {
        let cn=[bar(date(.cny,9,15,0),20,"腾讯")]
        let us=[bar(date(.usd,9,9,30,15),100,"百度"),bar(date(.usd,9,9,31,40),101,"百度")]
        let result=FinancialPlot.weightedMinutes(series:[cn,us],factors:[1,1],cash:0,
            currencies:[.cny,.usd],activeMarkets:true)
        XCTAssertEqual(result.map(\.close),[120,121])
        XCTAssertEqual(result.map(\.date),us.map(\.date))
        XCTAssertEqual(result.last?.valuationInputs?.first?.observedAt,cn[0].date)
        XCTAssertEqual(result.last?.valuationInputs?.first?.carried,true)
        XCTAssertTrue(result.last?.source?.contains("百度")==true)
    }

    func testSparseLocalSamplesDoNotEraseHistoricalMinutes() {
        let history=(0..<5).map {bar(date(.usd,9,10,0).addingTimeInterval(Double($0)*60),Double(100+$0))}
        let local=[bar(date(.usd,9,10,0,20),200,"本地采样"),
                   bar(date(.usd,9,10,4,20),204,"本地采样")]
        let merged=PortfolioMinuteWindows.merge(history:history,local:local,period:"1h",currencies:[.usd])
        XCTAssertEqual(merged.map(\.close),[100,200,101,102,103,104,204])
        XCTAssertEqual(merged.first?.date,history.first?.date)
        let sameTime=bar(history[0].date,250,"本地采样")
        XCTAssertEqual(PortfolioMinuteWindows.merge(history:history,local:[sameTime],period:"1h",currencies:[.usd]).first?.close,250)
    }

    func testPinSurvivesVerticalDragAndRefreshesOrExpires() {
        let t=date(.usd,9,10,0), next=date(.usd,9,10,1)
        var cursor=FinancialCursorState()
        XCTAssertEqual(cursor.tap(t),t)
        XCTAssertFalse(cursor.endDrag()) // Vertical movement never starts a horizontal drag.
        XCTAssertTrue(cursor.isPinned)
        let refreshed=FinancialPlot(bars:[bar(t,105),bar(next,106)],range:.day,markets:[.usd])
        XCTAssertEqual(cursor.reconcile(refreshed)?.close,105)
        let expired=FinancialPlot(bars:[bar(next,106)],range:.day,markets:[.usd])
        XCTAssertNil(cursor.reconcile(expired))
        XCTAssertFalse(cursor.isPinned)
        _=cursor.tap(next)
        cursor.horizontalDrag()
        XCTAssertFalse(cursor.isPinned)
        XCTAssertTrue(cursor.endDrag())
        XCTAssertFalse(cursor.dragging)
    }
}
