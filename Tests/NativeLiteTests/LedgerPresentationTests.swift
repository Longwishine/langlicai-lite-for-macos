import XCTest
@testable import NativeLite

final class LedgerPresentationTests:XCTestCase {
    func testStandardDialogMatchesAndroidWidthAndRadius() {
        XCTAssertEqual(EntryPanelMetrics.maxWidth,502.5,accuracy:0.001)
        XCTAssertEqual(EntryPanelMetrics.radius,24.375,accuracy:0.001)
    }
    func testEntriesFollowAndroidReverseInsertionOrderIncludingVoided() {
        let entries=[
            Entry(kind:.deposit,currency:.usd,date:Date(timeIntervalSince1970:300),amount:100),
            Entry(kind:.buy,currency:.usd,date:Date(timeIntervalSince1970:200),amount:10),
            Entry(kind:.withdrawal,currency:.usd,date:Date(timeIntervalSince1970:100),amount:5,voided:true)
        ]
        XCTAssertEqual(LedgerPresentation.entries(entries,filter:.all).map(\.id),entries.reversed().map(\.id))
        XCTAssertEqual(LedgerPresentation.entries(entries,filter:.cash).map(\.id),[entries[2].id,entries[0].id])
        XCTAssertEqual(LedgerPresentation.entries(entries,filter:.buy).map(\.id),[entries[1].id])
        XCTAssertTrue(LedgerPresentation.entries(entries,filter:.sell).isEmpty)
    }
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
