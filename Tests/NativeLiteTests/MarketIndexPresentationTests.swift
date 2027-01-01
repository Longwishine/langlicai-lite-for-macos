import XCTest
@testable import NativeLite

final class MarketIndexPresentationTests:XCTestCase {
    func testGroupsAndFormatting() {
        let us=MarketIndex(id:"s_usINX",name:"标普500",region:"america",value:"6000",change:"1.25",status:"open")
        let hk=MarketIndex(id:"hkHSI",name:"恒生指数",region:"asia",value:"22000",change:"-0.5",status:"close")
        XCTAssertEqual(IndexPresentation.group(us),"美国")
        XCTAssertEqual(IndexPresentation.group(hk),"中国")
        XCTAssertEqual(IndexPresentation.flag(hk.id),"HK")
        XCTAssertEqual(IndexPresentation.change(us.change),"+1.25%")
        XCTAssertEqual(IndexPresentation.change(hk.change),"-0.50%")
    }
    func testFreshness() {
        let now=Date()
        XCTAssertEqual(IndexPresentation.status("open",fetched:now,now:now),"交易中")
        XCTAssertEqual(IndexPresentation.status("open",fetched:now.addingTimeInterval(-121),now:now),"缓存行情")
        XCTAssertEqual(IndexPresentation.status("open",fetched:nil,now:now),"缓存行情")
    }
    func testLiveMarkerRequiresFreshOpenStatus() {
        let now=Date()
        XCTAssertTrue(IndexPresentation.live(" OPEN ",fetched:now,now:now))
        XCTAssertTrue(IndexPresentation.live("open",fetched:now.addingTimeInterval(-120),now:now))
        XCTAssertFalse(IndexPresentation.live("open",fetched:now.addingTimeInterval(-121),now:now))
        XCTAssertFalse(IndexPresentation.live("open",fetched:now.addingTimeInterval(1),now:now))
        XCTAssertFalse(IndexPresentation.live("open-delayed",fetched:now,now:now))
        XCTAssertFalse(IndexPresentation.live("break",fetched:now,now:now))
        XCTAssertFalse(IndexPresentation.live("open",fetched:nil,now:now))
        XCTAssertEqual(IndexPresentation.status(" OPEN ",fetched:now,now:now),"交易中")
    }
}
