import XCTest
@testable import NativeLite

final class DataHomeLayoutTests:XCTestCase {
    func testDataHomeUsesTwoColumnsAtContentThreshold() {
        XCTAssertFalse(LiteContentLayout.isSplit(LiteContentLayout.contentWidth(981,page:.data)))
        XCTAssertTrue(LiteContentLayout.isSplit(LiteContentLayout.contentWidth(982,page:.data)))
        XCTAssertFalse(LiteContentLayout.isSplit(LiteContentLayout.contentWidth(341,page:.data)))
    }

    func testColumnsPreserveEveryGroupInReadingOrder() {
        let columns=DataHomeGroup.primary+DataHomeGroup.secondary
        XCTAssertEqual(Set(columns),Set(DataHomeGroup.allCases))
        XCTAssertEqual(DataHomeGroup.primary,[.shortcuts,.realized,.management])
        XCTAssertEqual(DataHomeGroup.secondary,[.quotes,.stockPool,.appearance])
        XCTAssertEqual(Set(columns).count,DataHomeGroup.allCases.count)
    }
}
