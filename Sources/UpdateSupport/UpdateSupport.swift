import Foundation
import Security
import CryptoKit

public enum UpdateError: LocalizedError {
    case invalid(String)
    public var errorDescription:String? { if case .invalid(let message)=self { return message }; return nil }
}
public struct NativeVersion: Comparable, Hashable, Codable, CustomStringConvertible {
    public let major:Int, minor:Int, patch:Int
    public init?(_ raw:String) {
        let parts=raw.split(separator:".",omittingEmptySubsequences:false)
        guard parts.count==3, parts.allSatisfy({!$0.isEmpty && $0.allSatisfy(\.isNumber)}),
              let a=Int(parts[0]), let b=Int(parts[1]), let c=Int(parts[2]),
              a<100000, b<100000, c<100000 else { return nil }
        major=a; minor=b; patch=c
    }
    public var description:String { "\(major).\(minor).\(patch)" }
    public static func < (a:Self,b:Self) -> Bool {
        if a.major != b.major { return a.major < b.major }
        if a.minor != b.minor { return a.minor < b.minor }
        return a.patch < b.patch
    }
}
public enum UpdateIdentity {
    public static let bundleID="com.longwishine.langlicai.lite.native"
    public static let appName="浪理财Lite 原生.app"
    public static let archiveAppName="LangLiCaiLiteNative.app"
    public static func validAppName(_ name:String) -> Bool { name==appName || name==archiveAppName }
    public static let repository="Longwishine/langlicai-lite-for-macos"
    public static func asset(_ version:NativeVersion) -> String { "LangLiCai-Lite-Native-\(version)-macOS.zip" }
}
public enum BundleVerifier {
    public static func verify(_ app:URL, expected:NativeVersion?=nil) throws -> NativeVersion {
        let info=app.appendingPathComponent("Contents/Info.plist")
        guard let data=try? Data(contentsOf:info),
              let plist=try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              plist["CFBundleIdentifier"] as? String == UpdateIdentity.bundleID,
              plist["CFBundleExecutable"] as? String == "NativeLite",
              let raw=plist["CFBundleShortVersionString"] as? String, let version=NativeVersion(raw),
              expected == nil || expected == version else { throw UpdateError.invalid("应用标识或版本不匹配") }
        var code:SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL,SecCSFlags(),&code)==errSecSuccess, let code else {
            throw UpdateError.invalid("无法读取应用签名")
        }
        let flags=SecCSFlags(rawValue:kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        guard SecStaticCodeCheckValidity(code,flags,nil)==errSecSuccess else {
            throw UpdateError.invalid("应用代码签名校验失败")
        }
        let root=app.resolvingSymlinksInPath().standardizedFileURL.path+"/"
        if let files=FileManager.default.enumerator(at:app,includingPropertiesForKeys:[.isSymbolicLinkKey],options:[]) {
            for case let file as URL in files {
                if (try? file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==true {
                    guard file.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(root) else {
                        throw UpdateError.invalid("应用包含越界符号链接")
                    }
                }
            }
        }
        return version
    }
    public static func sha256(_ file:URL) throws -> String {
        let data=try Data(contentsOf:file,options:.mappedIfSafe)
        return SHA256.hash(data:data).map {String(format:"%02x",$0)}.joined()
    }
}
public enum UpdateFiles {
    @discardableResult public static func run(_ executable:String,_ arguments:[String]) throws -> Data {
        let process=Process(), pipe=Pipe(), errors=Pipe()
        process.executableURL=URL(fileURLWithPath:executable); process.arguments=arguments
        process.standardOutput=pipe; process.standardError=errors
        try process.run()
        let output=pipe.fileHandleForReading.readDataToEndOfFile()
        let error=errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus==0 else {
            throw UpdateError.invalid(String(decoding:error,as:UTF8.self).prefix(300).description)
        }
        return output
    }
    public static func unpack(_ zip:URL, into directory:URL) throws -> URL {
        let listing=String(decoding:try run("/usr/bin/zipinfo",["-1",zip.path]),as:UTF8.self)
        let details=String(decoding:try run("/usr/bin/zipinfo",["-l",zip.path]),as:UTF8.self)
        let totals=String(decoding:try run("/usr/bin/zipinfo",["-t",zip.path]),as:UTF8.self)
        let totalPattern=try NSRegularExpression(pattern:#"(\d+) bytes uncompressed"#)
        let ns=totals as NSString
        let match=totalPattern.firstMatch(in:totals,range:NSRange(location:0,length:ns.length))
        guard let match, let total=Int(ns.substring(with:match.range(at:1))), total<=1_000_000_000,
              !details.split(separator:"\n").contains(where:{$0.hasPrefix("l")}) else {
            throw UpdateError.invalid("更新压缩包大小或链接不合法")
        }
        let entries=listing.split(separator:"\n").map(String.init)
        guard !entries.isEmpty, entries.count<100000, entries.allSatisfy({ name in
            let pieces=name.split(separator:"/")
            return !name.hasPrefix("/") && !pieces.contains("..") &&
                (name.hasPrefix(UpdateIdentity.archiveAppName+"/") || name==UpdateIdentity.archiveAppName ||
                 name.hasPrefix("__MACOSX/") || name=="__MACOSX")
        }) else { throw UpdateError.invalid("更新压缩包目录不合法") }
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        try run("/usr/bin/ditto",["-x","-k",zip.path,directory.path])
        return directory.appendingPathComponent(UpdateIdentity.archiveAppName,isDirectory:true)
    }
}
