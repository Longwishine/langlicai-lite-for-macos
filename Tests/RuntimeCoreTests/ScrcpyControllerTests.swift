import Foundation
import RuntimeCore
import XCTest

final class ScrcpyControllerTests: XCTestCase {
    func testBuildArgumentsDefaults() {
        let args = ScrcpyController.buildArguments(config: .default)

        XCTAssertEqual(args, [
            "--new-display=1600x1200/300",
            "--start-app=com.langlicai.portfolio",
            "--no-vd-system-decorations",
            "--video-codec=h264",
            "--max-fps=30",
            "--video-bit-rate=8M",
            "--no-audio",
            "--window-title=浪理财Lite",
            "--window-width=800",
            "--window-height=600"
        ])
    }

    func testBuildEnvironmentInjectsADBAndPath() {
        let env = ScrcpyController.buildEnvironment(adbPath: "/opt/homebrew/bin/adb")
        XCTAssertEqual(env["ADB"], "/opt/homebrew/bin/adb")
        XCTAssertTrue((env["PATH"] ?? "").contains("/opt/homebrew/bin"))
    }

    func testBuildArgumentsWithSerialPositionAndBorderless() {
        var config = RuntimeConfig.default
        config.display.windowGeometry = WindowGeometry(width: 900, height: 1100, x: 100, y: 50)
        config.display.alwaysOnTop = true

        let args = ScrcpyController.buildArguments(
            config: config,
            serial: "emulator-5554",
            borderless: true
        )

        XCTAssertEqual(Array(args.prefix(2)), ["-s", "emulator-5554"])
        XCTAssertTrue(args.contains("--window-width=900"))
        XCTAssertTrue(args.contains("--window-height=1100"))
        XCTAssertTrue(args.contains("--window-x=100"))
        XCTAssertTrue(args.contains("--window-y=50"))
        XCTAssertTrue(args.contains("--window-borderless"))
        XCTAssertTrue(args.contains("--always-on-top"))
    }

    func testComputeAdaptiveDisplayMetricsFreeformAndEvenAlignment() {
        let display = DisplayProfile(
            width: 1080,
            height: 1920,
            dpi: 420,
            maxFps: 60,
            scaleMode: .freeform,
            windowGeometry: WindowGeometry(width: 777, height: 999)
        )

        let metrics = ScrcpyController.computeDisplayMetrics(for: display, adaptiveResolution: true)
        XCTAssertEqual(metrics.windowWidth, 777)
        XCTAssertEqual(metrics.windowHeight, 999)
        XCTAssertEqual(metrics.displayWidth % 2, 0)
        XCTAssertEqual(metrics.displayHeight % 2, 0)
        XCTAssertGreaterThan(metrics.displayWidth, 1080)
    }

    func testComputeDisplayMetricsClampsBelowMinimum() {
        let display = DisplayProfile(
            scaleMode: .freeform,
            windowGeometry: WindowGeometry(width: 150, height: 200)
        )

        let metrics = ScrcpyController.computeDisplayMetrics(for: display, adaptiveResolution: false)
        XCTAssertEqual(metrics.windowWidth, 320)
        XCTAssertEqual(metrics.windowHeight, 320)
    }
}
