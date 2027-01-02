import XCTest
@testable import NativeLite

final class HoldingShareTypographyLayoutTests:XCTestCase {
    func testLedgerColumnsFitWithoutOverlappingAtBothAmountModes() {
        for amounts in [false,true] {
            let row=HoldingShareLayout.singleRow(amounts:amounts)
            XCTAssertLessThanOrEqual(60+row.nameWidth,row.weightX)
            XCTAssertLessThanOrEqual(row.weightX+row.barWidth,(row.amountRight.map {$0-75}) ?? (row.pillCenter-row.pillWidth/2))
            if let right=row.amountRight { XCTAssertLessThanOrEqual(right,row.pillCenter-row.pillWidth/2) }
            XCTAssertLessThanOrEqual(row.pillCenter+row.pillWidth/2,484)
        }
    }
}
