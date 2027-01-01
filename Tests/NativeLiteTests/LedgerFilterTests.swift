import XCTest
@testable import NativeLite

final class LedgerFilterTests: XCTestCase {
    func testAndroidFilterOrderAndKinds() {
        XCTAssertEqual(LedgerFilter.allCases.map(\.rawValue),["全部","买入","卖出","出入金"])
        let kinds:[EntryKind] = [.buy,.sell,.deposit,.withdrawal]
        XCTAssertEqual(kinds.map(LedgerFilter.all.includes),[true,true,true,true])
        XCTAssertEqual(kinds.map(LedgerFilter.buy.includes),[true,false,false,false])
        XCTAssertEqual(kinds.map(LedgerFilter.sell.includes),[false,true,false,false])
        XCTAssertEqual(kinds.map(LedgerFilter.cash.includes),[false,false,true,true])
    }
}
