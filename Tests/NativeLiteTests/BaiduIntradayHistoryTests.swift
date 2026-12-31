import Foundation
import XCTest
@testable import NativeLite

final class BaiduIntradayHistoryTests:XCTestCase {
    private func date(_ day:Int,_ hour:Int,_ minute:Int) -> Date {
        ExchangeCalendar.calendar(.usd).date(from:DateComponents(year:2026,month:6,day:day,hour:hour,minute:minute))!
    }
    private func bar(_ date:Date,_ price:Double) -> TrendBar {
        TrendBar(date:date,open:price,high:price,low:price,close:price)
    }
    private func row(_ date:Date,_ price:Any) -> [String:Any] {
        ["time":Int64(date.timeIntervalSince1970),"price":price]
    }
    private func payload(_ rows:[[String:Any]],code:String="AAPL",exchange:String="US",
                         status:Int=0,extraCode:Bool=false) throws -> Data {
        var result:[String:Any]=["basicinfos":["code":code,"exchange":exchange],"priceinfo":rows]
        if extraCode { result["code"]="error" }
        return try JSONSerialization.data(withJSONObject:["ResultCode":status,"Result":result])
    }

    func testParseValidatesIdentitySessionTimeAndPrices() throws {
        let rows=[
            row(date(1,9,30),"100"),row(date(1,9,31),101),
            row(date(1,9,31),"102"),row(date(1,16,0),"103"),
            row(date(1,16,1),"104"),row(date(1,9,29),"99"),
            row(date(2,10,0),"110"),row(date(1,9,32),"NaN"),
            row(date(1,9,33),"0"),row(date(1,9,34),"-1"),
            row(date(1,9,35),"1e-20"),row(date(1,9,36),"1.2345678901234567890123456"),
            row(date(1,9,37),"100oops")
        ]
        let now=date(1,16,5)
        let result=BaiduIntradayHistory.parse(data:try payload(rows),symbol:"AAPL",now:now)
        XCTAssertEqual(result.map(\.date),[date(1,9,30),date(1,9,31),date(1,16,0)])
        XCTAssertEqual(result.map(\.close),[100,102,103])
        XCTAssertTrue(result.allSatisfy {$0.source=="百度"})
        for data in [try payload(rows,code:"MSFT"),try payload(rows,exchange:"HK"),
                     try payload(rows,status:1),try payload(rows,extraCode:true)] {
            XCTAssertTrue(BaiduIntradayHistory.parse(data:data,symbol:"AAPL",now:now).isEmpty)
        }
        XCTAssertTrue(BaiduIntradayHistory.parse(data:try payload(rows),symbol:"../AAPL",now:now).isEmpty)
    }

    func testFallbackTriggerAndMerge() {
        let a=(0..<10).map {bar(date(1,9,30).addingTimeInterval(Double($0)*60),100)}
        let b=[bar(date(1,9,30),101),bar(date(1,9,31),102)]
        XCTAssertTrue(BaiduIntradayHistory.needsFallback([]))
        XCTAssertFalse(BaiduIntradayHistory.needsFallback(Array(a.prefix(9))))
        XCTAssertTrue(BaiduIntradayHistory.needsFallback(a))
        XCTAssertFalse(BaiduIntradayHistory.needsFallback(a+[bar(date(1,9,40),101)]))
        XCTAssertEqual(BaiduIntradayHistory.merge(tencent:a,baidu:[bar(date(1,9,30),101)],fiveDays:false).map(\.close),a.map(\.close))
        XCTAssertEqual(BaiduIntradayHistory.merge(tencent:a,baidu:b,fiveDays:false).map(\.close),[101,102])
        XCTAssertEqual(BaiduIntradayHistory.merge(tencent:[],baidu:[bar(date(1,9,30),101)],fiveDays:false).count,1)
    }

    func testFiveDayMergeReplacesOnlyFallbackDayAndCapsSessions() {
        let original=(1...6).map {bar(date($0,10,0),Double($0)+100)}
        // June 1 is Monday. These synthetic dates test day grouping independently of parsing.
        let replacement=[bar(date(5,10,0),200),bar(date(5,10,1),201)]
        // Use a flat latest Tencent day with ten observations to trigger fallback.
        let flat=(0..<10).map {bar(date(6,10,0).addingTimeInterval(Double($0)*60),106)}
        let merged=BaiduIntradayHistory.merge(tencent:Array(original.dropLast())+flat,baidu:replacement,fiveDays:true)
        let days=Set(merged.map {ExchangeCalendar.calendar(.usd).startOfDay(for:$0.date)})
        XCTAssertEqual(days.count,5)
        XCTAssertFalse(merged.contains {$0.close==105})
        XCTAssertTrue(merged.contains {$0.close==200})
        XCTAssertTrue(merged.contains {$0.close==201})
        XCTAssertTrue(merged.contains {$0.close==106})
    }
}
