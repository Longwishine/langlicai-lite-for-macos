import CryptoKit
import Foundation

public enum LedgerBackup {
    private static let magic = Data("LANGLICAI\u{0002}".utf8)
    private static let digestSize = 32
    public static let maximumBytes = LedgerCSV.maximumBytes + magic.count + digestSize

    public enum Failure: LocalizedError {
        case unsupported, corrupted, empty
        public var errorDescription: String? {
            switch self {
            case .unsupported: return "无法识别此备份格式。"
            case .corrupted: return "备份不完整或已损坏。"
            case .empty: return "暂无流水可备份。"
            }
        }
    }

    public static func encode(_ entries: [Entry]) throws -> Data {
        guard !entries.isEmpty else { throw Failure.empty }
        let csv = try LedgerCSV.encode(entries)
        let digest = Data(SHA256.hash(data: csv))
        var output = magic
        output.append(digest)
        output.append(csv)
        let recovered = try decode(output)
        guard try LedgerCSV.encode(recovered) == csv else { throw Failure.corrupted }
        return output
    }

    public static func decode(_ file: Data) throws -> [Entry] {
        guard file.starts(with: magic) else { throw Failure.unsupported }
        let offset = magic.count + digestSize
        guard file.count > offset, file.count <= maximumBytes else { throw Failure.corrupted }
        let checksum = file.dropFirst(magic.count).prefix(digestSize)
        let csv = file.dropFirst(offset)
        guard checksum.elementsEqual(SHA256.hash(data: csv)) else { throw Failure.corrupted }
        let entries = try LedgerCSV.decode(Data(csv))
        _ = try Ledger(entries: entries)
        return entries
    }
}
