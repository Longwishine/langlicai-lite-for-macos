import XCTest
@testable import NativeLite

final class AndroidHoldingsCandleParityTests:XCTestCase {
    func testAndroidWeightedCalendarCandles() throws {
        guard let path=ProcessInfo.processInfo.environment["NATIVE_LITE_CANDLE_ORACLE"] else {
            throw XCTSkip("Run scripts/test-holdings-candle-parity.sh with the Android checkout")
        }
        let lines=try String(contentsOfFile:path,encoding:.utf8).split(separator:"\n")
        XCTAssertEqual(lines.count,180)
        let calendar=ExchangeCalendar.calendar(.usd)
        let start=try XCTUnwrap(calendar.date(from:DateComponents(year:2020,month:1,day:6,hour:12)))
        for (name,range) in [("daily",FinancialRange.daily),("weekly",.weekly),("monthly",.monthly)] {
            var dates:[Date]=[], day=start
            for _ in 0..<75 {
                dates.append(day)
                if range == .daily {
                    repeat { day=calendar.date(byAdding:.day,value:1,to:day)! }
                    while calendar.component(.weekday,from:day)==1 || calendar.component(.weekday,from:day)==7
                } else {
                    day=calendar.date(byAdding:range == .weekly ? .weekOfYear : .month,value:1,to:day)!
                }
            }
            let series=(0..<3).map { j in
                dates.enumerated().map { i,date -> TrendBar in
                    let open=100+Double(j)*20+Double(i)*0.25
                    let close=open+Double((i+j)%5-2)*0.5
                    return TrendBar(date:date,open:open,high:max(open,close)+1,low:min(open,close)-1,close:close)
                }
            }
            let actual=FinancialPlot.weightedCandles(series:series,factors:[2.5,0.75,13],cash:123.45,
                range:range,markets:[.usd])
            let expected=lines.filter {$0.hasPrefix(name+"|")}
            XCTAssertEqual(actual.count,60,name)
            XCTAssertEqual(expected.count,60,name)
            for (bar,line) in zip(actual,expected) {
                let fields=line.split(separator:"|").compactMap {Double($0)}
                guard fields.count==5 else { XCTFail("Invalid oracle row"); continue }
                XCTAssertEqual(bar.date.timeIntervalSince1970*1000,fields[0],accuracy:0.5,name)
                for (value,reference) in zip([bar.open,bar.high,bar.low,bar.close],fields.dropFirst()) {
                    XCTAssertEqual(value,reference,accuracy:0.00000001,name)
                }
            }
        }
    }
}
