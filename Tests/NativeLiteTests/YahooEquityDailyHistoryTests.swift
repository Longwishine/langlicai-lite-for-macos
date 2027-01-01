import XCTest
@testable import NativeLite

final class YahooEquityDailyHistoryTests:XCTestCase {
    private let now=Date(timeIntervalSince1970:1_800_000_000)
    private func payload(meta overrides:[String:Any]=[:],times:[Any]=[1_780_321_800],
                         quote:[String:[Any]]?=nil,adj:[Any]=[50]) throws -> Data {
        var meta:[String:Any]=["symbol":"AAPL","instrumentType":"EQUITY","currency":"USD",
            "exchangeName":"NMS","exchangeTimezoneName":"America/New_York","dataGranularity":"1d"]
        for (k,v) in overrides { meta[k]=v }
        let prices=quote ?? ["open":[100],"high":[110],"low":[90],"close":[100]]
        let result:[String:Any]=["meta":meta,"timestamp":times,
            "indicators":["quote":[prices],"adjclose":[["adjclose":adj]]]]
        return try JSONSerialization.data(withJSONObject:["chart":["result":[result],"error":NSNull()]])
    }
    private func stamp(_ year:Int,_ month:Int,_ day:Int,_ hour:Int=9,_ minute:Int=30) -> Double {
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=TimeZone(identifier:"America/New_York")!
        return cal.date(from:DateComponents(year:year,month:month,day:day,hour:hour,minute:minute))!.timeIntervalSince1970
    }
    func testSymbolAndURLValidation() {
        XCTAssertEqual(YahooEquityDailyHistory.yahooSymbol("AAPL"),"AAPL")
        XCTAssertEqual(YahooEquityDailyHistory.yahooSymbol("BRK.B"),"BRK-B")
        XCTAssertEqual(YahooEquityDailyHistory.yahooSymbol("BRK-B"),"BRK-B")
        for s in ["^GSPC","AAPL/USD","aapl","HK00700","600519","AAPL?x=1","ABC.DE",""] {
            XCTAssertNil(YahooEquityDailyHistory.url(symbol:s),s)
        }
        XCTAssertEqual(YahooEquityDailyHistory.url(symbol:"AAPL")?.host,"query1.finance.yahoo.com")
        for (period,range) in [(YahooEquityDailyHistory.Period.day,"1y"),(.week,"5y"),(.month,"10y")] {
            let components=URLComponents(url:YahooEquityDailyHistory.url(symbol:"AAPL",period:period)!,resolvingAgainstBaseURL:false)!
            let query=Dictionary(uniqueKeysWithValues:(components.queryItems ?? []).map {($0.name,$0.value ?? "")})
            XCTAssertEqual(query["range"],range)
            XCTAssertEqual(query["interval"],"1d")
            XCTAssertEqual(query["includeAdjustedClose"],"true")
        }
    }
    func testAdjustedOHLCAndExchangeLocalDaysAcrossDST() throws {
        let times=[stamp(2026,3,6),stamp(2026,3,9)]
        let data=try payload(times:times,quote:["open":[100,200],"high":[110,220],
            "low":[90,180],"close":[100,200]],adj:[50,150])
        let bars=YahooEquityDailyHistory.parse(data:data,symbol:"AAPL",now:now)
        XCTAssertEqual(bars.count,2)
        guard bars.count==2 else { return }
        XCTAssertEqual(bars[0].open,50)
        XCTAssertEqual(bars[0].high,55)
        XCTAssertEqual(bars[0].low,45)
        XCTAssertEqual(bars[0].close,50)
        XCTAssertEqual(bars[1].high,165)
        XCTAssertEqual(bars[1].low,135)
        XCTAssertEqual(bars[1].close,150)
        XCTAssertEqual(bars[1].source,"Yahoo 前复权")
        XCTAssertEqual(bars[1].date.timeIntervalSince(bars[0].date),71*3600)
    }
    func testRejectsWrongIdentityAndUnverifiedAdjustment() throws {
        for override:[String:Any] in [
            ["symbol":"MSFT"],["instrumentType":"ETF"],["currency":"HKD"],
            ["exchangeName":"CCC"],["exchangeTimezoneName":"UTC"],["dataGranularity":"1wk"]
        ] {
            let data=try payload(meta:override,times:[stamp(2026,6,1)])
            XCTAssertTrue(YahooEquityDailyHistory.parse(data:data,symbol:"AAPL",now:now).isEmpty)
        }
        let missing=try payload(times:[stamp(2026,6,1)],adj:[NSNull()])
        XCTAssertTrue(YahooEquityDailyHistory.parse(data:missing,symbol:"AAPL",now:now).isEmpty)
        let mismatched=try payload(times:[stamp(2026,6,1)],adj:[])
        XCTAssertTrue(YahooEquityDailyHistory.parse(data:mismatched,symbol:"AAPL",now:now).isEmpty)
    }
    func testWeeklyAndMonthlyAggregateAdjustedDailyBars() throws {
        let times=[stamp(2026,1,30),stamp(2026,2,2),stamp(2026,2,3),stamp(2026,2,6),stamp(2026,2,9)]
        let data=try payload(times:times,quote:["open":[100,100,100,100,100],
            "high":[110,120,130,125,115],"low":[90,85,80,88,89],"close":[100,100,100,100,100]],
            adj:[50,50,50,50,50])
        let weeks=YahooEquityDailyHistory.parse(data:data,symbol:"AAPL",period:.week,now:now)
        XCTAssertEqual(weeks.count,3)
        guard weeks.count==3 else { return }
        XCTAssertEqual(weeks[1].open,50)
        XCTAssertEqual(weeks[1].high,65)
        XCTAssertEqual(weeks[1].low,40)
        XCTAssertEqual(weeks[1].close,50)
        XCTAssertEqual(weeks[1].date,ExchangeCalendar.calendar(.usd).startOfDay(for:Date(timeIntervalSince1970:times[3])))
        let months=YahooEquityDailyHistory.parse(data:data,symbol:"AAPL",period:.month,now:now)
        XCTAssertEqual(months.count,2)
        XCTAssertEqual(months.last?.high,65)
        XCTAssertEqual(months.last?.low,40)
        XCTAssertEqual(months.last?.date,ExchangeCalendar.calendar(.usd).startOfDay(for:Date(timeIntervalSince1970:times[4])))
    }
    func testLimitAppliedAfterAggregation() throws {
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=TimeZone(identifier:"America/New_York")!
        let base=cal.date(from:DateComponents(year:2010,month:1,day:1,hour:9,minute:30))!
        let dates=(0..<130).map { i -> Date in
            var day=cal.date(byAdding:.month,value:i,to:base)!
            while [1,7].contains(cal.component(.weekday,from:day)) { day=cal.date(byAdding:.day,value:1,to:day)! }
            return day
        }
        let prices=Array(repeating:100,count:dates.count)
        let data=try payload(times:dates.map(\.timeIntervalSince1970),
            quote:["open":prices,"high":prices,"low":prices,"close":prices],adj:prices)
        let months=YahooEquityDailyHistory.parse(data:data,symbol:"AAPL",period:.month,now:now)
        XCTAssertEqual(months.count,120)
        XCTAssertEqual(months.first?.date,cal.startOfDay(for:dates[10]))
    }
    func testRejectsInvalidRowsFutureAndDuplicateDays() throws {
        let t=stamp(2026,6,1)
        let duplicate=try payload(times:[t,t+60],quote:["open":[100,100],"high":[110,110],
            "low":[90,90],"close":[100,100]],adj:[50,50])
        XCTAssertTrue(YahooEquityDailyHistory.parse(data:duplicate,symbol:"AAPL",now:now).isEmpty)
        for data in [
            try payload(times:[t],quote:["open":[100],"high":[99],"low":[90],"close":[100]]),
            try payload(times:[t],adj:[true]),
            try payload(times:[stamp(2026,6,6)]),
            try payload(times:[stamp(2028,1,3)]),
            try payload(times:[stamp(2026,6,1,8,0)])
        ] {
            XCTAssertTrue(YahooEquityDailyHistory.parse(data:data,symbol:"AAPL",now:now).isEmpty)
        }
    }
    func testOptionalPublicAAPLResponse() throws {
        guard let path=ProcessInfo.processInfo.environment["YAHOO_PUBLIC_AAPL_JSON"] else { return }
        let data=try Data(contentsOf:URL(fileURLWithPath:path))
        let bars=YahooEquityDailyHistory.parse(data:data,symbol:"AAPL",now:Date())
        XCTAssertEqual(bars.count,120)
        XCTAssertTrue(bars.allSatisfy {$0.low<=min($0.open,$0.close) && $0.high>=max($0.open,$0.close)})
        XCTAssertTrue(bars.allSatisfy {$0.source=="Yahoo 前复权"})
        for period in [YahooEquityDailyHistory.Period.week,.month] {
            let base=URL(fileURLWithPath:path).deletingLastPathComponent()
            let file=base.appendingPathComponent("aapl-\(period.rawValue).json")
            let raw=try Data(contentsOf:file)
            let aggregated=YahooEquityDailyHistory.parse(data:raw,symbol:"AAPL",period:period,now:Date())
            XCTAssertEqual(aggregated.count,120,period.rawValue)
            XCTAssertTrue(aggregated.allSatisfy {$0.low<=min($0.open,$0.close) && $0.high>=max($0.open,$0.close)})
            XCTAssertTrue(zip(aggregated,aggregated.dropFirst()).allSatisfy {$0.date<$1.date})
        }
    }
}
