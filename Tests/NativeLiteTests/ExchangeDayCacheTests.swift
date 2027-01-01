import XCTest
@testable import NativeLite

final class ExchangeDayCacheTests:XCTestCase {
    func testCachedDaysAndClosesMatchCalendarAcrossSessions() {
        for market in Currency.allCases {
            let cal=ExchangeCalendar.calendar(market)
            let start=cal.date(from:DateComponents(year:2026,month:1,day:1))!
            for offset in stride(from:0,to:730,by:3) {
                let day=cal.date(byAdding:.day,value:offset,to:start)!
                let afternoon=day.addingTimeInterval(14*3600)
                let expected=ExchangeCalendar.computeTradingDay(day,market)
                XCTAssertEqual(ExchangeCalendar.tradingDay(day,market),expected)
                XCTAssertEqual(ExchangeCalendar.tradingDay(afternoon,market),expected)
                XCTAssertEqual(ExchangeCalendar.close(day,market),ExchangeCalendar.computeClose(day,market))
                XCTAssertEqual(ExchangeCalendar.close(afternoon,market),ExchangeCalendar.computeClose(day,market))
            }
        }
    }
    func testRepeatedTradingDayLookupBenchmark() {
        let date=ExchangeCalendar.calendar(.usd).date(from:DateComponents(year:2026,month:6,day:2,hour:12))!
        let start=Date()
        var count=0
        for _ in 0..<10000 { if ExchangeCalendar.tradingDay(date,.usd) { count+=1 } }
        XCTAssertEqual(count,ExchangeCalendar.computeTradingDay(date,.usd) ? 10000 : 0)
        print("EXCHANGE cached 10000 day lookups: \(Date().timeIntervalSince(start)*1000) ms")
        let uncachedStart=Date()
        var uncached=0
        for _ in 0..<1000 { if ExchangeCalendar.computeTradingDay(date,.usd) { uncached+=1 } }
        XCTAssertEqual(uncached,count/10)
        print("EXCHANGE uncached 1000 day lookups: \(Date().timeIntervalSince(uncachedStart)*1000) ms")
    }
}
