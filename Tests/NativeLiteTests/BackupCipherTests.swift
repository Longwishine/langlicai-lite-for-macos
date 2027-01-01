import XCTest
@testable import NativeLite

final class BackupCipherTests:XCTestCase {
    private let password="测试备份密码-123456789"
    func testAuthenticatedChunksAndFailures() throws {
        let plain=Data((0..<150_000).map { UInt8($0%251) })
        let sealed=try BackupCipher.seal(plain,password:password)
        XCTAssertEqual(try BackupCipher.open(sealed,password:password),plain)
        XCTAssertThrowsError(try BackupCipher.open(sealed,password:"wrong password 123"))
        XCTAssertThrowsError(try BackupCipher.open(Data(sealed.dropLast()),password:password))
        XCTAssertThrowsError(try BackupCipher.open(sealed+Data([0]),password:password))
        var damaged=sealed
        damaged[damaged.count/2] ^= 1
        XCTAssertThrowsError(try BackupCipher.open(damaged,password:password))
        XCTAssertThrowsError(try BackupCipher.seal(plain,password:"short"))
    }
    func testEncryptedNativeSnapshot() throws {
        let entry=Entry(kind:.deposit,currency:.usd,amount:123,note:"private-fixture")
        let snapshot=NativeSnapshot(portfolio:SavedPortfolio(entries:[entry]))
        let bytes=try EncryptedNativeSnapshot.encode(snapshot,password:password)
        XCTAssertTrue(EncryptedNativeSnapshot.matches(bytes))
        XCTAssertNil(String(data:bytes,encoding:.utf8)?.range(of:"private-fixture"))
        XCTAssertEqual(try EncryptedNativeSnapshot.decode(bytes,password:password).portfolio.entries,[entry])
        XCTAssertThrowsError(try EncryptedNativeSnapshot.decode(bytes,password:"wrong password 123"))
    }
    @MainActor func testFullFileRestoresWatchlistAndPersists() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let store=PortfolioStore(directory:dir)
        let date=Date(timeIntervalSince1970:1_690_000_000)
        let portfolio=SavedPortfolio(entries:[Entry(kind:.deposit,currency:.usd,amount:123)],
            watchlist:["AAPL","HK00700"],
            watchRecords:["AAPL":WatchRecord(name:"苹果",addedAt:date,addedPrice:123,priceSource:"displayed_quote"),
                          "HK00700":WatchRecord(name:"腾讯",addedAt:date,addedPrice:nil,priceSource:nil)],
            regularOnlyWatchlist:["AAPL"])
        let bytes=try EncryptedNativeSnapshot.encode(NativeSnapshot(portfolio:portfolio),password:password)
        try store.restoreSnapshot(EncryptedNativeSnapshot.decode(bytes,password:password))
        let reopened=PortfolioStore(directory:dir)
        XCTAssertEqual(reopened.data.watchlist,["AAPL","HK00700"])
        XCTAssertEqual(reopened.data.watchRecords?["AAPL"]?.addedPrice,123)
        XCTAssertEqual(reopened.data.watchRecords?["AAPL"]?.addedAt,date)
        XCTAssertEqual(reopened.data.watchRecords?["AAPL"]?.priceSource,"displayed_quote")
        XCTAssertEqual(reopened.data.regularOnlyWatchlist,["AAPL"])
        XCTAssertEqual(reopened.data.entries,portfolio.entries)
        XCTAssertEqual(reopened.localRecoveryItems.first?.scope,.full)
    }
    func testHoldingsPeriodIsValidInFullBackup() {
        var settings=NativeSettings.capture()
        settings.mapPeriod="开仓至今"
        settings.mapScope="持仓"
        XCTAssertTrue(settings.valid)
    }
    func testJavaInterop() throws {
        guard let path=ProcessInfo.processInfo.environment["LL_CRYPTO_INTEROP_DIR"] else {
            throw XCTSkip("运行 scripts/test-backup-crypto.sh 验证 Java 互通")
        }
        let dir=URL(fileURLWithPath:path,isDirectory:true)
        let plain=Data((0..<150_000).map { UInt8($0%251) })
        XCTAssertEqual(try BackupCipher.open(Data(contentsOf:dir.appendingPathComponent("java.llcloud")),password:password),plain)
        try BackupCipher.seal(plain,password:password).write(to:dir.appendingPathComponent("swift.llcloud"))
    }
}
