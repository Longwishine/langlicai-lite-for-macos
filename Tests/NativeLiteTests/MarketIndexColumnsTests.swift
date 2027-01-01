import XCTest
@testable import NativeLite

final class MarketIndexColumnsTests:XCTestCase {
    func testSplitBalancesWithoutReorderingSections() {
        XCTAssertEqual(MarketIndexColumns.split(weights:[]),0)
        XCTAssertEqual(MarketIndexColumns.split(weights:[8]),1)
        XCTAssertEqual(MarketIndexColumns.split(weights:[5,7,4,6]),2)
        XCTAssertEqual(MarketIndexColumns.split(weights:[12,2,2]),1)
        XCTAssertEqual(MarketIndexColumns.split(weights:[2,2,12]),2)
    }
    func testPanelEqualityTracksDisplayedIndexAndLayout() {
        let index=MarketIndex(id:"s_usINX",name:"S&P 500",region:"america",value:"5000",change:"1",status:"open")
        func panel(_ indices:[MarketIndex],split:Bool) -> MarketIndexPanel {
            MarketIndexPanel(items:indices,grouped:true,wide:true,split:split,fetched:nil,open:{_ in})
        }
        XCTAssertEqual(panel([index],split:true),panel([index],split:true))
        XCTAssertNotEqual(panel([index],split:true),panel([index],split:false))
        var changed=index
        changed.value="5001"
        XCTAssertNotEqual(panel([index],split:true),panel([changed],split:true))
        changed=index
        changed.fetchedAt=Date()
        XCTAssertNotEqual(panel([index],split:true),panel([changed],split:true))
    }
}
