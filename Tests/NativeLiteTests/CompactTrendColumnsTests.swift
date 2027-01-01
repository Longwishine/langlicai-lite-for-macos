import XCTest
@testable import NativeLite

final class CompactTrendColumnsTests:XCTestCase {
    func testNamesAreCappedAndTrendReceivesRemainingWidth() {
        for trailing:CGFloat in [64,76] {
            for width:CGFloat in [220,280,320,420,600,900,1400] {
                let w=CompactTrendColumns.widths(width,trailing:trailing)
                XCTAssertLessThanOrEqual(w.name,CompactTrendColumns.nameLimit)
                XCTAssertGreaterThanOrEqual(w.trend,0)
                XCTAssertGreaterThanOrEqual(w.quote,0)
                XCTAssertEqual(w.name+w.trend+w.quote+2*min(8,width/4),width,accuracy:0.001)
                if width>=420 { XCTAssertGreaterThanOrEqual(w.trend,CompactTrendColumns.minimumTrend) }
            }
            let medium=CompactTrendColumns.widths(600,trailing:trailing)
            let wide=CompactTrendColumns.widths(1000,trailing:trailing)
            XCTAssertEqual(medium.name,wide.name)
            XCTAssertEqual(wide.trend-medium.trend,400,accuracy:0.001)
        }
    }
}
