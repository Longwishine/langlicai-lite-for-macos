import XCTest
@testable import NativeLite

final class DockNavigationLayoutTests:XCTestCase {
    func testLensFollowsSelectedSlotAtEveryWindowWidth() {
        for width:CGFloat in [320,341,560,720] {
            let slot=DockNavigationLayout.slot(width:width,count:LitePage.allCases.count)
            for page in LitePage.allCases {
                let x=DockNavigationLayout.center(index:page.rawValue,width:width,count:LitePage.allCases.count)
                XCTAssertEqual(x,4+slot*(CGFloat(page.rawValue)+0.5),accuracy:0.001)
                XCTAssertGreaterThan(x,0)
                XCTAssertLessThan(x,width)
            }
            XCTAssertLessThanOrEqual(DockNavigationLayout.lensWidth(slot:slot),slot)
        }
    }
    func testSmallWidthsRemainFinite() {
        XCTAssertEqual(DockNavigationLayout.slot(width:0,count:0),1)
        XCTAssertEqual(DockNavigationLayout.lensWidth(slot:1),20)
    }
}
