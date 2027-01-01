import XCTest
@testable import NativeLite

/// Opt-in local QA. The input path and its contents never enter the repository.
final class ExternalLedgerQATests:XCTestCase {
    @MainActor func testLocalCSVImportReplayAndPersistence() throws {
        guard let path=ProcessInfo.processInfo.environment["NATIVE_LITE_QA_CSV"] else {
            throw XCTSkip("Set NATIVE_LITE_QA_CSV to a local export")
        }
        let entries=try LedgerCSV.decode(Data(contentsOf:URL(fileURLWithPath:path)))
        let expected=try LedgerState.replay(entries)
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store=PortfolioStore(directory:folder)
        try store.replaceEntries(entries,merge:false)
        try store.replaceEntries(entries,merge:true)
        let reopened=PortfolioStore(directory:folder)
        XCTAssertEqual(reopened.data.entries,entries)
        XCTAssertEqual(reopened.state.cash,expected.cash)
        XCTAssertEqual(reopened.state.holdings.count,expected.holdings.count)
        XCTAssertEqual(reopened.state.sales.count,expected.sales.count)
        let roundTrip=try LedgerCSV.decode(LedgerCSV.encode(reopened.data.entries))
        XCTAssertEqual(roundTrip.map(\.id),entries.map(\.id))
        print("LOCAL_LEDGER_QA entries=\(entries.count) holdings=\(expected.holdings.count) sales=\(expected.sales.count)")
    }
}
