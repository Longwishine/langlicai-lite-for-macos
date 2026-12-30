import AppKit
import Foundation
import RuntimeCore
import SwiftUI
import UniformTypeIdentifiers

enum RuntimeLifecycleState: Equatable {
    case idle
    case starting
    case running
    case mirrorDisconnected(String)
    case sleeping
    case error(String)

    /// Android 沙箱是否存活（包含投屏断开但沙箱仍在后台运行的状态）
    var isActive: Bool {
        switch self {
        case .running, .mirrorDisconnected, .sleeping: return true
        case .idle, .starting, .error: return false
        }
    }

    var isMirroringDisconnected: Bool {
        if case .mirrorDisconnected = self { return true }
        return false
    }

    var badgeText: String {
        switch self {
        case .idle: return "空闲"
        case .starting: return "启动中"
        case .running: return "运行中"
        case .mirrorDisconnected: return "投屏断开"
        case .sleeping: return "休眠"
        case .error: return "异常"
        }
    }
}

@MainActor
final class RuntimeViewModel: ObservableObject {
    @Published var config: RuntimeConfig
    @Published var lifecycleState: RuntimeLifecycleState = .idle
    @Published var statusMessage: String = "等待启动沙箱"
    @Published var toolchainStatus: ToolchainStatus = ToolchainLocator.detect()
    @Published var isEmulatorAlive: Bool = false
    @Published var isTargetAPKInstalled: Bool = true
    @Published var mirroringPhase: ScrcpyConnectionPhase = .idle
    @Published var isReconnectingMirror: Bool = false

    @Published var installedVersion: InstalledAppVersion?
    @Published var latestRelease: ReleaseInfo?
    @Published var inAppHotUpdateAuthorized: Bool = false
    @Published var isCheckingUpdate: Bool = false
    @Published var isUpgrading: Bool = false
    @Published var isRunningSetup: Bool = false

    @Published var consoleLogs: [String] = []
    @Published var lastScreenshotURL: URL?

    @Published var deepSeekAPIKey: String
    @Published var deepSeekModel: String
    @Published var isDiagnosing: Bool = false
    @Published var aiDiagnosisReport: RuntimeDiagnosisReport?
    @Published var aiDiagnosisError: String?
    @Published var showAISettingsSheet: Bool = false
    @Published var showAIDiagnosisSheet: Bool = false
    @Published var showLocalAPKImporter: Bool = false
    @Published var isLiveResizingSandbox: Bool = false

    static let apkAllowedContentTypes: [UTType] = {
        var types: [UTType] = []
        if let apkPublic = UTType("public.archive.apk") {
            types.append(apkPublic)
        }
        if let apkExt = UTType(filenameExtension: "apk") {
            types.append(apkExt)
        }
        types.append(.zip)
        types.append(.data)
        return types
    }()

    private let emulatorController = EmulatorController()
    private let scrcpyController = ScrcpyController()
    private let nativeClient = ScrcpyNativeClient()
    private let navHUDController = SandboxNavHUDController()
    private var hasAppeared = false
    private var relaunchTask: Task<Void, Never>?
    private var relaunchGeneration: UInt64 = 0

    private static let configDefaultsKey = "com.longwishine.langlicai.runtime.config.v3"
    private static let deepSeekKeyDefaultsKey = "com.longwishine.langlicai.runtime.deepseek.apikey.v1"
    private static let deepSeekModelDefaultsKey = "com.longwishine.langlicai.runtime.deepseek.model.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.configDefaultsKey),
           let decoded = try? JSONDecoder().decode(RuntimeConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = .default
        }
        self.deepSeekAPIKey = UserDefaults.standard.string(forKey: Self.deepSeekKeyDefaultsKey) ?? ""
        self.deepSeekModel = UserDefaults.standard.string(forKey: Self.deepSeekModelDefaultsKey) ?? RuntimeAIDiagnostician.defaultModel
    }

    // MARK: - 计算属性

    var networkMode: NetworkMode { config.network }
    var scaleMode: WindowScaleMode { config.display.scaleMode }
    var windowGeometry: WindowGeometry { config.display.windowGeometry }

    var installedVersionText: String? {
        installedVersion?.versionName
    }

    var latestVersionText: String? {
        latestRelease?.latest
    }

    var hasUpdateAvailable: Bool {
        guard let latestRelease else { return false }
        return HotUpdateEngine.isUpdateAvailable(installed: installedVersion, latest: latestRelease)
    }

    // MARK: - 生命周期入口

    func onAppear() async {
        guard !hasAppeared else { return }
        hasAppeared = true
        refreshToolchain()
        appendLog("[Host] 工具链探测完成：ARM64=\(toolchainStatus.isArm64Host), AVDs=\(toolchainStatus.existingAVDs.joined(separator: ", "))")

        if config.hotUpdate.autoCheckOnLaunch {
            await checkForUpdates()
        }
    }

    func refreshToolchain() {
        toolchainStatus = ToolchainLocator.detect()
    }

    // MARK: - 沙箱启停与休眠

    func startOrRestartRuntime() async {
        relaunchTask?.cancel()
        relaunchTask = nil

        if lifecycleState.isActive || isEmulatorAlive {
            await stopRuntime()
        }

        refreshToolchain()
        guard let emulatorPath = toolchainStatus.emulatorPath,
              let adbPath = toolchainStatus.adbPath,
              let scrcpyPath = toolchainStatus.scrcpyPath else {
            let missing = toolchainStatus.missingTools.joined(separator: ", ")
            let msg = "缺少运行时依赖: \(missing.isEmpty ? "请先初始化环境" : missing)"
            isEmulatorAlive = false
            lifecycleState = .error(msg)
            statusMessage = msg
            appendLog("[Error] \(msg)")
            return
        }

        lifecycleState = .starting
        statusMessage = "正在启动 Android 14 无头沙箱…"
        appendLog("[Emulator] 启动 AVD=\(config.vm.avdName), cores=\(config.vm.cores), memory=\(config.vm.memoryMB)MB, network=\(config.network.description)")

        do {
            let outcome = try await emulatorController.start(
                emulatorPath: emulatorPath,
                adbPath: adbPath,
                config: config,
                onOutput: { [weak self] line in
                    Task { @MainActor [weak self] in
                        self?.appendLog("[Emulator] \(line)")
                    }
                }
            )
            isEmulatorAlive = true
            let serial = await emulatorController.activeSerial
            if case .reusedExisting(let reusedSerial) = outcome {
                appendLog("[Emulator] 检测到已在运行的 AVD (\(reusedSerial))，直接复用，不启动第二个模拟器")
            }

            // 检查目标 APK 是否已安装（缺 APK 时不得报就绪并呈现系统桌面）
            let pkgInstalled = await emulatorController.isPackageInstalled(
                adbPath: adbPath,
                package: config.targetPackage,
                serial: serial
            )
            isTargetAPKInstalled = pkgInstalled
            guard pkgInstalled else {
                let msg = "沙箱内尚未安装浪理财Lite (\(config.targetPackage))，请点击「安装最新版 APK」或选择本地 APK 安装到当前 AVD"
                lifecycleState = .mirrorDisconnected(msg)
                statusMessage = "未安装浪理财Lite APK"
                appendLog("[Warning] \(msg)")
                return
            }

            let adbEnvironment = await emulatorController.adbEnvironment

            // 预授权应用内 .llpatch 增量热升级
            if config.hotUpdate.allowInAppOverlayUpdate {
                do {
                    try await HotUpdateEngine.ensureInAppHotUpdatePermission(
                        adbPath: adbPath,
                        serial: serial,
                        package: config.targetPackage,
                        environment: adbEnvironment
                    )
                    inAppHotUpdateAuthorized = true
                    appendLog("[HotUpdate] 已预授权 REQUEST_INSTALL_PACKAGES (.llpatch 就绪)")
                } catch {
                    inAppHotUpdateAuthorized = false
                    appendLog("[HotUpdate] 预授权失败（可在运行后重试）: \(error.localizedDescription)")
                }
            }

            // 查询沙箱内已安装版本
            installedVersion = try? await HotUpdateEngine.queryInstalledVersion(
                adbPath: adbPath,
                serial: serial,
                package: config.targetPackage,
                environment: adbEnvironment
            )
            if let installedVersion {
                appendLog("[HotUpdate] 沙箱内应用版本: \(installedVersion.versionName) (\(installedVersion.versionCode))")
            }

            // 启动原生单窗口渲染（先绑定渲染视图，再有界等待首帧并确认目标应用已在虚拟屏上）
            statusMessage = "正在连接画面并等待首帧…"
            do {
                try await launchNativeDisplayWindow(adbPath: adbPath, scrcpyPath: scrcpyPath)
                lifecycleState = .running
                statusMessage = "运行中 · \(config.network.description)"
                appendLog("[Runtime] 浪理财Lite 运行时已就绪")
            } catch {
                let alive = await emulatorController.checkAlive(adbPath: adbPath)
                isEmulatorAlive = alive
                let msg = error.localizedDescription
                if alive {
                    lifecycleState = .mirrorDisconnected(msg)
                    statusMessage = "投屏连接失败（Android 沙箱仍在运行）"
                } else {
                    navHUDController.close()
                    await nativeClient.stopAsync()
                    lifecycleState = .error(msg)
                    statusMessage = "启动失败"
                }
                appendLog("[Error] \(msg)")
            }
        } catch {
            navHUDController.close()
            await nativeClient.stopAsync()
            isEmulatorAlive = await emulatorController.checkAlive(adbPath: adbPath)
            let msg = error.localizedDescription
            lifecycleState = isEmulatorAlive ? .mirrorDisconnected(msg) : .error(msg)
            statusMessage = isEmulatorAlive ? "投屏连接失败（Android 沙箱仍在运行）" : "启动失败"
            appendLog("[Error] \(msg)")
        }
    }

    private func launchNativeDisplayWindow(adbPath: String, scrcpyPath: String) async throws {
        let activeSerial = await emulatorController.activeSerial
        let pkgInstalled = await emulatorController.isPackageInstalled(
            adbPath: adbPath,
            package: config.targetPackage,
            serial: activeSerial
        )
        isTargetAPKInstalled = pkgInstalled
        guard pkgInstalled else {
            throw ScrcpyNativeClient.ClientError.firstFrameFailed("沙箱内未安装浪理财Lite (\(config.targetPackage))，无法投屏")
        }

        if let serverPath = toolchainStatus.scrcpyServerPath {
            let serverVersion = toolchainStatus.scrcpyVersion ?? "5.2"
            nativeClient.onPhaseChanged = { [weak self] phase in
                Task { @MainActor [weak self] in
                    self?.mirroringPhase = phase
                }
            }
            nativeClient.onDisconnected = { [weak self] reason in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard !self.isLiveResizingSandbox,
                          !self.isReconnectingMirror,
                          self.lifecycleState != .idle else { return }

                    let msg = reason ?? "视频流连接已断开"
                    let alive = await self.emulatorController.checkAlive(adbPath: adbPath)
                    self.isEmulatorAlive = alive
                    self.mirroringPhase = .idle
                    if alive {
                        self.lifecycleState = .mirrorDisconnected(msg)
                        self.statusMessage = "投屏已断开（Android 沙箱仍在运行）"
                    } else {
                        self.lifecycleState = .error(msg)
                        self.statusMessage = "Android 沙箱已退出"
                    }
                    self.appendLog("[Error] \(msg)")
                }
            }

            // 1. 先绑定原生渲染窗口与回调，确保首帧到达时立即可显示
            navHUDController.show(client: nativeClient, viewModel: self)

            // 2. 启动 scrcpy-server（若存在保留任务则迁回新虚拟屏，否则全新拉起）并有界等待当前会话的首个可显示帧
            let adbEnvironment = await emulatorController.adbEnvironment
            let launchOutcome = try await nativeClient.start(
                adbPath: adbPath,
                scrcpyServerPath: serverPath,
                serverVersion: serverVersion,
                config: config,
                serial: activeSerial,
                environment: adbEnvironment,
                onLog: { [weak self] line in
                    Task { @MainActor [weak self] in
                        self?.appendLog("[scrcpy-server] \(line)")
                    }
                }
            )
            switch launchOutcome {
            case .migratedExistingTask(let rootTaskId, let displayId):
                appendLog("[scrcpy] 已将现有任务 (rootTaskId=\(rootTaskId)) 迁回新虚拟屏 #\(displayId)（保留当前页，未发 TYPE_START_APP 重建）")
            case .launchedFresh:
                appendLog("[scrcpy] 未检测到可迁移现有任务（或迁移失败），已通过 TYPE_START_APP 正常拉起应用")
            }

            // 3. 确认目标应用已实际显示在投屏虚拟屏上（而非停留在系统桌面）
            let visible = await emulatorController.verifyTargetPackageVisible(
                adbPath: adbPath,
                package: config.targetPackage,
                serial: activeSerial,
                timeout: 4.0
            )
            guard visible else {
                await nativeClient.stopAsync()
                throw ScrcpyNativeClient.ClientError.firstFrameFailed("虚拟屏未检测到浪理财Lite 窗口（当前可能为系统桌面）")
            }
        } else {
            try await scrcpyController.start(
                scrcpyPath: scrcpyPath,
                adbPath: adbPath,
                config: config,
                borderless: false,
                adaptiveResolution: false,
                onOutput: { [weak self] line in
                    Task { @MainActor [weak self] in
                        self?.appendLog("[scrcpy] \(line)")
                    }
                }
            )
            try? await Task.sleep(for: .milliseconds(1200))
            guard await scrcpyController.isRunning else {
                throw ScrcpyError.launchFailed("投屏窗口启动后意外退出，请检查控制台日志或点击「重连投屏」")
            }
        }
    }

    func stopRuntime() async {
        relaunchTask?.cancel()
        relaunchTask = nil
        relaunchGeneration &+= 1
        isReconnectingMirror = false
        isLiveResizingSandbox = false
        statusMessage = "正在停止沙箱…"
        navHUDController.close()
        await nativeClient.stopAsync()
        await scrcpyController.stop()
        await emulatorController.stop(adbPath: toolchainStatus.adbPath)
        isEmulatorAlive = false
        mirroringPhase = .idle
        lifecycleState = .idle
        statusMessage = "已停止"
        appendLog("[Runtime] 沙箱与投屏已停止")
    }

    func closeSandboxWindowOnly() async {
        relaunchTask?.cancel()
        relaunchTask = nil
        navHUDController.close()
        await nativeClient.stopAsync()
        await scrcpyController.stop()
        mirroringPhase = .idle
        if isEmulatorAlive || lifecycleState.isActive {
            lifecycleState = .mirrorDisconnected("独立窗口已关闭（Android 沙箱仍在后台运行）")
            statusMessage = "独立窗口已关闭（沙箱后台运行中）"
        }
        appendLog("[scrcpy] 已关闭独立沙盒窗口")
    }

    func pauseForSleep() async {
        guard let adbPath = toolchainStatus.adbPath else { return }
        do {
            try await emulatorController.pauseForSleep(adbPath: adbPath)
            lifecycleState = .sleeping
            statusMessage = "已休眠挂起"
            appendLog("[Emulator] 已执行 avd pause 休眠挂起")
        } catch {
            appendLog("[Error] 休眠挂起失败: \(error.localizedDescription)")
        }
    }

    func resumeFromWake() async {
        guard let adbPath = toolchainStatus.adbPath else { return }
        do {
            try await emulatorController.resumeFromWake(adbPath: adbPath)
            lifecycleState = .running
            statusMessage = "运行中 · \(config.network.description)"
            appendLog("[Emulator] 已从休眠唤醒恢复")
        } catch {
            appendLog("[Error] 唤醒恢复失败: \(error.localizedDescription)")
        }
    }

    /// 只替换当前投屏会话，不启动第二个模拟器；串行防并发重连
    func relaunchScrcpyWindow() async {
        relaunchTask?.cancel()
        relaunchGeneration &+= 1
        let gen = relaunchGeneration

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performSerializedRelaunch(generation: gen)
        }
        relaunchTask = task
        await task.value
    }

    private func performSerializedRelaunch(generation: UInt64) async {
        guard let adbPath = toolchainStatus.adbPath,
              let scrcpyPath = toolchainStatus.scrcpyPath else { return }
        guard generation == relaunchGeneration else { return }

        isReconnectingMirror = true
        defer {
            if generation == relaunchGeneration {
                isReconnectingMirror = false
            }
        }

        do {
            statusMessage = "正在重连投屏…"
            await nativeClient.stopAsync()
            await scrcpyController.stop()
            guard !Task.isCancelled, generation == relaunchGeneration else { return }

            try await launchNativeDisplayWindow(adbPath: adbPath, scrcpyPath: scrcpyPath)
            guard !Task.isCancelled, generation == relaunchGeneration else { return }

            isEmulatorAlive = true
            lifecycleState = .running
            statusMessage = "运行中 · \(config.network.description)"
            appendLog("[scrcpy] 已按 \(Int(windowGeometry.width))×\(Int(windowGeometry.height)) (\(config.display.width)×\(config.display.height)/\(config.display.dpi)dpi) 重连投屏")
        } catch is CancellationError {
            return
        } catch {
            guard generation == relaunchGeneration else { return }
            let alive = await emulatorController.checkAlive(adbPath: adbPath)
            isEmulatorAlive = alive
            let msg = error.localizedDescription
            lifecycleState = alive ? .mirrorDisconnected(msg) : .error(msg)
            statusMessage = alive ? "投屏连接失败（Android 沙箱仍在运行）" : "Android 沙箱已退出"
            appendLog("[Error] 重连投屏失败: \(msg)")
        }
    }

    func beginLiveResize() {
        relaunchTask?.cancel()
        relaunchTask = nil
        relaunchGeneration &+= 1
        guard !isLiveResizingSandbox else { return }
        isLiveResizingSandbox = true
        appendLog("[Window] 开始调整窗口尺寸，已冻结画面（保持当前虚拟屏与页面）…")
    }

    static func unifiedDisplayPixels(
        windowWidth: Double,
        windowHeight: Double,
        backingScale: Double = 2.0
    ) -> (width: Int, height: Int) {
        let scale = max(2.0, min(2.0, backingScale))
        let rawPxW = Int((windowWidth * scale).rounded())
        let rawPxH = Int((windowHeight * scale).rounded())
        return ScrcpyNativeClient.normalizedDisplaySize(
            width: rawPxW,
            height: rawPxH,
            minShortSide: 640,
            maxLongSide: 1920
        )
    }

    func endLiveResize(windowSize: CGSize, windowOrigin: CGPoint, backingScale: CGFloat) {
        isLiveResizingSandbox = false
        let w = max(WindowGeometry.minimumWidth, Double(windowSize.width.rounded()))
        let h = max(WindowGeometry.minimumHeight, Double(windowSize.height.rounded()))
        let normalized = Self.unifiedDisplayPixels(
            windowWidth: w,
            windowHeight: h,
            backingScale: Double(backingScale)
        )
        let pxW = normalized.width
        let pxH = normalized.height

        var updated = config
        updated.display.windowGeometry = WindowGeometry(
            width: w,
            height: h,
            x: Double(windowOrigin.x),
            y: Double(windowOrigin.y)
        )
        updated.display.width = pxW
        updated.display.height = pxH
        config = updated
        persistConfig()

        if nativeClient.resizeDisplay(width: pxW, height: pxH) {
            appendLog("[Window] 松手已同步虚拟屏 TYPE_RESIZE_DISPLAY(21) -> \(Int(w))×\(Int(h))pt (\(pxW)×\(pxH)px / \(updated.display.dpi)dpi)")
        } else if isEmulatorAlive || lifecycleState.isActive {
            appendLog("[Window] 调整完成，当前未在运行中，按 \(pxW)×\(pxH)/\(updated.display.dpi)dpi 重连投屏…")
            Task { await relaunchScrcpyWindow() }
        }
    }

    func applyHotDisplaySettings(
        windowWidth: Double,
        windowHeight: Double,
        displayWidth: Int? = nil,
        displayHeight: Int? = nil,
        dpi: Int
    ) async {
        let oldDPI = config.display.dpi
        var updated = config
        let clampedW = max(WindowGeometry.minimumWidth, windowWidth)
        let clampedH = max(WindowGeometry.minimumHeight, windowHeight)
        updated.display.windowGeometry = WindowGeometry(
            width: clampedW,
            height: clampedH,
            x: config.display.windowGeometry.x,
            y: config.display.windowGeometry.y
        )
        let normalized: (width: Int, height: Int)
        if let displayWidth, let displayHeight {
            normalized = ScrcpyNativeClient.normalizedDisplaySize(width: displayWidth, height: displayHeight, minShortSide: 640, maxLongSide: 2880)
        } else {
            let scale = Double(NSScreen.main?.backingScaleFactor ?? 2.0)
            normalized = Self.unifiedDisplayPixels(windowWidth: clampedW, windowHeight: clampedH, backingScale: scale)
        }
        updated.display.width = normalized.width
        updated.display.height = normalized.height
        updated.display.dpi = max(120, min(640, dpi))
        config = updated
        persistConfig()
        navHUDController.resizeWindow(to: NSSize(width: clampedW, height: clampedH))
        appendLog("[Window] 更新独立窗口参数: \(Int(clampedW))×\(Int(clampedH)) · \(updated.display.width)×\(updated.display.height)/\(updated.display.dpi)dpi")

        if nativeClient.resizeDisplay(width: updated.display.width, height: updated.display.height) {
            if updated.display.dpi != oldDPI, let adbPath = toolchainStatus.adbPath {
                let serial = await emulatorController.activeSerial
                if let displayId = await emulatorController.resolveVirtualDisplayId(
                    adbPath: adbPath,
                    package: config.targetPackage,
                    serial: serial
                ), displayId > 0 {
                    do {
                        let actualDensity = try await emulatorController.setVirtualDisplayDensity(
                            adbPath: adbPath,
                            displayId: displayId,
                            dpi: updated.display.dpi,
                            serial: serial
                        )
                        appendLog("[Window] 已通过 TYPE_RESIZE_DISPLAY(21) + wm density \(updated.display.dpi) -d \(displayId) 同屏热生效（DisplayInfo density=\(actualDensity.map(String.init) ?? "已下发")，保留当前页与任务）")
                        return
                    } catch {
                        appendLog("[Warning] 虚拟屏 #\(displayId) wm density 设置失败，回退重建流: \(error.localizedDescription)")
                    }
                } else {
                    appendLog("[Warning] 未定位到非 0 虚拟屏 displayId，回退重建显示流以应用新 PPI")
                }
            } else {
                appendLog("[Window] PPI 未变化，已通过 TYPE_RESIZE_DISPLAY(21) 原位热调整宽高")
                return
            }
        }
        if isEmulatorAlive || lifecycleState.isActive {
            await relaunchScrcpyWindow()
        }
    }

    func sendSafeBack() async {
        if nativeClient.phase == .running {
            nativeClient.sendKeyPress(keyCode: 4)
            return
        }
        guard let adbPath = toolchainStatus.adbPath else {
            appendLog("[Error] 无法发送返回：未检测到 adb")
            return
        }
        do {
            let serial = await emulatorController.activeSerial
            let displayId = await emulatorController.resolveVirtualDisplayId(
                adbPath: adbPath,
                package: config.targetPackage,
                serial: serial
            )
            try await emulatorController.sendKeyEvent(
                .back,
                adbPath: adbPath,
                displayId: displayId,
                serial: serial
            )
        } catch {
            appendLog("[Error] 发送返回键失败: \(error.localizedDescription)")
        }
    }

    func sendAndroidKey(_ key: AndroidKeyCode) async {
        if key == .back {
            await sendSafeBack()
            return
        }
        guard let adbPath = toolchainStatus.adbPath else {
            appendLog("[Error] 无法发送按键 \(key.displayName)：未检测到 adb")
            return
        }
        do {
            try await emulatorController.sendKeyEvent(key, adbPath: adbPath)
        } catch {
            appendLog("[Error] 发送按键 \(key.displayName) 失败: \(error.localizedDescription)")
        }
    }

    // MARK: - 网络与窗口无极调节

    func setNetworkMode(_ mode: NetworkMode) {
        config.network = mode
        persistConfig()
        appendLog("[Network] 网络模式切换为: \(mode.description)")
        if lifecycleState == .running {
            statusMessage = "网络配置已更新，重启沙箱生效"
        }
    }

    func setScaleMode(_ mode: WindowScaleMode) {
        config.display.scaleMode = mode
        config.display.windowGeometry = config.display.windowGeometry.normalized(for: mode)
        persistConfig()
        appendLog("[Window] 缩放模式切换为: \(mode.displayName)")
    }

    var alwaysOnTop: Bool { config.display.alwaysOnTop }

    func toggleAlwaysOnTop() async {
        config.display.alwaysOnTop.toggle()
        persistConfig()
        navHUDController.updateAlwaysOnTop(config.display.alwaysOnTop)
        appendLog("[Window] 独立沙盒窗口置顶: \(config.display.alwaysOnTop ? "已开启" : "已关闭")")
        if lifecycleState == .running && toolchainStatus.scrcpyServerPath == nil {
            await relaunchScrcpyWindow()
        }
    }

    func updateWindowGeometry(_ geometry: WindowGeometry) {
        let normalized = geometry.normalized(for: scaleMode)
        guard config.display.windowGeometry != normalized else { return }
        config.display.windowGeometry = normalized
        persistConfig()
    }

    // MARK: - 双通道热升级

    func checkForUpdates() async {
        guard !isCheckingUpdate else { return }
        isCheckingUpdate = true
        defer { isCheckingUpdate = false }

        do {
            let release = try await HotUpdateEngine.fetchLatestReleaseInfo(
                manifestURL: config.hotUpdate.releaseManifestURL,
                proxy: config.network.proxyAddress
            )
            latestRelease = release
            appendLog("[HotUpdate] GitHub 最新版本: \(release.latest) (tag: \(release.tag))")

            if let adbPath = toolchainStatus.adbPath, lifecycleState.isActive {
                let serial = await emulatorController.activeSerial
                let adbEnvironment = await emulatorController.adbEnvironment
                installedVersion = try? await HotUpdateEngine.queryInstalledVersion(
                    adbPath: adbPath,
                    serial: serial,
                    package: config.targetPackage,
                    environment: adbEnvironment
                )
            }
        } catch {
            appendLog("[HotUpdate] 检查更新失败: \(error.localizedDescription)")
        }
    }

    func reauthorizeInAppHotUpdate() async {
        guard let adbPath = toolchainStatus.adbPath else { return }
        do {
            let serial = await emulatorController.activeSerial
            let adbEnvironment = await emulatorController.adbEnvironment
            try await HotUpdateEngine.ensureInAppHotUpdatePermission(
                adbPath: adbPath,
                serial: serial,
                package: config.targetPackage,
                environment: adbEnvironment
            )
            inAppHotUpdateAuthorized = true
            appendLog("[HotUpdate] 已重新授予 REQUEST_INSTALL_PACKAGES")
        } catch {
            appendLog("[HotUpdate] 授权失败: \(error.localizedDescription)")
        }
    }

    func performSilentUpgrade() async {
        guard let adbPath = toolchainStatus.adbPath else { return }
        guard !isUpgrading else { return }
        isUpgrading = true
        defer { isUpgrading = false }

        do {
            if latestRelease == nil {
                latestRelease = try await HotUpdateEngine.fetchLatestReleaseInfo(
                    manifestURL: config.hotUpdate.releaseManifestURL,
                    proxy: config.network.proxyAddress
                )
            }
            guard let release = latestRelease else { return }
            let serial = await emulatorController.activeSerial
            let adbEnvironment = await emulatorController.adbEnvironment

            appendLog("[HotUpdate] 开始安装/升级浪理财Lite 至 \(release.latest)（目标 AVD: \(serial ?? "default")，保留 SQLite 账本与登录态）…")
            try await HotUpdateEngine.performHostSilentUpgrade(
                adbPath: adbPath,
                serial: serial,
                apkURL: release.apkURL,
                package: config.targetPackage,
                ensureHotUpdatePermission: config.hotUpdate.allowInAppOverlayUpdate,
                proxy: config.network.proxyAddress,
                environment: adbEnvironment
            )
            inAppHotUpdateAuthorized = config.hotUpdate.allowInAppOverlayUpdate
            isTargetAPKInstalled = await emulatorController.isPackageInstalled(
                adbPath: adbPath,
                package: config.targetPackage,
                serial: serial
            )
            installedVersion = try? await HotUpdateEngine.queryInstalledVersion(
                adbPath: adbPath,
                serial: serial,
                package: config.targetPackage,
                environment: adbEnvironment
            )
            appendLog("[HotUpdate] 安装/升级完成！当前版本: \(installedVersion?.versionName ?? release.latest)")

            if isTargetAPKInstalled && isEmulatorAlive && lifecycleState.isMirroringDisconnected {
                await relaunchScrcpyWindow()
            }
        } catch {
            appendLog("[Error] 安装/升级失败: \(error.localizedDescription)")
        }
    }

    func openLocalAPKImporter() {
        guard toolchainStatus.adbPath != nil, !isUpgrading else { return }
        showLocalAPKImporter = true
    }

    func handleLocalAPKImportFailure(_ error: Error) {
        let message = "选择本地 APK 失败: \(error.localizedDescription)"
        statusMessage = message
        appendLog("[Error] \(message)")
    }

    func installLocalAPK(from apkURL: URL) async {
        guard let adbPath = toolchainStatus.adbPath else { return }
        guard !isUpgrading else { return }

        guard apkURL.pathExtension.lowercased() == "apk" else {
            appendLog("[Error] 所选文件不是 .apk 安装包: \(apkURL.lastPathComponent)")
            return
        }

        let didStartAccess = apkURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                apkURL.stopAccessingSecurityScopedResource()
            }
        }

        isUpgrading = true
        defer { isUpgrading = false }

        do {
            let serial = await emulatorController.activeSerial
            let adbEnvironment = await emulatorController.adbEnvironment
            appendLog("[HotUpdate] 正在安装本地 APK 到目标 AVD (\(serial ?? "default")): \(apkURL.lastPathComponent)…")
            let args = EmulatorController.adbArguments(
                serial: serial,
                command: ["install", "-r", "-d", apkURL.path]
            )
            let result = try await ProcessRunner.run(executable: adbPath, arguments: args, environment: adbEnvironment, timeout: 120)
            guard result.succeeded else {
                let detail = result.stderr.isEmpty ? result.stdout : result.stderr
                throw HotUpdateError.installFailed(detail)
            }
            if config.hotUpdate.allowInAppOverlayUpdate {
                try? await HotUpdateEngine.ensureInAppHotUpdatePermission(
                    adbPath: adbPath,
                    serial: serial,
                    package: config.targetPackage,
                    environment: adbEnvironment
                )
            }
            isTargetAPKInstalled = await emulatorController.isPackageInstalled(
                adbPath: adbPath,
                package: config.targetPackage,
                serial: serial
            )
            guard isTargetAPKInstalled else {
                throw HotUpdateError.installFailed("adb install 返回成功，但目标 AVD 中仍未检测到 \(config.targetPackage)")
            }
            installedVersion = try? await HotUpdateEngine.queryInstalledVersion(
                adbPath: adbPath,
                serial: serial,
                package: config.targetPackage,
                environment: adbEnvironment
            )
            appendLog("[HotUpdate] 本地 APK 安装完成！当前版本: \(installedVersion?.versionName ?? "已安装")")

            if isEmulatorAlive && lifecycleState.isMirroringDisconnected {
                await relaunchScrcpyWindow()
            }
        } catch {
            appendLog("[Error] 本地 APK 安装失败: \(error.localizedDescription)")
        }
    }

    // MARK: - 截屏与环境初始化

    func captureScreenshot() async {
        guard let adbPath = toolchainStatus.adbPath else { return }
        let picturesDir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
        let targetDir = picturesDir.appendingPathComponent("LangLiCaiLite", isDirectory: true)
        try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "LangLiCai-\(formatter.string(from: Date())).png"
        let localURL = targetDir.appendingPathComponent(filename)
        let remotePath = "/sdcard/Download/\(filename)"

        do {
            let serial = await emulatorController.activeSerial
            let adbEnvironment = await emulatorController.adbEnvironment
            _ = try await ProcessRunner.run(
                executable: adbPath,
                arguments: EmulatorController.adbArguments(serial: serial, command: ["shell", "screencap", "-p", remotePath]),
                environment: adbEnvironment,
                timeout: 15
            )
            let pullResult = try await ProcessRunner.run(
                executable: adbPath,
                arguments: EmulatorController.adbArguments(serial: serial, command: ["pull", remotePath, localURL.path]),
                environment: adbEnvironment,
                timeout: 15
            )
            _ = try? await ProcessRunner.run(
                executable: adbPath,
                arguments: EmulatorController.adbArguments(serial: serial, command: ["shell", "rm", "-f", remotePath]),
                environment: adbEnvironment,
                timeout: 10
            )

            if pullResult.succeeded && FileManager.default.fileExists(atPath: localURL.path) {
                lastScreenshotURL = localURL
                appendLog("[Stage] 截屏已保存: \(localURL.path)")
            } else {
                appendLog("[Error] 截屏拉取失败: \(pullResult.stderr)")
            }
        } catch {
            appendLog("[Error] 截屏失败: \(error.localizedDescription)")
        }
    }

    func runSetupScript() async {
        guard !isRunningSetup else { return }
        guard let scriptPath = resolveSetupScriptPath() else {
            appendLog("[Error] 未找到 scripts/setup-runtime.sh")
            return
        }

        isRunningSetup = true
        defer {
            isRunningSetup = false
            refreshToolchain()
        }

        var args = [scriptPath, "--auto-install"]
        var env = ProcessInfo.processInfo.environment
        if let hostProxy = hostProxyAddress() {
            let proxyValue = "\(hostProxy.host):\(hostProxy.port)"
            args.append(contentsOf: ["--proxy", proxyValue])
            env["http_proxy"] = "http://\(proxyValue)"
            env["https_proxy"] = "http://\(proxyValue)"
            env["HTTP_PROXY"] = "http://\(proxyValue)"
            env["HTTPS_PROXY"] = "http://\(proxyValue)"
            appendLog("[Setup] 已透传宿主机代理: \(proxyValue)")
        }

        statusMessage = "正在初始化 Android Runtime 环境…"
        appendLog("[Setup] 开始执行 \(scriptPath) --auto-install …")
        do {
            let result = try await ProcessRunner.run(
                executable: "/bin/bash",
                arguments: args,
                environment: env,
                timeout: 1800,
                onStdoutLine: { [weak self] line in
                    Task { @MainActor [weak self] in
                        self?.appendLog("[Setup] \(line)")
                    }
                },
                onStderrLine: { [weak self] line in
                    Task { @MainActor [weak self] in
                        self?.appendLog("[Setup] \(line)")
                    }
                }
            )
            if result.succeeded {
                statusMessage = "环境初始化完成"
            } else {
                statusMessage = "环境初始化失败 (exit=\(result.exitCode))，请查看日志"
            }
            appendLog("[Setup] 执行完成 (exitCode=\(result.exitCode))")
        } catch {
            statusMessage = "环境初始化失败: \(error.localizedDescription)"
            appendLog("[Error] setup-runtime.sh 执行失败: \(error.localizedDescription)")
        }
    }

    // MARK: - AI 日志诊断 (DeepSeek)

    var hasDeepSeekAPIKey: Bool {
        !deepSeekAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func saveDeepSeekSettings(apiKey: String, model: String) {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        deepSeekAPIKey = trimmedKey
        deepSeekModel = trimmedModel.isEmpty ? RuntimeAIDiagnostician.defaultModel : trimmedModel
        UserDefaults.standard.set(deepSeekAPIKey, forKey: Self.deepSeekKeyDefaultsKey)
        UserDefaults.standard.set(deepSeekModel, forKey: Self.deepSeekModelDefaultsKey)
        aiDiagnosisError = nil
        appendLog("[AI] 已更新 DeepSeek 配置 (模型: \(deepSeekModel), Key=\(trimmedKey.isEmpty ? "未配置" : "已保存"))")
    }

    func runAIDiagnosis(question: String? = nil) async {
        guard !isDiagnosing else { return }
        if !hasDeepSeekAPIKey {
            showAISettingsSheet = true
            return
        }

        isDiagnosing = true
        aiDiagnosisError = nil
        showAIDiagnosisSheet = true
        defer { isDiagnosing = false }

        let context = RuntimeDiagnosticContext(
            lifecycleDescription: lifecycleState.badgeText,
            statusMessage: statusMessage,
            toolchain: .init(from: toolchainStatus),
            config: config,
            recentLogs: consoleLogs,
            userQuestion: question
        )

        appendLog("[AI] 正在调用 DeepSeek (\(deepSeekModel)) 分析最近 \(min(consoleLogs.count, 120)) 条日志…")
        do {
            let report = try await RuntimeAIDiagnostician.diagnose(
                apiKey: deepSeekAPIKey,
                context: context,
                model: deepSeekModel
            )
            aiDiagnosisReport = report
            appendLog("[AI] 诊断完成 (tokens: in=\(report.promptTokens ?? 0), out=\(report.completionTokens ?? 0))")
        } catch {
            aiDiagnosisError = error.localizedDescription
            appendLog("[Error] AI 诊断失败: \(error.localizedDescription)")
        }
    }

    private func hostProxyAddress() -> (host: String, port: Int)? {
        switch config.network {
        case .direct:
            return nil
        case .clash(let port):
            return ("127.0.0.1", port)
        case .custom(let host, let port):
            let resolvedHost = host == "10.0.2.2" ? "127.0.0.1" : host
            return (resolvedHost, port)
        }
    }

    func copySetupCommand() {
        let proxySuffix: String
        if let hostProxy = hostProxyAddress() {
            proxySuffix = " --proxy \(hostProxy.host):\(hostProxy.port)"
        } else {
            proxySuffix = ""
        }
        let scriptPath = resolveSetupScriptPath() ?? "./scripts/setup-runtime.sh"
        let command = "bash \"\(scriptPath)\" --auto-install\(proxySuffix)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        appendLog("[Host] 已复制初始化命令到剪贴板: \(command)")
    }

    func openConsoleApp() {
        let consoleURL = URL(fileURLWithPath: "/System/Applications/Utilities/Console.app")
        NSWorkspace.shared.open(consoleURL)
    }

    func copyLogs() {
        let content = consoleLogs.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content, forType: .string)
    }

    func clearLogs() {
        consoleLogs.removeAll()
    }

    // MARK: - 私有辅助

    private func appendLog(_ line: String) {
        let timestamp = Self.logTimestampFormatter.string(from: Date())
        consoleLogs.append("[\(timestamp)] \(line)")
        if consoleLogs.count > 400 {
            consoleLogs.removeFirst(consoleLogs.count - 400)
        }
        RuntimeLog.info(RuntimeLog.host, line)
    }

    private func persistConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.configDefaultsKey)
        }
    }

    private func resolveSetupScriptPath() -> String? {
        if let bundled = Bundle.main.url(forResource: "setup-runtime", withExtension: "sh")?.path,
           FileManager.default.isExecutableFile(atPath: bundled) {
            return bundled
        }
        let cwdPath = FileManager.default.currentDirectoryPath + "/scripts/setup-runtime.sh"
        if FileManager.default.fileExists(atPath: cwdPath) {
            return cwdPath
        }
        return nil
    }

    private static let logTimestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}
