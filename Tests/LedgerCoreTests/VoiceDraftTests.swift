import LedgerCore
import XCTest

final class VoiceDraftTests: XCTestCase {
    func testRecognizedTextGeneratesReviewableDraft() throws {
        let entry = try VoiceDraft.parse("买入 AAPL 10 股 每股 15.3 美元")
        XCTAssertEqual(entry.kind, .buy)
        XCTAssertEqual(entry.amount, 153)
        XCTAssertEqual(entry.symbol, "AAPL")
        XCTAssertThrowsError(try VoiceDraft.parse("买入 AAPL 10 股 每股 15 人民币"))
        XCTAssertThrowsError(try VoiceDraft.parse("买入 AAPL"))
    }
}
