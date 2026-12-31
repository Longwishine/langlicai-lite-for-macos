import XCTest
@testable import NativeLite

final class EntryInputTests:XCTestCase {
    func testTotalFormatting() {
        XCTAssertEqual(EntryInput.displayTotal(Decimal(string:"308.625")!),"308.625")
        XCTAssertEqual(EntryInput.displayTotal(Decimal(string:"0.123456789")!),"0.12345679")
    }
    func testPositiveDecimal() {
        XCTAssertEqual(EntryInput.positiveDecimal(" 12.50 "),Decimal(string:"12.50"))
        XCTAssertEqual(EntryInput.positiveDecimal("100"),100)
        XCTAssertNotNil(EntryInput.positiveDecimal("0.000000000000000000000001"))
        for invalid in ["","0","-1","1e3","12x5","1,000","1.2.3","0.0000000000000000000000001",String(repeating:"9",count:33)] {
            XCTAssertNil(EntryInput.positiveDecimal(invalid),invalid)
        }
    }
}
