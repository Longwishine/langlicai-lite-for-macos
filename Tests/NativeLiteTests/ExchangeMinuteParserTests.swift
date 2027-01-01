import XCTest
@testable import NativeLite

final class ExchangeMinuteParserTests:XCTestCase {
    func testMatchesExchangeLocalTimestampsAndRejectsInvalidInput() throws {
        for market in Currency.allCases {
            let calendar=ExchangeCalendar.calendar(market)
            let formatter=DateFormatter()
            formatter.locale=Locale(identifier:"en_US_POSIX")
            formatter.timeZone=calendar.timeZone
            formatter.dateFormat="yyyyMMdd HHmm"
            formatter.isLenient=false
            for date in ["20260306","20260309","20260602","20261224","20270315"] {
                let parser=try XCTUnwrap(ExchangeMinuteParser(date:date,calendar:calendar))
                for time in ["0000","0930","1130","1300","1600","2359"] {
                    XCTAssertEqual(parser.time(time),formatter.date(from:date+" "+time),market.rawValue+date+time)
                }
                for invalid in ["930","2460","1260","abcd","09:30"] { XCTAssertNil(parser.time(invalid)) }
            }
            for invalid in ["20260230","20261301","20260001","2026-06-02","abcdefgh"] {
                XCTAssertNil(ExchangeMinuteParser(date:invalid,calendar:calendar))
            }
        }
    }
    func testTimestampParsingBenchmark() throws {
        let calendar=ExchangeCalendar.calendar(.usd)
        let parser=try XCTUnwrap(ExchangeMinuteParser(date:"20260602",calendar:calendar))
        let formatter=DateFormatter(); formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.timeZone=calendar.timeZone; formatter.dateFormat="yyyyMMdd HHmm"
        let times=(0..<390).map {String(format:"%02d%02d",(570+$0)/60,(570+$0)%60)}
        let start=Date()
        let fast=times.compactMap {parser.time($0)}
        let fastTime=Date().timeIntervalSince(start)
        let slowStart=Date()
        let slow=times.compactMap {formatter.date(from:"20260602 "+$0)}
        XCTAssertEqual(fast,slow)
        print("MINUTE parser 390: \(fastTime*1000) ms, formatter: \(Date().timeIntervalSince(slowStart)*1000) ms")
    }
    func testDaylightSavingTransitionRejectsMissingLocalTime() throws {
        let calendar=ExchangeCalendar.calendar(.usd)
        let spring=try XCTUnwrap(ExchangeMinuteParser(date:"20260308",calendar:calendar))
        XCTAssertNil(spring.time("0230"))
        let after=try XCTUnwrap(spring.time("0330"))
        XCTAssertEqual(calendar.component(.hour,from:after),3)
        let fall=try XCTUnwrap(ExchangeMinuteParser(date:"20261101",calendar:calendar))
        let repeated=try XCTUnwrap(fall.time("0130"))
        XCTAssertEqual(calendar.component(.hour,from:repeated),1)
        XCTAssertEqual(calendar.component(.minute,from:repeated),30)
    }
}
