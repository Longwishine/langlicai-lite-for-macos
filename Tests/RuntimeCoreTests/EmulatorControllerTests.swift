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

    func testAndroid14VirtualDisplayRootMainActivityLightAndDarkBlockBack() {
        for activity in ["MainActivityLight", "MainActivityDark"] {
            let dump = """
            Display: mDisplayId=0
              mCurrentFocus=null
              mFocusedApp=null
            Display: mDisplayId=6
              mCurrentFocus=Window{1111111 u0 com.langlicai.portfolio/com.langlicai.portfolio.\(activity)}
              mFocusedApp=ActivityRecord{aaaa u0 com.langlicai.portfolio/.\(activity) t12}
            ---WINDOWS---
            WINDOW MANAGER WINDOWS (dumpsys window windows)
              mTopFocusedDisplayId=6
              Window #0 Window{1111111 u0 com.langlicai.portfolio/com.langlicai.portfolio.\(activity)}:
                mDisplayId=6
                mViewVisibility=0x0 mHasSurface=true isOnScreen=true isVisible=true
                mAttrs={(0,0)(fillxfill) sim={adjust=resize} ty=BASE_APPLICATION fmt=OPAQUE}
              Window #1 Window{9999999 u0 com.android.launcher3/com.android.launcher3.Launcher}:
                mDisplayId=0
                mViewVisibility=0x0 mHasSurface=true isOnScreen=true isVisible=true
                mAttrs={(0,0)(fillxfill) ty=BASE_APPLICATION}
            """
            let decision = EmulatorController.evaluateBackSafety(dumpsysWindowOutput: dump)
            XCTAssertFalse(decision.allow, "\(activity) root should block Back")
            XCTAssertEqual(decision.targetDisplayId, 6)
            XCTAssertTrue(EmulatorController.isTargetPackageFocusedOrVisible(dumpsysOutput: dump))
        }
    }

    func testAndroid14VirtualDisplayModalApplicationWindowAllowsBack() {
        let modalDump = """
        Display: mDisplayId=0
          mCurrentFocus=null
        Display: mDisplayId=6
          mCurrentFocus=Window{2222222 u0 com.langlicai.portfolio/com.langlicai.portfolio.MainActivityLight}
          mFocusedApp=ActivityRecord{aaaa u0 com.langlicai.portfolio/.MainActivityLight t12}
        ---WINDOWS---
        WINDOW MANAGER WINDOWS (dumpsys window windows)
          mTopFocusedDisplayId=6
          Window #0 Window{2222222 u0 com.langlicai.portfolio/com.langlicai.portfolio.MainActivityLight}:
            mDisplayId=6
            mViewVisibility=0x0 mHasSurface=true isOnScreen=true isVisible=true
            mAttrs={(0,0)(fillxfill) ty=APPLICATION fmt=TRANSLUCENT}
          Window #1 Window{1111111 u0 com.langlicai.portfolio/com.langlicai.portfolio.MainActivityLight}:
            mDisplayId=6
            mViewVisibility=0x0 mHasSurface=true isOnScreen=true isVisible=true
            mAttrs={(0,0)(fillxfill) ty=BASE_APPLICATION fmt=OPAQUE}
        """
        let decision = EmulatorController.evaluateBackSafety(dumpsysWindowOutput: modalDump)
        XCTAssertTrue(decision.allow)
        XCTAssertEqual(decision.targetDisplayId, 6)
    }

    func testMissingFocusOrLauncherFocusFailsClosed() {
        // dumpsys window windows 缺少 mCurrentFocus= 时必须 fail-closed
        let windowsOnlyNoFocus = """
        WINDOW MANAGER WINDOWS (dumpsys window windows)
          mTopFocusedDisplayId=6
          Window #0 Window{1111111 u0 com.langlicai.portfolio/com.langlicai.portfolio.MainActivityLight}:
            mDisplayId=6
            mViewVisibility=0x0 mHasSurface=true isOnScreen=true isVisible=true
            mAttrs={(0,0)(fillxfill) ty=BASE_APPLICATION}
        """
        XCTAssertFalse(EmulatorController.shouldAllowBack(dumpsysWindowOutput: windowsOnlyNoFocus))

        // Display 6 焦点为 null 时必须 fail-closed
        let nullFocusDump = """
        Display: mDisplayId=6
          mCurrentFocus=null
        ---WINDOWS---
          mTopFocusedDisplayId=6
        """
        XCTAssertFalse(EmulatorController.shouldAllowBack(dumpsysWindowOutput: nullFocusDump))

        // Launcher 桌面时必须拦截，且 isTargetPackageFocusedOrVisible 为 false
        let launcherDump = """
        Display: mDisplayId=6
          mCurrentFocus=Window{9999 u0 com.android.launcher3/com.android.launcher3.Launcher}
        ---WINDOWS---
          mTopFocusedDisplayId=6
          Window #0 Window{9999 u0 com.android.launcher3/com.android.launcher3.Launcher}:
            mDisplayId=6
            mViewVisibility=0x0 mHasSurface=true isOnScreen=true isVisible=true
            mAttrs={(0,0)(fillxfill) ty=BASE_APPLICATION}
        """
        XCTAssertFalse(EmulatorController.shouldAllowBack(dumpsysWindowOutput: launcherDump))
        XCTAssertFalse(EmulatorController.isTargetPackageFocusedOrVisible(dumpsysOutput: launcherDump))
    }

    func testParseOverrideDensityFromDumpsysDisplay() {
        let dumpsysDisplay = """
        Logical Display: mDisplayId=0
          mOverrideDisplayInfo=DisplayInfo{"Built-in Screen", displayId 0, real 1080 x 2400, density 420 (420.0 x 420.0) dpi}
        Logical Display: mDisplayId=3
          mBaseDisplayInfo=DisplayInfo{"scrcpy", displayId 3, real 1856 x 2160, density 410 (410.0 x 410.0) dpi}
          mOverrideDisplayInfo=DisplayInfo{"scrcpy", displayId 3, real 1856 x 2160, density 374 (374.0 x 374.0) dpi}
        """
        XCTAssertEqual(EmulatorController.parseOverrideDensity(dumpsysDisplayOutput: dumpsysDisplay, displayId: 3), 374)
        XCTAssertEqual(EmulatorController.parseOverrideDensity(dumpsysDisplayOutput: dumpsysDisplay, displayId: 0), 420)
        XCTAssertNil(EmulatorController.parseOverrideDensity(dumpsysDisplayOutput: dumpsysDisplay, displayId: 9))
    }

    func testSetVirtualDisplayDensityRejectsDisplayZero() async {
        let controller = EmulatorController()
        do {
            try await controller.setVirtualDisplayDensity(adbPath: "/usr/bin/true", displayId: 0, dpi: 374)
            XCTFail("Expected commandFailed when attempting to modify display #0")
        } catch let error as EmulatorError {
            guard case .commandFailed = error else {
                return XCTFail("Expected commandFailed, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSelectTargetEmulatorSerialHitsOnlyTargetAVDAmongMultipleDevices() {
        let mixedCandidates: [(serial: String, avdName: String?)] = [
            (serial: "R3CN90ABCDE", avdName: "LangLiCaiRuntime"), // 物理机序列号不应命中
            (serial: "emulator-5554", avdName: "Pixel_8_API_34"),
            (serial: "emulator-5556", avdName: "LangLiCaiRuntime"),
            (serial: "emulator-5558", avdName: nil)
        ]
        XCTAssertEqual(
            EmulatorController.selectTargetEmulatorSerial(candidates: mixedCandidates, expectedAVDName: "LangLiCaiRuntime"),
            "emulator-5556"
        )

        let noTargetCandidates: [(serial: String, avdName: String?)] = [
            (serial: "emulator-5554", avdName: "OtherAVD"),
            (serial: "R3CN90ABCDE", avdName: nil)
        ]
        XCTAssertNil(
            EmulatorController.selectTargetEmulatorSerial(candidates: noTargetCandidates, expectedAVDName: "LangLiCaiRuntime")
        )
    }

    func testParseUniqueRootTaskIdFromAmStackList() {
        let stackOutput = """
        RootTask id=1 bounds=[0,0][1080,2400] displayId=0 userId=0
          taskId=1: com.android.launcher3/com.android.launcher3.Launcher bounds=[0,0][1080,2400]
        RootTask id=13 bounds=[0,0][1600,1200] displayId=0 userId=0
          taskId=13: com.langlicai.portfolio/com.langlicai.portfolio.MainActivityLight bounds=[0,0][1600,1200]
        """
        XCTAssertEqual(EmulatorController.parseUniqueRootTaskId(amStackListOutput: stackOutput), 13)

        let noMatch = """
        RootTask id=1 bounds=[0,0][1080,2400] displayId=0 userId=0
          taskId=1: com.android.launcher3/com.android.launcher3.Launcher bounds=[0,0][1080,2400]
        """
        XCTAssertNil(EmulatorController.parseUniqueRootTaskId(amStackListOutput: noMatch))

        let ambiguous = """
        RootTask id=13 bounds=[0,0][1600,1200] displayId=0 userId=0
          taskId=13: com.langlicai.portfolio/com.langlicai.portfolio.MainActivityLight
        RootTask id=14 bounds=[0,0][1600,1200] displayId=2 userId=0
          taskId=14: com.langlicai.portfolio/com.langlicai.portfolio.MainActivityDark
        """
        XCTAssertNil(EmulatorController.parseUniqueRootTaskId(amStackListOutput: ambiguous))
    }

    func testParseLatestScrcpyDisplayIdFromDumpsysDisplay() {
        let dumpsysDisplay = """
        Logical Display: mDisplayId=0
          mBaseDisplayInfo=DisplayInfo{"Built-in Screen", displayId 0, real 1080 x 2400}
        Logical Display: mDisplayId=3
          mBaseDisplayInfo=DisplayInfo{"scrcpy", displayId 3, real 1600 x 1200, density 300}
        """
        XCTAssertEqual(EmulatorController.parseLatestScrcpyDisplayId(dumpsysDisplayOutput: dumpsysDisplay), 3)
    }

    func testIsADBDaemonStartupError() {
        XCTAssertTrue(EmulatorController.isADBDaemonStartupError("ADB server didn't ACK\ncould not install *smartsocket* listener: Address already in use"))
        XCTAssertTrue(EmulatorController.isADBDaemonStartupError("* failed to start daemon\nerror: cannot connect to daemon"))
        XCTAssertFalse(EmulatorController.isADBDaemonStartupError("error: device 'emulator-5554' not found"))
    }
}
