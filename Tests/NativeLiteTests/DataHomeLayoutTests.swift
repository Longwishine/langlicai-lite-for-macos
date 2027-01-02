import XCTest
@testable import NativeLite

final class DataHomeLayoutTests:XCTestCase {
    func testHomeGroupsFollowAndroidVerticalReadingOrder() {
        XCTAssertEqual(DataHomeGroup.allCases,[.shortcuts,.realized,.quotes,.stockPool,.appearance,.management])
        XCTAssertEqual(Set(DataHomeGroup.allCases).count,6)
    }
    func testWideDataPageRetainsAndroidReadingWidth() {
        XCTAssertEqual(DataPageLayout.maximumWidth,675,accuracy:0.001)
    }
}
