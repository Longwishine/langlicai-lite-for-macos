import SwiftUI
import AppKit
import UpdateSupport

struct NativeRelease:Decodable {
    struct Asset:Decodable {
        let name:String
        let size:Int
        let browser_download_url:URL
    }
    let tag_name:String
    let draft:Bool
    let prerelease:Bool
    let assets:[Asset]
    let body:String?
    var expectedDigest:String? = nil
    var version:NativeVersion? {
        guard tag_name.hasPrefix("native-v") else { return nil }
        return NativeVersion(String(tag_name.dropFirst(8)))
    }
    var archive:Asset? { version.flatMap { v in assets.first {$0.name==UpdateIdentity.asset(v)} } }
    var checksum:Asset? { version.flatMap { v in assets.first {$0.name==UpdateIdentity.asset(v)+".sha256"} } }
}
final class GitHubRedirects:NSObject,URLSessionTaskDelegate {
    static func allowed(_ url:URL) -> Bool {
        url.scheme=="https" && ["github.com","api.github.com","release-assets.githubusercontent.com",
                                "objects.githubusercontent.com","github-releases.githubusercontent.com"].contains(url.host?.lowercased() ?? "")
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(request.url.map(Self.allowed)==true ? request : nil)
    }
}
enum NativeUpdateService {
    struct Manifest:Decodable {
        let version:String
        let archiveSize:Int
        let checksumSize:Int
        let sha256:String
        let notes:String?
    }
    struct ResultRecord:Decodable { let success:Bool; let message:String; let date:Date }
    static func unreadResult() -> String? {
        let url=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
            .appendingPathComponent(UpdateIdentity.bundleID,isDirectory:true).appendingPathComponent("update-result.json")
        guard let data=try? Data(contentsOf:url), let result=try? JSONDecoder().decode(ResultRecord.self,from:data),
              result.date.timeIntervalSince1970>UserDefaults.standard.double(forKey:"lastUpdateResultTime") else { return nil }
        UserDefaults.standard.set(result.date.timeIntervalSince1970,forKey:"lastUpdateResultTime")
        return result.message
    }
    static let session=URLSession(configuration:.ephemeral,delegate:GitHubRedirects(),delegateQueue:nil)
    static var installed:NativeVersion {
        NativeVersion(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "") ?? NativeVersion("0.0.0")!
    }
    static func request(_ url:URL) -> URLRequest {
        var r=URLRequest(url:url,timeoutInterval:35)
        r.setValue("LangLiCai-Lite-Native",forHTTPHeaderField:"User-Agent")
        return r
    }
    static func check() async throws -> NativeRelease? {
        // The public releases page avoids the unauthenticated REST API rate limit.
        let version:NativeVersion?
        do {
            version=try await latestPageVersion { page in
                let suffix=page==1 ? "" : "?page=\(page)"
                let url=URL(string:"https://github.com/\(UpdateIdentity.repository)/releases"+suffix)!
                var req=request(url)
                req.setValue("text/html",forHTTPHeaderField:"Accept")
                let (bytes,response)=try await session.data(for:req)
                guard (response as? HTTPURLResponse)?.statusCode==200, bytes.count<5_000_000,
                      let html=String(data:bytes,encoding:.utf8) else {
                    throw UpdateError.invalid("GitHub 发布页面不可用")
                }
                return html
            }
        } catch {
            if Task.isCancelled { throw CancellationError() }
            return try await checkAPI()
        }
        guard let version else { return nil }
        return try await manifest(version)
    }
    static func latestPageVersion(fetch:(Int) async throws -> String) async throws -> NativeVersion? {
        let repository=NSRegularExpression.escapedPattern(for:UpdateIdentity.repository)
        let regex=try NSRegularExpression(pattern:"/\(repository)/releases/tag/([A-Za-z0-9._-]+)",options:.caseInsensitive)
        var best:NativeVersion?
        for page in 1...20 {
            let html=try await fetch(page), ns=html as NSString
            let tags=Set(regex.matches(in:html,range:NSRange(location:0,length:ns.length)).map {
                ns.substring(with:$0.range(at:1))
            })
            if tags.isEmpty && page==1 { throw UpdateError.invalid("GitHub 发布页面格式无效") }
            for tag in tags where tag.hasPrefix("native-v") {
                if let version=NativeVersion(String(tag.dropFirst(8))), best==nil || version>best! { best=version }
            }
            // GitHub displays ten releases per page. Duplicate links on the
            // same page do not count as additional releases.
            if tags.count<10 { return best }
        }
        throw UpdateError.invalid("发布记录过多，暂时无法确认最新原生版本")
    }
    static func manifest(_ version:NativeVersion) async throws -> NativeRelease {
        let tag="native-v\(version)"
        let base="https://github.com/\(UpdateIdentity.repository)/releases/download/\(tag)/"
        let url=URL(string:base+"native-manifest.json")!
        let (bytes,response)=try await session.data(for:request(url))
        guard (response as? HTTPURLResponse)?.statusCode==200, bytes.count<=16384 else {
            throw UpdateError.invalid("原生发布清单不可用")
        }
        let m=try JSONDecoder().decode(Manifest.self,from:bytes)
        guard NativeVersion(m.version)==version, m.archiveSize>0, m.archiveSize<=200_000_000,
              m.checksumSize>0, m.checksumSize<=4096, m.sha256.count==64,
              m.sha256.allSatisfy({$0.isHexDigit}) else { throw UpdateError.invalid("原生发布清单无效") }
        let name=UpdateIdentity.asset(version)
        return NativeRelease(tag_name:tag,draft:false,prerelease:false,assets:[
            .init(name:name,size:m.archiveSize,browser_download_url:URL(string:base+name)!),
            .init(name:name+".sha256",size:m.checksumSize,browser_download_url:URL(string:base+name+".sha256")!)
        ],body:m.notes,expectedDigest:m.sha256.lowercased())
    }
    static func checkAPI() async throws -> NativeRelease? {
        try await latestNativeRelease { page in
            let url=URL(string:"https://api.github.com/repos/\(UpdateIdentity.repository)/releases?per_page=100&page=\(page)")!
            var req=request(url); req.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
            let (data,response)=try await session.data(for:req)
            guard (response as? HTTPURLResponse)?.statusCode==200, data.count<8_000_000 else {
                throw UpdateError.invalid("GitHub 暂不可用，请稍后重试")
            }
            return try JSONDecoder().decode([NativeRelease].self,from:data)
        }
    }
    static func latestNativeRelease(fetch:(Int) async throws -> [NativeRelease]) async throws -> NativeRelease? {
        var best:NativeRelease?
        for page in 1...20 {
            let releases=try await fetch(page)
            for release in releases where !release.draft && !release.prerelease && release.archive != nil && release.checksum != nil {
                guard let version=release.version else { continue }
                if best?.version == nil || version > best!.version! { best=release }
            }
            if releases.count<100 { return best }
        }
        throw UpdateError.invalid("发布记录过多，暂时无法确认最新原生版本")
    }
    static func trusted(_ asset:NativeRelease.Asset,release:NativeRelease) -> Bool {
        let url=asset.browser_download_url
        let prefix="/\(UpdateIdentity.repository)/releases/download/\(release.tag_name)/"
        return url.scheme=="https" && url.host=="github.com" && url.path.hasPrefix(prefix) &&
            url.lastPathComponent==asset.name && asset.size>0 && asset.size<=200_000_000
    }
    static func stage(_ release:NativeRelease) async throws -> URL {
        guard let version=release.version, version>installed, let zip=release.archive, let checksum=release.checksum,
              trusted(zip,release:release), trusted(checksum,release:release), checksum.size<=4096 else {
            throw UpdateError.invalid("原生更新资源不匹配")
        }
        let (sumData,sumResponse)=try await session.data(for:request(checksum.browser_download_url))
        guard (sumResponse as? HTTPURLResponse)?.statusCode==200, sumData.count<=4096,
              let digest=String(decoding:sumData,as:UTF8.self).split(whereSeparator:{$0.isWhitespace}).first?.lowercased(),
              digest.count==64, digest.allSatisfy({$0.isHexDigit}),
              release.expectedDigest == nil || release.expectedDigest == digest else { throw UpdateError.invalid("校验文件无效") }
        let (temporary,response)=try await session.download(for:request(zip.browser_download_url))
        defer { try? FileManager.default.removeItem(at:temporary) }
        guard (response as? HTTPURLResponse)?.statusCode==200,
              (try FileManager.default.attributesOfItem(atPath:temporary.path)[.size] as? NSNumber)?.intValue==zip.size,
              try BundleVerifier.sha256(temporary)==digest else { throw UpdateError.invalid("更新包大小或 SHA-256 校验失败") }
        let base=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
            .appendingPathComponent(UpdateIdentity.bundleID,isDirectory:true)
            .appendingPathComponent("Updates",isDirectory:true)
            .appendingPathComponent(UUID().uuidString,isDirectory:true)
        do {
            try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
            let local=base.appendingPathComponent("update.zip")
            try FileManager.default.copyItem(at:temporary,to:local)
            let app=try UpdateFiles.unpack(local,into:base.appendingPathComponent("expanded",isDirectory:true))
            _ = try BundleVerifier.verify(app,expected:version)
            guard FileManager.default.isExecutableFile(atPath:app.appendingPathComponent("Contents/Helpers/NativeLiteUpdater").path) else {
                throw UpdateError.invalid("更新包缺少安装辅助程序")
            }
            return app
        } catch {
            try? FileManager.default.removeItem(at:base)
            throw error
        }
    }
    @MainActor static func install(_ app:URL,version:NativeVersion) throws {
        let target=Bundle.main.bundleURL.resolvingSymlinksInPath()
        guard target.pathExtension=="app", UpdateIdentity.validAppName(target.lastPathComponent),
              FileManager.default.isWritableFile(atPath:target.deletingLastPathComponent().path) else {
            throw UpdateError.invalid("请将应用放在可写的 Applications 文件夹后重试")
        }
        _ = try BundleVerifier.verify(app,expected:version)
        let helper=target.appendingPathComponent("Contents/Helpers/NativeLiteUpdater")
        let process=Process()
        process.executableURL=helper
        process.arguments=["--install",app.path,target.path,String(ProcessInfo.processInfo.processIdentifier),version.description]
        try process.run()
        NSApp.terminate(nil)
    }
}
struct UpdatePage:View {
    @Environment(\.windowDismiss) private var dismiss
    @State private var release:NativeRelease?
    @State private var staged:URL?
    @State private var busy=false
    @State private var status="尚未检查"
    @State private var confirm=false
    var available:Bool { release?.version.map {$0>NativeUpdateService.installed} ?? false }
    var body:some View {
        ScrollView {
        VStack(alignment:.leading,spacing:16) {
            HStack { Text("应用更新").font(.title2.bold()); Spacer(); AndroidCloseButton { dismiss() }.disabled(busy) }
            Text("当前版本 " + NativeUpdateService.installed.description).foregroundStyle(Ink.muted)
            if let release, let version=release.version {
                Text("原生版 " + version.description).font(.headline)
                if let notes=release.body, !notes.isEmpty {
                    ScrollView { Text(notes).font(.callout).frame(maxWidth:.infinity,alignment:.leading) }.frame(maxHeight:180)
                }
            }
            Text(status).font(.callout).foregroundStyle(Ink.muted)
            if busy { ProgressView().controlSize(.small) }
            HStack {
                Button("检查 GitHub 更新") { Task { await check() } }.disabled(busy)
                Spacer()
                if available && staged==nil {
                    Button("下载并校验") { Task { await download() } }.disabled(busy)
                }
                if staged != nil { Button("安装并重启") { confirm=true }.disabled(busy) }
            }
        }.padding(22).frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .task { await check() }
        .windowSheet(isPresented:$confirm,width:420,height:240) {
            WindowNoticeContent(title:"安装原生更新并重启？",message:"应用将退出并替换为已校验的新版本。账本保留在原位置。",actions:[
                ("取消",{ confirm=false }),
                ("安装并重启",{
                    confirm=false
                    guard let staged,let version=release?.version else { return }
                    do { try NativeUpdateService.install(staged,version:version) }
                    catch { status=error.localizedDescription }
                })
            ])
        }
    }
    @MainActor func check() async {
        busy=true; defer { busy=false }
        staged=nil
        do {
            release=try await NativeUpdateService.check()
            if release==nil { status="暂无原生版发布" }
            else { status=available ? "发现新版本" : "当前已是最新原生版" }
        } catch { status=error.localizedDescription }
    }
    @MainActor func download() async {
        guard let release else { return }
        busy=true; defer { busy=false }
        do { staged=try await NativeUpdateService.stage(release); status="下载与签名校验完成" }
        catch { status=error.localizedDescription }
    }
}
