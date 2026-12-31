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
