import Foundation
import XCTest
@testable import NativeLite

final class FinancialHistoryParsingTests:XCTestCase {
    private func date(_ currency:Currency,_ year:Int,_ month:Int,_ day:Int,_ hour:Int=0,_ minute:Int=0) -> Date {
        ExchangeCalendar.calendar(currency).date(from:DateComponents(year:year,month:month,day:day,hour:hour,minute:minute))!
    }
    private func payload(_ code:String,_ fields:[String:Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject:["code":0,"data":[code:fields]])
    }
    private func parse(_ data:Data,code:String="sh600000",period:String="day",
                       currency:Currency = .cny,now:Date) -> [TrendBar] {
        PortfolioHistory.parseCandles(data:data,code:code,period:period,currency:currency,now:now)
    }

    func testMinuteCompactTimestampOrderingValidationAndDeduplication() throws {
        let rows:[[String]]=[
            ["202606011005","10","11","12","9"], // Future
            ["202606010935","10","11","12","9"],
            ["202606010930","9","10","11","8"],
            ["202602300930","10","11","12","9"], // Invalid calendar date
            ["202606010940","10","13","12","9"], // Close above high
            ["202606010945","10","11","12","0"], // Nonpositive low
            ["202606010950","10","11"],           // Incomplete
            ["202606010935","11","12","13","10"], // Last valid duplicate wins
            ["202606011000","12","13","14","11"]  // Exact now is allowed
        ]
        let data=try payload("sh600000",["m5":rows])
        let bars=parse(data,period:"m5",now:date(.cny,2026,6,1,10))
        XCTAssertEqual(bars.map(\.date),[date(.cny,2026,6,1,9,30),date(.cny,2026,6,1,9,35),date(.cny,2026,6,1,10)])
        guard bars.count==3 else { return }
        XCTAssertEqual(bars[1].open,11)
        XCTAssertEqual(bars[1].close,12)
        XCTAssertEqual(bars[1].high,13)
        XCTAssertEqual(bars[1].low,10)
    }

    func testAdjustedSeriesPreferredAndPlainFallback() throws {
        let adjusted=[["2026-06-01","10","11","12","9"]]
        let plain=[["2026-06-01","100","110","120","90"]]
        let now=date(.usd,2026,6,1,12)
        let both=try payload("usAAPL",["qfqday":adjusted,"day":plain])
        let fallback=try payload("usAAPL",["day":plain])
        let emptyAdjusted=try payload("usAAPL",["qfqday":[[String]](),"day":plain])
        let qfq=parse(both,code:"usAAPL",currency:.usd,now:now)
        XCTAssertEqual(qfq.first?.close,11)
        XCTAssertEqual(qfq.first?.date,date(.usd,2026,6,1))
        XCTAssertEqual(qfq.first?.source,"前复权")
        XCTAssertEqual(parse(fallback,code:"usAAPL",currency:.usd,now:now).first?.close,110)
        XCTAssertEqual(parse(fallback,code:"usAAPL",currency:.usd,now:now).first?.source,"腾讯行情")
        // Android uses the adjusted array when present, including an empty array.
        XCTAssertTrue(parse(emptyAdjusted,code:"usAAPL",currency:.usd,now:now).isEmpty)
    }

    func testLatest120ValidBarsAfterSortingAndDeduplication() throws {
        let cal=ExchangeCalendar.calendar(.cny)
        let fmt=DateFormatter()
        fmt.locale=Locale(identifier:"en_US_POSIX")
        fmt.timeZone=cal.timeZone
        fmt.dateFormat="yyyy-MM-dd"
        let first=date(.cny,2025,1,1)
        let dates=(0..<125).map { cal.date(byAdding:.day,value:$0,to:first)! }
        var rows=dates.reversed().map { [fmt.string(from:$0),"10","11","12","9"] }
        rows.append([fmt.string(from:dates[124]),"20","21","22","19"])
        rows.append(["2030-01-01","10","11","12","9"])
        let bars=parse(try payload("sh600000",["day":rows]),now:date(.cny,2026,6,1))
        XCTAssertEqual(bars.count,120)
        XCTAssertEqual(bars.first?.date,dates[5])
        XCTAssertEqual(bars.last?.date,dates[124])
        XCTAssertEqual(bars.last?.close,21)
    }

    func testDailyFutureAndInvalidPayloads() throws {
        let rows=[
            ["2026-06-01","10","11","12","9"],
            ["2026-06-02","10","11","12","9"],
            ["2026-02-30","10","11","12","9"],
            ["2026-05-29","10","11","8","9"],
            ["2026-05-28","10","11","12","11"]
        ]
        let now=date(.cny,2026,6,1,10)
        let data=try payload("sh600000",["day":rows])
        XCTAssertEqual(parse(data,now:now).map(\.date),[date(.cny,2026,6,1)])
        XCTAssertTrue(parse(data,code:"missing",now:now).isEmpty)
        XCTAssertTrue(parse(Data("not json".utf8),now:now).isEmpty)
        let error=try JSONSerialization.data(withJSONObject:["code":1,"data":["sh600000":["day":rows]]])
        XCTAssertTrue(parse(error,now:now).isEmpty)
    }

    func testAllCalendarAndMinutePeriodKeys() throws {
        let now=date(.cny,2026,6,1,10)
        for period in ["day","week","month","season","year"] {
            let data=try payload("sh600000",[period:[["2026-06-01","10","11","12","9"]]])
            let bars=parse(data,period:period,now:now)
            XCTAssertEqual(bars.count,1,period)
            XCTAssertEqual(bars.first?.date,date(.cny,2026,6,1),period)
        }
        for period in ["m1","m5","m15","m30","m60","m120"] {
            let data=try payload("sh600000",[period:[["202606010930","10","11","12","9"]]])
            let bars=parse(data,period:period,now:now)
            XCTAssertEqual(bars.count,1,period)
            XCTAssertEqual(bars.first?.date,date(.cny,2026,6,1,9,30),period)
        }
    }

    func testNumericValuesAndMissingStatusCode() throws {
        let rows:[Any]=[
            ["2026-06-01",10,11,12,9] as [Any],
            ["2026-05-29","NaN","11","12","9"],
            ["2026-05-28","10","11","Infinity","9"]
        ]
        let data=try JSONSerialization.data(withJSONObject:["data":["sh600000":["day":rows]]])
        let bars=parse(data,now:date(.cny,2026,6,1,10))
        XCTAssertEqual(bars.count,1)
        XCTAssertEqual(bars.first?.close,11)
    }
}
