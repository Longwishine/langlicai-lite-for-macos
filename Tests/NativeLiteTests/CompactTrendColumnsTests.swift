import XCTest
@testable import NativeLite

final class CompactTrendColumnsTests:XCTestCase {
    func testWeightedColumnsCapNamesAndShareWidth() {
        for width:CGFloat in [220,280,320,420,600,900,1400] {
            let w=CompactTrendColumns.widths(width)
            XCTAssertLessThanOrEqual(w.name,CompactTrendColumns.nameLimit)
            XCTAssertGreaterThanOrEqual(w.trend,0)
            XCTAssertGreaterThanOrEqual(w.quote,0)
            XCTAssertEqual(w.name+w.trend+w.quote+2*min(8,width/4),width,accuracy:0.001)
        }
        let narrow=CompactTrendColumns.widths(280)
        XCTAssertEqual(narrow.name/narrow.trend,1.38/0.92,accuracy:0.001)
        XCTAssertEqual(narrow.quote/narrow.trend,0.95/0.92,accuracy:0.001)
        let medium=CompactTrendColumns.widths(600), wide=CompactTrendColumns.widths(1000)
        XCTAssertEqual(medium.name,wide.name)
        XCTAssertGreaterThan(wide.trend,medium.trend)
        XCTAssertGreaterThan(wide.quote,medium.quote)
    }
}
