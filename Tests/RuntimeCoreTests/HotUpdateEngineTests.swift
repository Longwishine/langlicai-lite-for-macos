import Foundation
import RuntimeCore
import XCTest

final class HotUpdateEngineTests: XCTestCase {
    func testParseInstalledVersionFromDumpsys() {
        let dumpsys = """
        Activity Resolver Table:
          Non-Data Actions:
              android.intent.action.MAIN:
                1234567 com.langlicai.portfolio/.MainActivity filter 89abcdef

        Packages:
          Package [com.langlicai.portfolio] (deadbeef):
            userId=10188
            pkg=Package{cafe1234 com.langlicai.portfolio}
            codePath=/data/app/~~abc==/com.langlicai.portfolio-xyz==
            versionCode=10313 minSdk=26 targetSdk=34
            versionName=1.3.13
            splits=[base]
        """

        let parsed = HotUpdateEngine.parseInstalledVersion(from: dumpsys)
        XCTAssertEqual(parsed, InstalledAppVersion(versionCode: 10313, versionName: "1.3.13"))
    }

    func testParseInstalledVersionReturnsNilWhenPackageMissing() {
        let missingOutput = "Unable to find package: com.langlicai.portfolio\n"
        XCTAssertNil(HotUpdateEngine.parseInstalledVersion(from: missingOutput))
    }

    func testDecodeLatestJsonAndResolvePatchAndApkURL() throws {
        let json = """
        {
          "latest": "1.3.13",
          "tag": "v1.3.13",
          "notes": [
            "热力图延长时段恢复百度股市通最高优先级",
            "A 股与美股热力图压缩逻辑完全统一"
          ],
          "history": [
            {
              "version": "1.3.13",
              "notes": ["热力图延长时段恢复百度股市通最高优先级"]
            }
          ],
          "patches": [
            {
              "name": "langlicai-lite-1.3.12fix2-to-1.3.13.llpatch",
              "from": "1.3.12fix2",
              "to": "1.3.13",
              "tag": "v1.3.13",
              "size": 513524,
              "url": "https://github.com/Longwishine/langlicai-lite-releases/releases/download/v1.3.13/langlicai-lite-1.3.12fix2-to-1.3.13.llpatch"
            }
          ]
        }
        """.data(using: .utf8)!

        let info = try HotUpdateEngine.decodeReleaseInfo(from: json)
        XCTAssertEqual(info.latest, "1.3.13")
        XCTAssertEqual(info.tag, "v1.3.13")
        XCTAssertEqual(info.notes.count, 2)
        XCTAssertEqual(info.history.first?.version, "1.3.13")
        XCTAssertEqual(
            info.apkURL.absoluteString,
            "https://github.com/Longwishine/langlicai-lite-releases/releases/download/v1.3.13/langlicai-lite-1.3.13.apk"
        )

        let patch = info.patch(from: "1.3.12fix2")
        XCTAssertNotNil(patch)
        XCTAssertEqual(patch?.size, 513524)
        XCTAssertEqual(patch?.to, "1.3.13")
    }

    func testVersionComparisonAndUpdateAvailability() {
        XCTAssertEqual(HotUpdateEngine.compareVersions("1.3.12", "1.3.13"), .orderedAscending)
        XCTAssertEqual(HotUpdateEngine.compareVersions("1.3.12fix", "1.3.12fix2"), .orderedAscending)
        XCTAssertEqual(HotUpdateEngine.compareVersions("1.3.12fix2", "1.3.13"), .orderedAscending)
        XCTAssertEqual(HotUpdateEngine.compareVersions("1.3.13", "1.3.13"), .orderedSame)

        let release = ReleaseInfo(latest: "1.3.13", tag: "v1.3.13", notes: [])
        XCTAssertTrue(HotUpdateEngine.isUpdateAvailable(installed: nil, latest: release))
        XCTAssertTrue(HotUpdateEngine.isUpdateAvailable(
            installed: InstalledAppVersion(versionCode: 10312, versionName: "1.3.12fix2"),
            latest: release
        ))
        XCTAssertFalse(HotUpdateEngine.isUpdateAvailable(
            installed: InstalledAppVersion(versionCode: 10313, versionName: "1.3.13"),
            latest: release
        ))
    }
}
