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

extension BackupTests {
    func testLegacyCompatibilityAndAuthentication() throws {
        // Synthetic CSV sealed independently using the Android v1 wire format.
        let fixture = "TEFOR0xJQ0FJAQABAgMEBQYHCAkKCwwNDg8QERITFBUWFwAAAS+BMnqUKyJMfLFU+hx+bSYkIYNfu6S7OGIuNnmdgEsSY6RoGE5tCbTP1f/tGq/LCzssop+qOqAerJkRbeB4vjmL5MQbhq47JVKdZ6S/WOInHQIHz50iwLKuwrt8jJu8H2ZVDb2j5uwnPrveD/jekGS4RTUW3fn5phsRiAgdmGhubNPEwdWWQ5D99i9o8VougnESZgBBqDt8oST6ELNubT8q8/cQndXDVN4k6MmYmhkatZDYo24w+q/y96FE0604W4r1A0iPAWL/F6tars8ZFrlTdShSjDr1PgVq/tfBNL/vjO+Dqh6Di70tXTzL4g9ZkwjqdxaBjI1J/xmW6CrpXvTppxg+qcjvaOuF4+PTMIos0fTi7i/tm50yFmfL7+AIxROyAvlWlydQcWXzrpageZ9EIfUJ5gfIds7jwId0q3WNAAAAANs50yGvJa9SvmU59RjA0lQ="
        let data = try XCTUnwrap(Data(base64Encoded: fixture))
        let entries = try LegacyBackup.decode(data, password: "Synthetic test passphrase")
        XCTAssertEqual(entries.first?.amount, 50)
        XCTAssertEqual(entries.first?.note, "测试")
        XCTAssertThrowsError(try LegacyBackup.decode(data.dropLast(), password: "Synthetic test passphrase"))
    }
}
