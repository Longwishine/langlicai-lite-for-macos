import XCTest
@testable import NativeLite

final class DataHomeLayoutTests:XCTestCase {
    func testHomeGroupsFollowAndroidVerticalReadingOrder() {
        XCTAssertEqual(DataHomeGroup.allCases,[.shortcuts,.realized,.quotes,.stockPool,.appearance,.management])
        XCTAssertEqual(Set(DataHomeGroup.allCases).count,6)
    }
    func testWideColumnsContainEveryGroupExactlyOnce() {
        XCTAssertEqual(DataHomeGroup.primary,[.shortcuts,.realized,.management])
        XCTAssertEqual(DataHomeGroup.secondary,[.quotes,.stockPool,.appearance])
        let groups=DataHomeGroup.primary+DataHomeGroup.secondary
        XCTAssertEqual(groups.count,DataHomeGroup.allCases.count)
        XCTAssertEqual(Set(groups),Set(DataHomeGroup.allCases))
    }
}
