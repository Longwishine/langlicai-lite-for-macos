import XCTest
@testable import NativeLite

final class ExtendedSnapshotTests:XCTestCase {
    private func ny(_ value:String) -> Date {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX")
        f.timeZone=TimeZone(identifier:"America/New_York")
        f.dateFormat="yyyy-MM-dd HH:mm"
        return f.date(from:value)!
    }
    func testEastmoneySnapshotsKeepObservationSeparateFromTradeTime() throws {
        for (time,close,phase,section,field) in [
            ("2026-12-30 08:00","2026-12-29 16:00",ExchangeCalendar.Phase.pre,5,"f482"),
            ("2026-12-30 17:00","2026-12-30 16:00",.post,0,"f486"),
            ("2026-12-30 21:00","2026-12-30 16:00",.night,2,"f826")
        ] {
            let now=ny(time), regular=Quote(symbol:"QQQ",name:"QQQ",price:120,previousClose:119,
                sourceTime:ny(close),fetchedAt:now)
            var row:[String:Any]=["f57":"QQQ","f107":105,"f59":2,"f833":section,
                "f86":Int(ny(close).timeIntervalSince1970),field:12345]
            func data() throws -> Data { try JSONSerialization.data(withJSONObject:["rc":0,"data":row]) }
            let mark=try XCTUnwrap(MarketService.eastmoneySnapshot(data:try data(),symbol:"QQQ",market:105,regular:regular,now:now))
            XCTAssertTrue(mark.snapshot)
            XCTAssertEqual(mark.phase,phase)
            XCTAssertEqual(mark.quote.price,Decimal(string:"123.45"))
            XCTAssertEqual(mark.quote.sourceTime,.distantPast)
            XCTAssertEqual(mark.quote.fetchedAt,now)
            row["f57"]="SPY"
            XCTAssertNil(MarketService.eastmoneySnapshot(data:try data(),symbol:"QQQ",market:105,regular:regular,now:now))
            row["f57"]="QQQ"; row["f107"]=106
            XCTAssertNil(MarketService.eastmoneySnapshot(data:try data(),symbol:"QQQ",market:105,regular:regular,now:now))
        }
    }
    func testCurrentMarksCannotCrossSessionOrTradingDay() {
        let now=ny("2026-12-30 21:00"), close=ny("2026-12-30 16:00")
        var quote=Quote(symbol:"QQQ",name:"QQQ",price:120,previousClose:119,
                        sourceTime:ny("2026-12-30 20:45"),fetchedAt:now)
        var mark=ExtendedMark(quote:quote,phase:.night,start:close,source:"BOATS")
        XCTAssertTrue(mark.isCurrent(at:now))
        XCTAssertFalse(mark.isCurrent(at:ny("2026-12-31 21:00")))
        XCTAssertFalse(mark.isCurrent(at:ny("2026-12-31 08:00")))
        quote.sourceTime = .distantPast
        mark.quote=quote; mark.snapshot=true
        XCTAssertTrue(mark.isCurrent(at:now))
        XCTAssertFalse(mark.isCurrent(at:now.addingTimeInterval(-1)))
        XCTAssertFalse(mark.isCurrent(at:ny("2026-12-31 21:00")))
    }
    func testInheritedValuationDoesNotClaimAnActiveNightSession() {
        let now=ny("2026-12-30 21:00")
        let q=Quote(symbol:"QQQ",name:"QQQ",price:120,previousClose:119,sourceTime:now,fetchedAt:now)
        let live=ExtendedMark(quote:q,phase:.night,start:ny("2026-12-30 16:00"),source:"BOATS")
        XCTAssertEqual(SessionBadgeKind.selectedMark(live),.night)
        var inherited=live
        inherited.source += " · 继承估值"
        XCTAssertNil(SessionBadgeKind.selectedMark(inherited))
    }
}
