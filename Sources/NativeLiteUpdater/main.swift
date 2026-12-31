import Foundation
import Darwin
import UpdateSupport

struct InstallResult:Codable {
    let success:Bool
    let message:String
    let date:Date
}
func record(_ success:Bool,_ message:String) {
    let dir=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
        .appendingPathComponent(UpdateIdentity.bundleID,isDirectory:true)
    try? FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    if let data=try? JSONEncoder().encode(InstallResult(success:success,message:message,date:Date())) {
        try? data.write(to:dir.appendingPathComponent("update-result.json"),options:.atomic)
    }
}
func install(source:URL,target:URL,version:NativeVersion,pid:Int32,reopen:Bool) throws {
    let fm=FileManager.default
    guard target.pathExtension=="app", UpdateIdentity.validAppName(target.lastPathComponent),
          UpdateIdentity.validAppName(source.lastPathComponent),
          source.resolvingSymlinksInPath().standardizedFileURL != target.resolvingSymlinksInPath().standardizedFileURL else {
        throw UpdateError.invalid("安装路径无效")
    }
    let current=try BundleVerifier.verify(target)
    _ = try BundleVerifier.verify(source,expected:version)
    guard version>current else { throw UpdateError.invalid("更新版本不高于当前版本") }
    if pid>1 {
        for _ in 0..<120 {
            if kill(pid,0) != 0 && errno==ESRCH { break }
            usleep(500_000)
        }
        if kill(pid,0)==0 { throw UpdateError.invalid("等待应用退出超时") }
    }
    let parent=target.deletingLastPathComponent(), token=UUID().uuidString
    let staged=parent.appendingPathComponent(".native-update-\(token).app",isDirectory:true)
    let previous=parent.appendingPathComponent(".native-previous-\(token).app",isDirectory:true)
    defer { if fm.fileExists(atPath:staged.path) { try? fm.removeItem(at:staged) } }
    try UpdateFiles.run("/usr/bin/ditto",[source.path,staged.path])
    _ = try BundleVerifier.verify(staged,expected:version)
    try fm.moveItem(at:target,to:previous)
    do {
        try fm.moveItem(at:staged,to:target)
        _ = try BundleVerifier.verify(target,expected:version)
    } catch {
        if fm.fileExists(atPath:target.path) { try? fm.removeItem(at:target) }
        try fm.moveItem(at:previous,to:target)
        throw error
    }
    // Retain the previous signed application until the replacement has been verified.
    try? fm.removeItem(at:previous)
    if reopen {
        record(true,"已更新至 \(version)")
        _ = try? UpdateFiles.run("/usr/bin/open",[target.path])
    }
}
let args=Array(CommandLine.arguments.dropFirst())
do {
    if args.count==2 && args[0]=="--verify" {
        print(try BundleVerifier.verify(URL(fileURLWithPath:args[1])))
    } else if args.count==4 && args[0]=="--verify-archive", let version=NativeVersion(args[3]) {
        let app=try UpdateFiles.unpack(URL(fileURLWithPath:args[1]),into:URL(fileURLWithPath:args[2]))
        print(try BundleVerifier.verify(app,expected:version))
    } else {
        guard args.count>=5, args[0]=="--install", let pid=Int32(args[3]), let version=NativeVersion(args[4]) else {
            throw UpdateError.invalid("用法：--install 源应用 目标应用 进程号 版本 [--no-reopen]")
        }
        try install(source:URL(fileURLWithPath:args[1]),target:URL(fileURLWithPath:args[2]),
                    version:version,pid:pid,reopen:!args.contains("--no-reopen"))
    }
} catch {
    if args.first=="--install" {
        if !args.contains("--no-reopen") {
            record(false,"更新失败，原应用已保留。\(error.localizedDescription)")
            if args.count>=3 { _ = try? UpdateFiles.run("/usr/bin/open",[args[2]]) }
        }
    }
    fputs(error.localizedDescription+"\n",stderr)
    exit(1)
}
