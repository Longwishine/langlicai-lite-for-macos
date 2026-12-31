import XCTest
@testable import NativeLite

final class LocalRecoveryTests:XCTestCase {
    func testRepositoryIntegrityAndScope() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let repo=LocalRecoveryRepository(directory:root)
        let entry=Entry(kind:.deposit,currency:.cny,amount:123)
        let file=try repo.save(NativeSnapshot(portfolio:SavedPortfolio(entries:[entry])),scope:.ledger)
        XCTAssertEqual(repo.list().count,1)
        XCTAssertEqual(repo.list().first?.scope,.ledger)
        XCTAssertEqual(try repo.read(file).snapshot.portfolio.entries,[entry])
        let attributes=try FileManager.default.attributesOfItem(atPath:file.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue,0o600)
        var damaged=try Data(contentsOf:file)
        damaged[damaged.count-1] ^= 1
        try damaged.write(to:file)
        XCTAssertThrowsError(try repo.read(file))
    }
    @MainActor func testReplacementSavesRollbackAndRejectsInvalidLedger() async throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let store=PortfolioStore(directory:root)
        let entry=Entry(kind:.deposit,currency:.cny,amount:123)
        try store.add(entry)
        let invalid=Entry(kind:.sell,currency:.usd,symbol:"AAPL",amount:10,shares:1,price:10)
        XCTAssertThrowsError(try store.replaceEntries([invalid],merge:false))
        XCTAssertTrue(store.localRecoveryItems.isEmpty)
        try store.replaceEntries([],merge:false)
        let item=try XCTUnwrap(store.localRecoveryItems.first)
        let payload=try store.readRecovery(item)
        XCTAssertEqual(payload.scope,.ledger)
        XCTAssertEqual(payload.snapshot.portfolio.entries,[entry])
        try store.restoreRecovery(payload)
        XCTAssertEqual(store.data.entries,[entry])
    }
}

extension LocalRecoveryTests {
    @MainActor func testFullRestoreCreatesFullRollback() async throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let store=PortfolioStore(directory:root)
        let original=Entry(kind:.deposit,currency:.usd,amount:100)
        try store.add(original)
        let replacement=Entry(kind:.deposit,currency:.cny,amount:200)
        try store.restoreSnapshot(NativeSnapshot(portfolio:SavedPortfolio(entries:[replacement])))
        let item=try XCTUnwrap(store.localRecoveryItems.first)
        XCTAssertEqual(item.scope,.full)
        XCTAssertEqual(try store.readRecovery(item).snapshot.portfolio.entries,[original])
        XCTAssertEqual(store.data.entries,[replacement])
    }
}
