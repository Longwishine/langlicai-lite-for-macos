import XCTest
@testable import NativeLite
import UpdateSupport

final class UpdateTests:XCTestCase {
    func testNativeVersionAfterFirstReleasePage() async throws {
        var requested:[Int]=[]
        let latest=try await NativeUpdateService.latestPageVersion { page in
            requested.append(page)
            let tags=page==1 ? (0..<10).map {"v2.0.\($0)"} : ["native-v1.9.0","native-v1.10.0"]
            return (tags+tags).map { "<a href='/Longwishine/langlicai-lite-for-macos/releases/tag/\($0)'>release</a>" }.joined()
        }
        XCTAssertEqual(requested,[1,2])
        XCTAssertEqual(latest?.description,"1.10.0")
    }
    func testNativeReleaseAfterSandboxPages() async throws {
        func release(_ tag:String, draft:Bool=false) -> NativeRelease {
            let version=String(tag.dropFirst(8))
            let name="LangLiCai-Lite-Native-\(version)-macOS.zip"
            let base="https://github.com/Longwishine/langlicai-lite-for-macos/releases/download/\(tag)/"
            return NativeRelease(tag_name:tag,draft:draft,prerelease:false,assets:[
                .init(name:name,size:100,browser_download_url:URL(string:base+name)!),
                .init(name:name+".sha256",size:80,browser_download_url:URL(string:base+name+".sha256")!)
            ],body:nil)
        }
        let sandbox=NativeRelease(tag_name:"v2.0.0",draft:false,prerelease:false,assets:[],body:nil)
        var requested:[Int]=[]
        let latest=try await NativeUpdateService.latestNativeRelease { page in
            requested.append(page)
            if page==1 { return Array(repeating:sandbox,count:100) }
            return [release("native-v1.9.0"),release("native-v1.10.0"),release("native-v2.0.0",draft:true)]
        }
        XCTAssertEqual(requested,[1,2])
        XCTAssertEqual(latest?.version?.description,"1.10.0")
    }
    func testVersionsAndChannel() throws {
        XCTAssertTrue(try XCTUnwrap(NativeVersion("1.10.0")) > XCTUnwrap(NativeVersion("1.9.9")))
        XCTAssertNil(NativeVersion("1.2.3-alpha"))
        XCTAssertNil(NativeVersion("../1.0"))
        let json="""
        {"tag_name":"native-v1.2.3","draft":false,"prerelease":false,"body":null,
         "assets":[{"name":"LangLiCai-Lite-Native-1.2.3-macOS.zip","size":123,
         "browser_download_url":"https://github.com/Longwishine/langlicai-lite-for-macos/releases/download/native-v1.2.3/LangLiCai-Lite-Native-1.2.3-macOS.zip"},
         {"name":"LangLiCai-Lite-Native-1.2.3-macOS.zip.sha256","size":80,
         "browser_download_url":"https://github.com/Longwishine/langlicai-lite-for-macos/releases/download/native-v1.2.3/LangLiCai-Lite-Native-1.2.3-macOS.zip.sha256"}]}
        """
        let release=try JSONDecoder().decode(NativeRelease.self,from:Data(json.utf8))
        XCTAssertEqual(release.version?.description,"1.2.3")
        XCTAssertTrue(NativeUpdateService.trusted(try XCTUnwrap(release.archive),release:release))
        XCTAssertFalse(GitHubRedirects.allowed(URL(string:"https://github.com.evil.example/a")!))
    }
    func testRejectUnrecognizedArchive() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let file=root.appendingPathComponent("unexpected.txt")
        try Data("test".utf8).write(to:file)
        let zip=root.appendingPathComponent("bad.zip")
        try UpdateFiles.run("/usr/bin/zip",["-j",zip.path,file.path])
        XCTAssertThrowsError(try UpdateFiles.unpack(zip,into:root.appendingPathComponent("out")))
    }
    func testPublicUpdateChannel() async throws {
        guard ProcessInfo.processInfo.environment["NATIVE_LITE_NETWORK_TESTS"]=="1" else {
            throw XCTSkip("需显式启用公网测试")
        }
        if let release=try await NativeUpdateService.check() {
            XCTAssertNotNil(release.version)
            XCTAssertNotNil(release.archive)
            XCTAssertNotNil(release.checksum)
        }
    }
}
