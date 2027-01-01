import XCTest
@testable import NativeLite

final class LiveTrendSamplingTests:XCTestCase {
    private func time(_ c:Currency,_ year:Int,_ month:Int,_ day:Int,_ hour:Int,_ minute:Int) -> Date {
        let cal=ExchangeCalendar.calendar(c)
        return cal.date(from:DateComponents(year:year,month:month,day:day,hour:hour,minute:minute))!
    }
    private func quote(_ symbol:String,_ price:Decimal,_ date:Date) -> Quote {
        Quote(symbol:symbol,name:symbol,price:price,previousClose:price,sourceTime:date,fetchedAt:date)
    }
    func testRegularSamplingRejectsStaleAndClosedQuotes() {
        let now=time(.usd,2026,6,1,10,0)
        var state=LedgerState()
        state.positions["AAPL"]=Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:2,cost:100)
        state.cash[.usd]=10
        let q=quote("AAPL",100,now.addingTimeInterval(-60))
        let sample=LiveTrendSampling.sample(state:state,quotes:["AAPL":q],fx:nil,now:now)
        XCTAssertEqual(sample?.usd,210)
        XCTAssertEqual(sample?.origin,"regularLive")
        XCTAssertNil(LiveTrendSampling.sample(state:state,quotes:["AAPL":quote("AAPL",100,now.addingTimeInterval(-901))],fx:nil,now:now))
        XCTAssertNil(LiveTrendSampling.sample(state:state,quotes:["AAPL":quote("AAPL",100,now.addingTimeInterval(1))],fx:nil,now:now))
        let closed=time(.usd,2026,6,1,17,0)
        XCTAssertNil(LiveTrendSampling.sample(state:state,quotes:["AAPL":q],fx:nil,now:closed))
    }
    func testMultipleMarketsCarryOnlyExpectedCloseAndRequireFreshFX() {
        let now=time(.usd,2026,6,1,10,0)
        let hkClose=time(.hkd,2026,6,1,16,0)
        var state=LedgerState()
        state.positions["AAPL"]=Position(symbol:"AAPL",name:"Apple",currency:.usd,shares:1,cost:80)
        state.positions["00700"]=Position(symbol:"00700",name:"Tencent",currency:.hkd,shares:2,cost:100)
        let quotes=["AAPL":quote("AAPL",100,now),"00700":quote("00700",80,hkClose)]
        let fx=FX(cny:7,hkd:8,sourceTime:now)
        XCTAssertEqual(LiveTrendSampling.sample(state:state,quotes:quotes,fx:fx,now:now)?.usd,120)
        XCTAssertNil(LiveTrendSampling.sample(state:state,quotes:quotes,fx:FX(cny:7,hkd:8,sourceTime:now.addingTimeInterval(-604801)),now:now))
        var old=quotes
        old["00700"]=quote("00700",80,time(.hkd,2026,5,29,16,0))
        XCTAssertNil(LiveTrendSampling.sample(state:state,quotes:old,fx:fx,now:now))
    }
    func testSamplingRequiresOnlyRatesActuallyUsed() {
        let now=time(.cny,2026,6,1,10,0)
        var state=LedgerState()
        state.positions["600519"]=Position(symbol:"600519",name:"测试",currency:.cny,shares:1,cost:600)
        let quotes=["600519":quote("600519",700,now)]
        XCTAssertEqual(LiveTrendSampling.sample(state:state,quotes:quotes,
            fx:FX(cny:7,hkd:0,sourceTime:now),now:now)?.usd,100)
        XCTAssertNil(LiveTrendSampling.sample(state:state,quotes:quotes,
            fx:FX(cny:0,hkd:8,sourceTime:now),now:now))
        let invalid=Valuation.calculate(state,quotes:quotes,fx:FX(cny:0,hkd:8,sourceTime:now),currency:.usd)
        XCTAssertFalse(invalid.complete)
        XCTAssertNil(invalid.total)
    }
    func testLunchAndHoliday() {
        XCTAssertFalse(LiveTrendSampling.regular(time(.cny,2026,6,1,12,0),.cny))
        XCTAssertTrue(LiveTrendSampling.regular(time(.cny,2026,6,1,13,0),.cny))
        XCTAssertFalse(LiveTrendSampling.regular(time(.usd,2026,7,3,10,0),.usd))
    }
    func testHongKongHalfDayTradesThroughNoon() {
        XCTAssertTrue(LiveTrendSampling.regular(time(.hkd,2026,12,24,11,59),.hkd))
        XCTAssertTrue(LiveTrendSampling.regular(time(.hkd,2026,12,24,12,0),.hkd))
        XCTAssertTrue(LiveTrendSampling.regular(time(.hkd,2026,12,24,12,9),.hkd))
        XCTAssertFalse(LiveTrendSampling.regular(time(.hkd,2026,12,24,12,10),.hkd))
        XCTAssertFalse(LiveTrendSampling.regular(time(.hkd,2026,12,24,13,0),.hkd))
        XCTAssertFalse(LiveTrendSampling.regular(time(.hkd,2026,12,23,12,5),.hkd))
        XCTAssertTrue(LiveTrendSampling.regular(time(.hkd,2026,12,23,13,0),.hkd))
    }
    func testSessionIntervalsMatchCalendarRulesAtEveryMinute() throws {
        for currency in Currency.allCases {
            for (year,month,day) in [(2026,3,9),(2026,6,1),(2026,11,27),(2026,12,23),(2026,12,24)] {
                let anchor=time(currency,year,month,day,10,0)
                guard let session=LiveTrendSampling.session(anchor,currency) else { continue }
                let cal=ExchangeCalendar.calendar(currency)
                let start=cal.startOfDay(for:anchor)
                for minute in -1...1440 {
                    let date=start.addingTimeInterval(Double(minute*60)+37)
                    let m=cal.component(.hour,from:date)*60+cal.component(.minute,from:date)
                    let same=cal.isDate(date,inSameDayAs:start)
                    let expected:Bool
                    switch currency {
                    case .usd: expected=same && m>=570 && date<session.close
                    case .cny: expected=same && ((555..<565).contains(m) || (570..<690).contains(m) || (780..<900).contains(m))
                    case .hkd:
                        let end=cal.component(.hour,from:session.close)*60+cal.component(.minute,from:session.close)
                        expected=same && m>=540 && date<session.close && (end<780 || m<720 || m>=780)
                    }
                    XCTAssertEqual(session.contains(date),expected,"\(currency) \(year)-\(month)-\(day) minute \(minute)")
                }
            }
        }
    }
    func testVisibleSamplesKeepLatestObservationPerBucket() {
        let start=Date(timeIntervalSince1970:1_700_000_000)
        let samples=(0..<30).map { i in
            AssetSample(date:start.addingTimeInterval(Double(i)),usd:Decimal(i),origin:i==12 ? nil : "regularLive")
        }
        let visible=LiveTrendSampling.visibleSamples(samples,since:start.addingTimeInterval(5),bucket:10)
        XCTAssertEqual(visible.last?.usd,29)
        XCTAssertLessThan(visible.count,5)
        XCTAssertTrue(visible.allSatisfy {$0.origin=="regularLive"})
        XCTAssertTrue(LiveTrendSampling.visibleSamples(samples,since:start.addingTimeInterval(40),bucket:10).isEmpty)
    }
    @MainActor func testSamplePersistenceAndPreviewIsolation() async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        let now=time(.usd,2026,6,1,10,0)
        var saved=SavedPortfolio()
        saved.entries=[
            Entry(kind:.deposit,currency:.usd,date:now.addingTimeInterval(-86400),amount:1000),
            Entry(kind:.buy,currency:.usd,symbol:"AAPL",name:"Apple",date:now.addingTimeInterval(-3600),amount:100,shares:1,price:100)
        ]
        saved.quotes=["AAPL":quote("AAPL",110,now)]
        let file=folder.appendingPathComponent("portfolio.json")
        try JSONEncoder().encode(saved).write(to:file)
        let store=PortfolioStore(directory:folder)
        store.acceptRegularQuotes(saved.quotes)
        store.recordLiveTrend(now:now)
        XCTAssertEqual(store.liveTrendSamples.last?.usd,1010)
        store.acceptRegularQuotes(["AAPL":quote("AAPL",90,now.addingTimeInterval(-60))])
        store.recordLiveTrend(now:now.addingTimeInterval(10))
        XCTAssertEqual(store.data.quotes["AAPL"]?.price,110)
        XCTAssertEqual(store.liveTrendSamples.count,1)
        store.acceptRegularQuotes([:])
        store.recordLiveTrend(now:now.addingTimeInterval(20))
        XCTAssertEqual(store.liveTrendSamples.count,1)
        store.flushLiveTrend()
        let disk=try JSONDecoder().decode(SavedPortfolio.self,from:Data(contentsOf:file))
        XCTAssertEqual(disk.samples,store.liveTrendSamples)
        store.setPreview(true)
        try store.setVoided(store.data.entries.last!.id,true)
        store.setPreview(false)
        XCTAssertEqual(store.liveTrendSamples,disk.samples)
        XCTAssertEqual(store.data.entries,saved.entries)
        XCTAssertEqual(try JSONDecoder().decode(SavedPortfolio.self,from:Data(contentsOf:file)).entries,saved.entries)
    }
    @MainActor func testPublicQuotePollingInIsolatedStore() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"]=="1" else {
            throw XCTSkip("需要公开行情网络测试")
        }
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        var saved=SavedPortfolio()
        saved.watchlist=["AAPL"]
        let file=folder.appendingPathComponent("portfolio.json")
        try JSONEncoder().encode(saved).write(to:file)
        let store=PortfolioStore(directory:folder)
        async let first=store.pollRegularQuotes()
        async let second=store.pollRegularQuotes()
        let (a,b)=await (first,second)
        XCTAssertGreaterThan(a?["AAPL"]?.price ?? 0,0)
        XCTAssertEqual(a?["AAPL"]?.sourceTime,b?["AAPL"]?.sourceTime)
        XCTAssertNotNil(store.data.quotes["AAPL"])
        let disk=try JSONDecoder().decode(SavedPortfolio.self,from:Data(contentsOf:file))
        XCTAssertTrue(disk.quotes.isEmpty)
    }
}
