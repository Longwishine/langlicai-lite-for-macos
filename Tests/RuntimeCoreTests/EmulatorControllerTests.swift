import Foundation
import RuntimeCore
import XCTest

final class EmulatorControllerTests: XCTestCase {
    func testBuildArgumentsForDirectMode() {
        let config = RuntimeConfig.default
        let args = EmulatorController.buildArguments(for: config)

        XCTAssertEqual(args, [
            "-avd", "LangLiCaiRuntime",
            "-no-window",
            "-no-audio",
            "-gpu", "host",
            "-cores", "3",
            "-memory", "3072",
            "-no-boot-anim",
            "-snapshot", "QuickBoot"
        ])
        XCTAssertFalse(args.contains("-http-proxy"))
    }

    func testBuildArgumentsForClashProxyMode() {
        var config = RuntimeConfig.default
        config.network = .clash(port: 7890)
        let args = EmulatorController.buildArguments(for: config)

        guard let proxyFlagIndex = args.firstIndex(of: "-http-proxy") else {
            return XCTFail("Expected -http-proxy flag for Clash mode")
        }
        XCTAssertEqual(args[proxyFlagIndex + 1], "http://10.0.2.2:7890")
    }

    func testBuildArgumentsForCustomProxyAndNoSnapshot() {
        var config = RuntimeConfig.default
        config.network = .custom(host: "192.168.1.20", port: 8888)
        config.vm.snapshotName = nil

        let args = EmulatorController.buildArguments(for: config)

        guard let proxyFlagIndex = args.firstIndex(of: "-http-proxy") else {
            return XCTFail("Expected -http-proxy flag for custom proxy mode")
        }
        XCTAssertEqual(args[proxyFlagIndex + 1], "http://192.168.1.20:8888")
        XCTAssertFalse(args.contains("-snapshot"))
    }

    func testAdbArgumentsWithAndWithoutSerial() {
        XCTAssertEqual(
            EmulatorController.adbArguments(serial: nil, command: ["wait-for-device"]),
            ["wait-for-device"]
        )
        XCTAssertEqual(
            EmulatorController.adbArguments(serial: "emulator-5554", command: ["shell", "getprop", "sys.boot_completed"]),
            ["-s", "emulator-5554", "shell", "getprop", "sys.boot_completed"]
        )
    }

    func testAndroidKeyCodesAndArguments() {
        XCTAssertEqual(AndroidKeyCode.back.rawValue, 4)
        XCTAssertEqual(AndroidKeyCode.home.rawValue, 3)
        XCTAssertEqual(AndroidKeyCode.appSwitch.rawValue, 187)
        XCTAssertEqual(
            EmulatorController.adbArguments(serial: nil, command: ["shell", "input", "keyevent", String(AndroidKeyCode.back.rawValue)]),
            ["shell", "input", "keyevent", "4"]
        )
    }

    func testShouldAllowBackPreventsRootExitButAllowsDialogsAndSubActivities() {
        let rootWindowDump = """
        WINDOW MANAGER WINDOWS (dumpsys window windows)
          Window #0 Window{abc u0 com.langlicai.portfolio/com.langlicai.portfolio.MainActivity}:
            mDisplayId=0
          mCurrentFocus=Window{abc u0 com.langlicai.portfolio/com.langlicai.portfolio.MainActivity}
        """
        XCTAssertFalse(EmulatorController.shouldAllowBack(dumpsysWindowOutput: rootWindowDump))

        let dialogWindowDump = """
        WINDOW MANAGER WINDOWS (dumpsys window windows)
          Window #0 Window{def u0 com.langlicai.portfolio/com.langlicai.portfolio.MainActivity}:
          Window #1 Window{abc u0 com.langlicai.portfolio/com.langlicai.portfolio.MainActivity}:
          mCurrentFocus=Window{def u0 com.langlicai.portfolio/com.langlicai.portfolio.MainActivity}
        """
        XCTAssertTrue(EmulatorController.shouldAllowBack(dumpsysWindowOutput: dialogWindowDump))

        let subActivityDump = """
        WINDOW MANAGER WINDOWS (dumpsys window windows)
          Window #0 Window{ghi u0 com.langlicai.portfolio/com.langlicai.portfolio.NewsReaderActivity}:
          mCurrentFocus=Window{ghi u0 com.langlicai.portfolio/com.langlicai.portfolio.NewsReaderActivity}
        """
        XCTAssertTrue(EmulatorController.shouldAllowBack(dumpsysWindowOutput: subActivityDump))
    }

    func testParseOnlineEmulatorSerials() {
        let output = """
        List of devices attached
        emulator-5554\tdevice
        emulator-5556\toffline
        R3CN90ABCDE\tdevice
        emulator-5558\tdevice
        """
        XCTAssertEqual(
            EmulatorController.parseOnlineEmulatorSerials(adbDevicesOutput: output),
            ["emulator-5554", "emulator-5558"]
        )
    }
}
