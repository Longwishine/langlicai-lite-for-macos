import CommonCrypto
import CryptoKit
import Foundation

public enum LegacyBackup {
    private static let magic = Data("LANGLICAI\u{0001}".utf8)
    private static let headerSize = magic.count + 16 + 8
    private static let chunkLimit = 64 * 1024
    private static let recordLimit = 920
    public static let maximumBytes = LedgerCSV.maximumBytes + headerSize + recordLimit * 20

    public enum Failure: LocalizedError {
        case passwordLength, malformed, authentication
        public var errorDescription: String? {
            switch self {
            case .passwordLength: return "请输入原备份密码，长度须为 12 至 256 个字符。"
            case .malformed: return "旧版备份格式无效或文件不完整。"
            case .authentication: return "备份密码不正确，或文件已损坏。"
            }
        }
    }

    public static func recognizes(_ data: Data) -> Bool { data.starts(with: magic) }

    public static func decode(_ file: Data, password: String) throws -> [Entry] {
        guard (12...256).contains(password.utf16.count) else { throw Failure.passwordLength }
        guard recognizes(file), file.count > headerSize, file.count <= maximumBytes else { throw Failure.malformed }
        let header = Data(file.prefix(headerSize))
        let salt = Data(header.dropFirst(magic.count).prefix(16))
        let prefix = Data(header.suffix(8))
        let key = try derive(password, salt: salt)
        var offset = headerSize
        var recovered = Data()
        defer { recovered.resetBytes(in: 0..<recovered.count) }
        for index in 0..<recordLimit {
            guard file.count - offset >= 20 else { throw Failure.malformed }
            let sizeBytes = file[offset..<(offset + 4)]
            let size = sizeBytes.reduce(0) { ($0 << 8) | Int($1) }
            offset += 4
            guard size <= chunkLimit, file.count - offset >= size + 16,
                  recovered.count + size <= LedgerCSV.maximumBytes else { throw Failure.malformed }
            let nonceSuffix = withUnsafeBytes(of: UInt32(index).bigEndian) { Data($0) }
            let nonce = try AES.GCM.Nonce(data: prefix + nonceSuffix)
            let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: file[offset..<(offset + size)],
                                           tag: file[(offset + size)..<(offset + size + 16)])
            let plain: Data
            do { plain = try AES.GCM.open(box, using: key, authenticating: header + nonceSuffix + Data(sizeBytes)) }
            catch { throw Failure.authentication }
            offset += size + 16
            if size == 0 {
                guard offset == file.count else { throw Failure.malformed }
                let entries = try LedgerCSV.decode(recovered)
                _ = try Ledger(entries: entries)
                return entries
            }
            recovered.append(plain)
        }
        throw Failure.malformed
    }

    private static func derive(_ password: String, salt: Data) throws -> SymmetricKey {
        var passwordBytes = Array(password.utf8)
        defer { passwordBytes.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) } }
        var derived = Data(count: 32)
        defer { derived.resetBytes(in: 0..<derived.count) }
        let status = passwordBytes.withUnsafeBytes { secret in
            salt.withUnsafeBytes { saltBytes in
                derived.withUnsafeMutableBytes { key in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), secret.bindMemory(to: CChar.self).baseAddress, secret.count,
                                          saltBytes.bindMemory(to: UInt8.self).baseAddress, saltBytes.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000,
                                          key.bindMemory(to: UInt8.self).baseAddress, key.count)
                }
            }
        }
        guard status == kCCSuccess else { throw Failure.authentication }
        return SymmetricKey(data: derived)
    }
}
