import XCTest
@testable import NativeLite

final class ConfirmedCalendarBoundaryTests:XCTestCase {
    private func day(_ y:Int,_ m:Int,_ d:Int,_ currency:Currency) -> Date {
        ExchangeCalendar.date(y,m,d,ExchangeCalendar.calendar(currency))
    }
    func testFull2027TradingDayAndEarlyCloseCounts() {
        for (currency,count,earlyCount,normalClose) in [
            (Currency.cny,243,0,900),(.hkd,248,3,970),(.usd,251,1,960)
        ] {
            let cal=ExchangeCalendar.calendar(currency)
            var date=day(2027,1,1,currency), sessions=0, early=0
            let end=day(2028,1,1,currency)
            while date<end {
                if ExchangeCalendar.tradingDay(date,currency) {
                    sessions+=1
                    let close=ExchangeCalendar.close(date,currency)
                    if cal.component(.hour,from:close)*60+cal.component(.minute,from:close)<normalClose { early+=1 }
                }
                date=cal.date(byAdding:.day,value:1,to:date)!
            }
            XCTAssertEqual(sessions,count,currency.rawValue)
            XCTAssertEqual(early,earlyCount,currency.rawValue)
        }
        XCTAssertEqual(ExchangeCalendar.us_2027_holidays.count,10)
    }
    func testOfficial2027MainlandAndHongKongBoundaries() {
        for (currency,closed,open) in [
            (Currency.cny,[(1,1),(2,5),(2,12),(4,5),(6,9),(9,15),(10,7)],[(1,4),(2,15),(5,6),(6,10),(10,8)]),
            (.hkd,[(1,1),(2,8),(3,26),(3,29),(5,13),(6,9),(9,16),(10,8),(12,27)],[(2,5),(12,24),(12,31)])
        ] {
            for (m,d) in closed { XCTAssertFalse(ExchangeCalendar.tradingDay(day(2027,m,d,currency),currency)) }
            for (m,d) in open { XCTAssertTrue(ExchangeCalendar.tradingDay(day(2027,m,d,currency),currency)) }
            XCTAssertFalse(ExchangeCalendar.supported(day(2028,1,4,currency),currency))
            XCTAssertNil(ExchangeCalendar.previous(day(2028,1,4,currency),currency))
            XCTAssertNil(ExchangeCalendar.latestClosed(day(2028,1,4,currency),currency))
        }
        let c=ExchangeCalendar.calendar(.hkd)
        for (m,d) in [(2,5),(12,24),(12,31)] {
            XCTAssertEqual(c.component(.hour,from:ExchangeCalendar.close(day(2027,m,d,.hkd),.hkd)),12)
            XCTAssertEqual(c.component(.minute,from:ExchangeCalendar.close(day(2027,m,d,.hkd),.hkd)),10)
        }
    }
    func testUS2027NewYearObservationAndEarlyCloses() {
        let c=ExchangeCalendar.calendar(.usd)
        let dec31=day(2027,12,31,.usd)
        XCTAssertTrue(ExchangeCalendar.tradingDay(dec31,.usd))
        XCTAssertNil(ExchangeCalendar.usHolidayName(dec31))
        XCTAssertEqual(ExchangeCalendar.usHolidayName(day(2027,6,18,.usd)),"六月节休市")
        XCTAssertEqual(ExchangeCalendar.usHolidayName(day(2027,12,24,.usd)),"圣诞节休市")
        XCTAssertEqual(c.component(.hour,from:ExchangeCalendar.close(day(2027,11,26,.usd),.usd)),13)
        XCTAssertEqual(c.component(.hour,from:ExchangeCalendar.close(day(2027,7,2,.usd),.usd)),16)
        XCTAssertTrue(ExchangeCalendar.supported(day(2028,1,4,.usd),.usd))
    }
    func testHeatmapClockDistinguishesHolidayAndWeekend() throws {
        let iso=ISO8601DateFormatter()
        for (stamp,expected) in [
            ("2027-01-01T17:00:00Z",SessionBadgeKind.closed),
            ("2027-01-01T23:59:00Z",.closed),
            ("2027-01-02T01:00:00Z",.weekend),
            ("2027-01-03T23:00:00Z",.weekend),
            ("2027-01-04T01:00:00Z",.night)
        ] {
            XCTAssertEqual(SessionBadgeKind.marketClock(now:try XCTUnwrap(iso.date(from:stamp))),expected,stamp)
        }
    }
}
