import Foundation
import CryptoKit
import CommonCrypto
import Security

enum BackupCipherError:LocalizedError {
    case password, damaged, crypto
    var errorDescription:String? {
        switch self {
        case .password: return "备份密码须为 12 至 256 个字符。"
        case .damaged: return "密码不正确，或备份文件已损坏。"
        case .crypto: return "备份加密操作失败。"
        }
    }
}

/// The authenticated, chunked LANGLICAI v1 format used by Android's BackupEncryption.
enum BackupCipher {
    static let magic=Data("LANGLICAI\u{1}".utf8)
    private static let chunkSize=64*1024
    private static let maxRecords=920
    private static let headerSize=magic.count+16+8
    private static func random(_ count:Int) throws -> Data {
        var bytes=[UInt8](repeating:0,count:count)
        guard SecRandomCopyBytes(kSecRandomDefault,count,&bytes)==errSecSuccess else { throw BackupCipherError.crypto }
        return Data(bytes)
    }
    private static func key(_ password:String,header:Data) throws -> SymmetricKey {
        guard (12...256).contains(password.utf16.count) else { throw BackupCipherError.password }
        var secret=Array(password.utf8)
        var derived=[UInt8](repeating:0,count:32)
        defer {
            for i in secret.indices { secret[i]=0 }
            for i in derived.indices { derived[i]=0 }
        }
        let salt=Array(header[magic.count..<magic.count+16])
        let result=secret.withUnsafeBytes { pass in
            salt.withUnsafeBytes { saltBytes in
                derived.withUnsafeMutableBytes { out in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),pass.baseAddress?.assumingMemoryBound(to:CChar.self),pass.count,
                        saltBytes.baseAddress?.assumingMemoryBound(to:UInt8.self),saltBytes.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),600_000,
                        out.baseAddress?.assumingMemoryBound(to:UInt8.self),out.count)
                }
            }
        }
        guard result==kCCSuccess else { throw BackupCipherError.crypto }
        return SymmetricKey(data:derived)
    }
    private static func integer(_ value:Int) -> Data {
        var n=UInt32(value).bigEndian
        return withUnsafeBytes(of:&n) { Data($0) }
    }
    private static func parameters(_ header:Data,index:Int,length:Int) throws -> (AES.GCM.Nonce,Data) {
        let nonce=try AES.GCM.Nonce(data:header.suffix(8)+integer(index))
        return (nonce,header+integer(index)+integer(length))
    }
    static func seal(_ plaintext:Data,password:String) throws -> Data {
        guard plaintext.count<=(maxRecords-1)*chunkSize else { throw BackupCipherError.damaged }
        let header=try magic+random(24)
        let key=try key(password,header:header)
        var output=header, index=0, offset=0
        func record(_ part:Data) throws {
            guard index<maxRecords else { throw BackupCipherError.damaged }
            let (nonce,aad)=try parameters(header,index:index,length:part.count)
            let box=try AES.GCM.seal(part,using:key,nonce:nonce,authenticating:aad)
            output.append(integer(part.count)); output.append(box.ciphertext); output.append(box.tag)
            index += 1
        }
        while offset<plaintext.count {
            let end=min(offset+chunkSize,plaintext.count)
            try record(plaintext.subdata(in:offset..<end)); offset=end
        }
        try record(Data())
        return output
    }
    static func open(_ data:Data,password:String) throws -> Data {
        guard data.count>=headerSize+20, data.count<=headerSize+maxRecords*(chunkSize+20),
              data.prefix(magic.count)==magic else { throw BackupCipherError.damaged }
        let header=Data(data.prefix(headerSize)), key=try key(password,header:header)
        var offset=headerSize, index=0, output=Data()
        while index<maxRecords {
            guard offset+4<=data.count else { throw BackupCipherError.damaged }
            let length=data[offset..<(offset+4)].reduce(0) { ($0<<8)|Int($1) }
            offset += 4
            guard length<=chunkSize, offset+length+16<=data.count else { throw BackupCipherError.damaged }
            let ciphertext=data.subdata(in:offset..<(offset+length))
            let tag=data.subdata(in:(offset+length)..<(offset+length+16))
            let (nonce,aad)=try parameters(header,index:index,length:length)
            do {
                let box=try AES.GCM.SealedBox(nonce:nonce,ciphertext:ciphertext,tag:tag)
                let part=try AES.GCM.open(box,using:key,authenticating:aad)
                offset += length+16; index += 1
                if length==0 {
                    guard offset==data.count else { throw BackupCipherError.damaged }
                    return output
                }
                output.append(part)
            } catch { throw BackupCipherError.damaged }
        }
        throw BackupCipherError.damaged
    }
    static func isEncrypted(_ data:Data) -> Bool { data.starts(with:magic) }
}

struct EncryptedNativeSnapshot:Codable {
    var format="langlicai-native-encrypted-v1"
    var payload:Data
    static func encode(_ snapshot:NativeSnapshot,password:String) throws -> Data {
        let json=try JSONEncoder().encode(snapshot)
        return try JSONEncoder().encode(Self(payload:BackupCipher.seal(json,password:password)))
    }
    static func decode(_ data:Data,password:String) throws -> NativeSnapshot {
        let envelope=try JSONDecoder().decode(Self.self,from:data)
        guard envelope.format=="langlicai-native-encrypted-v1" else { throw LedgerError.format }
        return try JSONDecoder().decode(NativeSnapshot.self,from:BackupCipher.open(envelope.payload,password:password))
    }
    static func matches(_ data:Data) -> Bool {
        (try? JSONDecoder().decode(Self.self,from:data))?.format=="langlicai-native-encrypted-v1"
    }
}
