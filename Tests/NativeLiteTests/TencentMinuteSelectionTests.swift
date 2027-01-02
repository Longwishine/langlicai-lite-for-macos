import XCTest
@testable import NativeLite

final class TencentMinuteSelectionTests:XCTestCase {
    func testSelectionMatchesCalendarGroupingForUnorderedAndDuplicateDays() {
        for currency in Currency.allCases {
            let cal=ExchangeCalendar.calendar(currency)
            let now=cal.date(from:DateComponents(year:2026,month:6,day:9,hour:17))!
            let clock=currency == .usd ? ["0930","0931","1600"] :
                currency == .hkd ? ["0930","0931","1200"] : ["0930","0931","1130"]
            let dates=["20260608","20260601","20260605","20260602","20260609","20260603","20260604","20260608","20260610"]
            let days=dates.enumerated().map { index,date -> [String:Any] in
                ["date":date,"data":clock.map {"\($0) \(100+index)"}+["bad","0932 NaN","2500 12"]]
            }
            var all:[Date:TrendBar]=[:]
            for day in days {
                for bar in PortfolioHistory.parseTencentDays([day],currency:currency,now:now,five:true) {
                    all[bar.date]=bar
                }
            }
            let sorted=all.values.sorted {$0.date<$1.date}
            let sessionDays=Set(sorted.map {cal.startOfDay(for:$0.date)}).sorted()
            XCTAssertEqual(sessionDays.count,7)
            for five in [false,true] {
                let allowed=Set(sessionDays.suffix(five ? 5 : 1))
                let expected=sorted.filter {allowed.contains(cal.startOfDay(for:$0.date))}
                XCTAssertEqual(PortfolioHistory.parseTencentDays(days,currency:currency,now:now,five:five),expected)
            }
            XCTAssertTrue(PortfolioHistory.parseTencentDays([],currency:currency,now:now,five:true).isEmpty)
        }
    }
    func testFallbackMatchesCalendarGroupingAcrossDayBoundaries() {
        let cal=ExchangeCalendar.calendar(.usd)
        let start=cal.date(from:DateComponents(year:2026,month:3,day:8,hour:0))!
        for offset in [0,1,23,24,25,48] {
            for varied in [false,true] {
                var bars:[TrendBar]=[]
                for i in 0..<20 {
                    let date=start.addingTimeInterval(Double(offset*3600+i*60))
                    let price=varied && i==12 ? 101.0 : 100.0
                    bars.append(TrendBar(date:date,open:price,high:price,low:price,close:price))
                }
                let day=bars.filter {cal.isDate($0.date,inSameDayAs:bars.last!.date)}
                XCTAssertEqual(BaiduIntradayHistory.needsFallback(bars),day.count>=10 && Set(day.map(\.close)).count<=1)
            }
        }
    }
}
