import Foundation
import RuntimeCore
import XCTest

final class RuntimeConfigTests: XCTestCase {
    func testDefaultValuesMatchM4Specification() {
        let config = RuntimeConfig.default

        XCTAssertEqual(config.targetPackage, "com.langlicai.portfolio")
        XCTAssertEqual(config.appName, "浪理财Lite")

        XCTAssertEqual(config.vm.avdName, "LangLiCaiRuntime")
        XCTAssertEqual(config.vm.cores, 4)
        XCTAssertEqual(config.vm.memoryMB, 4096)
        XCTAssertEqual(config.vm.gpuMode, "host")
        XCTAssertTrue(config.vm.headless)
        XCTAssertEqual(config.vm.snapshotName, "QuickBoot")

        XCTAssertEqual(config.display.width, 1600)
        XCTAssertEqual(config.display.height, 1200)
        XCTAssertEqual(config.display.dpi, 300)
        XCTAssertEqual(config.display.maxFps, 60)
        XCTAssertEqual(config.display.videoBitRate, "8M")
        XCTAssertTrue(config.display.noAudio)
        XCTAssertEqual(config.display.windowWidth, 800)
        XCTAssertEqual(config.display.windowHeight, 600)
        XCTAssertEqual(config.display.scaleMode, .freeform)

        XCTAssertEqual(config.network, .direct)
        XCTAssertTrue(config.hotUpdate.autoCheckOnLaunch)
        XCTAssertTrue(config.hotUpdate.allowInAppOverlayUpdate)
        XCTAssertEqual(config.hotUpdate.downloadChannel, .direct)
    }

    func testCodableRoundTripWithProxyGeometryAndHotUpdate() throws {
        let geometry = WindowGeometry(width: 1200, height: 900, x: 120, y: 80)
        let display = DisplayProfile(
            width: 1080,
            height: 1920,
            dpi: 420,
            maxFps: 60,
            scaleMode: .freeform,
            windowGeometry: geometry
        )
        let hotUpdate = HotUpdatePolicy(
            autoCheckOnLaunch: false,
            allowInAppOverlayUpdate: true,
            downloadChannel: .clash
        )
        let original = RuntimeConfig(
            display: display,
            network: .clash(port: 7890),
            hotUpdate: hotUpdate
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(RuntimeConfig.self, from: data)

        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.display.windowGeometry.x, 120)
        XCTAssertEqual(decoded.display.windowGeometry.y, 80)
        XCTAssertEqual(decoded.network.proxyAddress?.host, "10.0.2.2")
        XCTAssertEqual(decoded.network.proxyAddress?.port, 7890)
        XCTAssertEqual(decoded.hotUpdate.downloadChannel, .clash)
    }

    func testLegacyDisplayJSONDecodesWithDefaults() throws {
        let legacyJSON = """
        {
          "targetPackage": "com.langlicai.portfolio",
          "targetActivity": "com.langlicai.portfolio.MainActivity",
          "appName": "浪理财Lite",
          "vm": {
            "avdName": "LangLiCaiRuntime",
            "cores": 2,
            "memoryMB": 2048,
            "gpuMode": "host",
            "headless": true,
            "snapshotName": "QuickBoot"
          },
          "display": {
            "width": 1080,
            "height": 1920,
            "dpi": 420,
            "maxFps": 60,
            "windowWidth": 500,
            "windowHeight": 900
          },
          "network": {
            "direct": {}
          }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(RuntimeConfig.self, from: legacyJSON)
        XCTAssertEqual(decoded.display.windowWidth, 500)
        XCTAssertEqual(decoded.display.windowHeight, 900)
        XCTAssertEqual(decoded.display.scaleMode, .freeform)
        XCTAssertTrue(decoded.hotUpdate.allowInAppOverlayUpdate)
    }

    func testWindowGeometryMinimumAndFreeformVsAspectLocked() {
        let tooSmall = WindowGeometry(width: 200, height: 300)
        XCTAssertEqual(tooSmall.width, 320)
        XCTAssertEqual(tooSmall.height, 320)

        let hugeFreeform = WindowGeometry(width: 2560, height: 1440).normalized(for: .freeform)
        XCTAssertEqual(hugeFreeform.width, 2560)
        XCTAssertEqual(hugeFreeform.height, 1440)

        let locked = WindowGeometry(width: 450, height: 700).normalized(for: .aspectLocked)
        XCTAssertEqual(locked.width, 450)
        XCTAssertEqual(locked.height, 800)
    }
}
