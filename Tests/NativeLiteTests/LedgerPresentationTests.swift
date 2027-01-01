import XCTest
@testable import NativeLite

final class LedgerPresentationTests:XCTestCase {
    func testLedgerTotalsKeepEightDecimalPlacesWithoutGrouping() throws {
        let cases=[("1234567.12000000","1234567.12"),("0.000000005","0.00000001"),
                   ("100","100"),("0.123456784","0.12345678")]
        for _ in 0..<3 {
            for (input,expected) in cases {
                XCTAssertEqual(EntryInput.displayTotal(try XCTUnwrap(Decimal(string:input))),expected)
            }
        }
    }
    func testLocalTimestampUsesAndroidFormat() throws {
        let date=try XCTUnwrap(Calendar.current.date(from:DateComponents(year:2026,month:1,day:2,hour:3,minute:4)))
        XCTAssertEqual(LedgerPresentation.timestamp(date),"01-02 03:04")
    }
}
