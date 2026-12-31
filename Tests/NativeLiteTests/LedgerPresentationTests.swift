import XCTest
@testable import NativeLite

final class LedgerPresentationTests:XCTestCase {
    func testLocalTimestampUsesAndroidFormat() throws {
        let date=try XCTUnwrap(Calendar.current.date(from:DateComponents(year:2026,month:1,day:2,hour:3,minute:4)))
        XCTAssertEqual(LedgerPresentation.timestamp(date),"01-02 03:04")
    }
}
