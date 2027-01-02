import XCTest
@testable import NativeLite

final class MarketCalendarParityTests:XCTestCase {
    func testAndroidDailyCalendar() throws {
        guard let path=ProcessInfo.processInfo.environment["NATIVE_LITE_MARKET_CALENDAR_ORACLE"] else {
            throw XCTSkip("Run scripts/test-market-calendar-parity.sh with the Android calendar")
        }
        let lines=try String(contentsOfFile:path,encoding:.utf8).split(separator:"\n")
        XCTAssertEqual(lines.count,1096*3)
        var checked=0
        for line in lines {
            let fields=line.split(separator:"|").map(String.init)
            guard fields.count==7 else { XCTFail("Invalid oracle row: \(line)"); continue }
            let parts=fields[0].split(separator:"-").compactMap {Int($0)}
            let currency:Currency
            switch fields[1] {
            case "USD": currency = .usd
            case "CNY": currency = .cny
            case "HKD": currency = .hkd
            default: XCTFail("Invalid currency: \(line)"); continue
            }
            let cal=ExchangeCalendar.calendar(currency)
            guard parts.count==3, let date=cal.date(from:DateComponents(year:parts[0],month:parts[1],day:parts[2],hour:12)) else {
                XCTFail("Invalid date: \(line)"); continue
            }
            let supported=fields[2]=="true"
            XCTAssertEqual(ExchangeCalendar.supported(date,currency),supported,String(line))
            if currency == .usd {
                XCTAssertEqual(ExchangeCalendar.usHolidayName(date) ?? "-",fields[6],String(line))
            }
            if !supported {
                // Unsupported mainland/HK years must not be presented as open.
                XCTAssertFalse(ExchangeCalendar.tradingDay(date,currency),String(line))
                checked+=1
                continue
            }
            XCTAssertEqual(ExchangeCalendar.tradingDay(date,currency),fields[3]=="true",String(line))
            let close=ExchangeCalendar.close(date,currency)
            let minute=cal.component(.hour,from:close)*60+cal.component(.minute,from:close)
            XCTAssertEqual(minute,Int(fields[4]),String(line))
            let previous=ExchangeCalendar.previous(date,currency).map {ExchangeCalendar.dayKey($0,currency)} ?? "unsupported"
            XCTAssertEqual(previous,fields[5],String(line))
            checked+=1
        }
        XCTAssertEqual(checked,lines.count)
    }
}
