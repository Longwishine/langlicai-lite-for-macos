import XCTest
@testable import NativeLite

final class MarketIndexColumnsTests:XCTestCase {
    func testRowsPairWithinEachGroupInReadingOrder() {
        XCTAssertEqual(MarketIndexRows.starts(count:0,wide:true),[])
        XCTAssertEqual(MarketIndexRows.starts(count:1,wide:true),[0])
        XCTAssertEqual(MarketIndexRows.starts(count:5,wide:true),[0,2,4])
        XCTAssertEqual(MarketIndexRows.starts(count:4,wide:false),[0,1,2,3])
    }
    func testPanelEqualityTracksDisplayedIndexAndLayout() {
        let index=MarketIndex(id:"s_usINX",name:"S&P 500",region:"america",value:"5000",change:"1",status:"open")
        func panel(_ indices:[MarketIndex],wide:Bool) -> MarketIndexPanel {
            MarketIndexPanel(items:indices,grouped:true,wide:wide,fetched:nil,open:{_ in})
        }
        XCTAssertEqual(panel([index],wide:true),panel([index],wide:true))
        XCTAssertNotEqual(panel([index],wide:true),panel([index],wide:false))
        var changed=index
        changed.value="5001"
        XCTAssertNotEqual(panel([index],wide:true),panel([changed],wide:true))
        changed=index
        changed.fetchedAt=Date()
        XCTAssertNotEqual(panel([index],wide:true),panel([changed],wide:true))
    }
}
