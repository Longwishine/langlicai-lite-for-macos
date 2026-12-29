import Foundation
import LedgerCore
import XCTest

final class BackupTests: XCTestCase {
    func testVerifiedArchiveAndCorruption() throws {
        let entry = Entry(kind: .deposit, date: Date(timeIntervalSince1970: 1000),
                          currency: .CNY, amount: 50, note: "备份")
        var backup = try LedgerBackup.encode([entry])
        XCTAssertEqual(try LedgerBackup.decode(backup).first?.id, entry.id)
        backup[backup.index(before: backup.endIndex)] ^= 1
        XCTAssertThrowsError(try LedgerBackup.decode(backup))
    }
}
