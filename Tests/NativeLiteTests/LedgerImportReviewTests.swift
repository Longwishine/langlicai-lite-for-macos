import XCTest
@testable import NativeLite

final class LedgerImportReviewTests:XCTestCase {
    func testMergeSkipsMatchingAndRejectsConflicts() throws {
        let existing=Entry(kind:.deposit,currency:.usd,amount:100)
        let addition=Entry(kind:.deposit,currency:.cny,amount:200)
        var same=existing
        same.date=existing.date.addingTimeInterval(0.0004)
        let plan=try LedgerMergePlan.make(existing:[existing],incoming:[same,addition])
        XCTAssertEqual(plan.skipped,1)
        XCTAssertEqual(plan.additions,[addition])
        var conflict=existing
        conflict.amount=101
        XCTAssertThrowsError(try LedgerMergePlan.make(existing:[existing],incoming:[conflict]))
        XCTAssertThrowsError(try LedgerMergePlan.make(existing:[existing],incoming:[addition,addition]))
        XCTAssertThrowsError(try LedgerMergePlan.make(existing:[existing,existing],incoming:[addition]))
        XCTAssertThrowsError(try LedgerMergePlan.make(existing:[],incoming:[]))
    }
    func testMergeReplaysCombinedLedger() throws {
        let buy=Entry(kind:.buy,currency:.usd,symbol:"AAPL",amount:100,shares:1,price:100)
        let sell=Entry(kind:.sell,currency:.usd,symbol:"AAPL",amount:120,shares:1,price:120)
        XCTAssertEqual(try LedgerMergePlan.make(existing:[buy],incoming:[sell]).additions,[sell])
        XCTAssertThrowsError(try LedgerMergePlan.make(existing:[],incoming:[sell]))
    }
}
