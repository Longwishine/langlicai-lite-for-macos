import Foundation

/// 模拟器控制错误
public enum EmulatorError: Error, LocalizedError, Sendable, Equatable {
    case alreadyRunning
    case notRunning
    case bootTimedOut(seconds: TimeInterval)
    case commandFailed(command: String, message: String)

    public var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            return "Android 模拟器已在运行中"
        case .notRunning:
            return "Android 模拟器未运行"
        case .bootTimedOut(let seconds):
            return "Android 模拟器启动超时 (\(Int(seconds))s)"
        case .commandFailed(let command, let message):
            return "模拟器命令执行失败 (\(command)): \(message)"
        }
    }
}

/// 无窗口 ARM64 Android 14 AVD 生命周期控制器
public actor EmulatorController {
    private var managedProcess: ManagedProcess?
    public private(set) var activeSerial: String?
    public private(set) var isPaused: Bool = false

    public enum StartOutcome: Sendable, Equatable {
        case launchedNew
        case reusedExisting(serial: String)
    }

    public var isRunning: Bool {
        managedProcess?.isRunning ?? false
    }

    public init() {}

    /// 从 `adb devices` 输出中解析在线的 emulator-* 序列号
    public static func parseOnlineEmulatorSerials(adbDevicesOutput: String) -> [String] {
        adbDevicesOutput
            .components(separatedBy: .newlines)
            .compactMap { line -> String? in
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, !trimmed.hasPrefix("List of devices") else { return nil }
                let parts = trimmed.split(whereSeparator: { $0.isWhitespace })
                guard parts.count >= 2, parts[1] == "device" else { return nil }
                let serial = String(parts[0])
                return serial.hasPrefix("emulator-") ? serial : nil
            }
    }

    /// 查找已在后台运行的同 AVD 模拟器，避免重复拉起第二个模拟器
    public func findRunningEmulatorSerial(adbPath: String, expectedAVDName: String) async -> String? {
        guard let devicesRes = try? await ProcessRunner.run(
            executable: adbPath,
            arguments: ["devices"],
            timeout: 8
        ), devicesRes.succeeded else {
            return nil
        }

        let serials = Self.parseOnlineEmulatorSerials(adbDevicesOutput: devicesRes.stdout)
        for serial in serials {
            if let nameRes = try? await ProcessRunner.run(
                executable: adbPath,
                arguments: ["-s", serial, "emu", "avd", "name"],
                timeout: 5
            ), nameRes.succeeded {
                let firstLine = nameRes.stdout
                    .components(separatedBy: .newlines)
                    .first?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if firstLine == expectedAVDName {
                    return serial
                }
            }
            if let propRes = try? await ProcessRunner.run(
                executable: adbPath,
                arguments: ["-s", serial, "shell", "getprop", "ro.boot.qemu.avd_name"],
                timeout: 5
            ), propRes.succeeded {
                let propName = propRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if propName == expectedAVDName {
                    return serial
                }
            }
        }
        return nil
    }

    /// 检查当前受管或复用的模拟器是否仍存活
    public func checkAlive(adbPath: String) async -> Bool {
        if let managedProcess, managedProcess.isRunning {
            return true
        }
        guard let serial = activeSerial else { return false }
        guard let res = try? await ProcessRunner.run(
            executable: adbPath,
            arguments: ["-s", serial, "get-state"],
            timeout: 5
        ) else {
            return false
        }
        return res.succeeded && res.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "device"
    }

    /// 拼装 emulator 启动参数（支持无窗口、GPU 直通、Clash/自定义代理与 Quick Boot 快照）
    public static func buildArguments(for config: RuntimeConfig) -> [String] {
        var args: [String] = [
            "-avd", config.vm.avdName
        ]

        if config.vm.headless {
            args.append("-no-window")
        }

        args.append(contentsOf: [
            "-no-audio",
            "-gpu", config.vm.gpuMode,
            "-cores", String(max(1, config.vm.cores)),
            "-memory", String(max(512, config.vm.memoryMB)),
            "-no-boot-anim"
        ])

        if let proxy = config.network.proxyAddress {
            args.append(contentsOf: ["-http-proxy", "http://\(proxy.host):\(proxy.port)"])
        }

        if let snapshot = config.vm.snapshotName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !snapshot.isEmpty {
            args.append(contentsOf: ["-snapshot", snapshot])
        }

        return args
    }

    /// 拼装带可选设备序列号的 adb 参数前缀
    public static func adbArguments(serial: String?, command: [String]) -> [String] {
        var args: [String] = []
        if let serial, !serial.isEmpty {
            args.append(contentsOf: ["-s", serial])
        }
        args.append(contentsOf: command)
        return args
    }

    /// 仅启动 emulator 进程，不阻塞等待系统启动完成
    public func launchProcess(
        emulatorPath: String,
        config: RuntimeConfig,
        serial: String? = nil,
        onOutput: (@Sendable (String) -> Void)? = nil
    ) throws {
        if let managedProcess, managedProcess.isRunning {
            throw EmulatorError.alreadyRunning
        }

        let arguments = Self.buildArguments(for: config)
        RuntimeLog.info(RuntimeLog.emulator, "Launching emulator: \(emulatorPath) \(arguments.joined(separator: " "))")

        let process = try ProcessRunner.start(
            executable: emulatorPath,
            arguments: arguments,
            onStdoutLine: onOutput,
            onStderrLine: onOutput
        )
        self.managedProcess = process
        self.activeSerial = serial
        self.isPaused = false
    }

    /// 启动无窗口 ARM64 Android 14 AVD（若同 AVD 已在运行则直接复用）并等待系统完全就绪
    @discardableResult
    public func start(
        emulatorPath: String,
        adbPath: String,
        config: RuntimeConfig,
        serial: String? = nil,
        bootTimeout: TimeInterval = 120,
        onOutput: (@Sendable (String) -> Void)? = nil
    ) async throws -> StartOutcome {
        if let managedProcess, managedProcess.isRunning {
            let targetSerial = serial ?? activeSerial
            try await waitForBootCompleted(adbPath: adbPath, serial: targetSerial, timeout: bootTimeout)
            return .reusedExisting(serial: targetSerial ?? "emulator-5554")
        }

        if let existingSerial = await findRunningEmulatorSerial(adbPath: adbPath, expectedAVDName: config.vm.avdName) {
            self.activeSerial = existingSerial
            self.isPaused = false
            RuntimeLog.info(RuntimeLog.emulator, "Reusing already-running AVD \(config.vm.avdName) on \(existingSerial)")
            try await waitForBootCompleted(adbPath: adbPath, serial: existingSerial, timeout: bootTimeout)
            return .reusedExisting(serial: existingSerial)
        }

        try launchProcess(emulatorPath: emulatorPath, config: config, serial: serial, onOutput: onOutput)

        do {
            try await waitForDevice(adbPath: adbPath, serial: serial, timeout: min(60, bootTimeout))
            try await waitForBootCompleted(adbPath: adbPath, serial: serial, timeout: bootTimeout)
            return .launchedNew
        } catch {
            await stop(adbPath: adbPath, serial: serial)
            throw error
        }
    }

    /// 等待 ADB 识别到设备在线 (`adb wait-for-device`)
    public func waitForDevice(
        adbPath: String,
        serial: String? = nil,
        timeout: TimeInterval = 60
    ) async throws {
        let args = Self.adbArguments(serial: serial ?? activeSerial, command: ["wait-for-device"])
        let result = try await ProcessRunner.run(
            executable: adbPath,
            arguments: args,
            timeout: timeout
        )
        guard result.succeeded else {
            throw EmulatorError.commandFailed(
                command: "adb wait-for-device",
                message: result.stderr
            )
        }
    }

    /// 检查 Android 系统是否完成启动 (`sys.boot_completed == 1`)
    public func isBootCompleted(adbPath: String, serial: String? = nil) async throws -> Bool {
        let args = Self.adbArguments(
            serial: serial ?? activeSerial,
            command: ["shell", "getprop", "sys.boot_completed"]
        )
        let result = try await ProcessRunner.run(
            executable: adbPath,
            arguments: args,
            timeout: 10
        )
        guard result.succeeded else {
            return false
        }
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "1"
    }

    /// 轮询等待直到 `sys.boot_completed == 1`
    public func waitForBootCompleted(
        adbPath: String,
        serial: String? = nil,
        timeout: TimeInterval = 120,
        pollInterval: TimeInterval = 1.0
    ) async throws {
        let deadline = Date().addingTimeInterval(max(1, timeout))
        let sleepNs = UInt64(max(0.2, pollInterval) * 1_000_000_000)

        while Date() < deadline {
            try Task.checkCancellation()
            if let managedProcess, !managedProcess.isRunning {
                throw EmulatorError.commandFailed(
                    command: "emulator",
                    message: "模拟器进程在启动完成前意外退出"
                )
            }
            if try await isBootCompleted(adbPath: adbPath, serial: serial) {
                RuntimeLog.info(RuntimeLog.emulator, "Android boot completed (sys.boot_completed == 1)")
                return
            }
            try await Task.sleep(nanoseconds: sleepNs)
        }

        throw EmulatorError.bootTimedOut(seconds: timeout)
    }

    /// 宿主休眠前挂起模拟器虚拟 CPU (`adb emu avd pause`)
    public func pauseForSleep(adbPath: String, serial: String? = nil) async throws {
        let args = Self.adbArguments(serial: serial ?? activeSerial, command: ["emu", "avd", "pause"])
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, timeout: 15)
        guard result.succeeded else {
            throw EmulatorError.commandFailed(command: "adb emu avd pause", message: result.stderr)
        }
        isPaused = true
        RuntimeLog.info(RuntimeLog.emulator, "Emulator paused for host sleep")
    }

    /// 宿主唤醒后恢复模拟器运行 (`adb emu avd resume`)
    public func resumeFromWake(adbPath: String, serial: String? = nil) async throws {
        let args = Self.adbArguments(serial: serial ?? activeSerial, command: ["emu", "avd", "resume"])
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, timeout: 15)
        guard result.succeeded else {
            throw EmulatorError.commandFailed(command: "adb emu avd resume", message: result.stderr)
        }
        isPaused = false
        RuntimeLog.info(RuntimeLog.emulator, "Emulator resumed from host wake")
    }

    /// 保存 Quick Boot 快照
    public func saveSnapshot(adbPath: String, name: String, serial: String? = nil) async throws {
        let args = Self.adbArguments(serial: serial ?? activeSerial, command: ["emu", "avd", "snapshot", "save", name])
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, timeout: 30)
        guard result.succeeded else {
            throw EmulatorError.commandFailed(command: "adb emu avd snapshot save \(name)", message: result.stderr)
        }
    }

    /// 停止模拟器（优先尝试 `adb emu kill`，随后优雅终止进程）
    public func stop(adbPath: String? = nil, serial: String? = nil, gracePeriod: TimeInterval = 5.0) async {
        if let adbPath {
            let args = Self.adbArguments(serial: serial ?? activeSerial, command: ["emu", "kill"])
            _ = try? await ProcessRunner.run(executable: adbPath, arguments: args, timeout: 5)
        }

        if let managedProcess {
            await managedProcess.terminateGracefully(gracePeriod: gracePeriod)
        }
        self.managedProcess = nil
        self.activeSerial = nil
        self.isPaused = false
        RuntimeLog.info(RuntimeLog.emulator, "Emulator stopped")
    }

    /// 注入 Android 系统导航键事件（返回 / 主页 / 多任务等）
    public func sendKeyEvent(_ keyCode: AndroidKeyCode, adbPath: String, serial: String? = nil) async throws {
        let args = Self.adbArguments(
            serial: serial ?? activeSerial,
            command: ["shell", "input", "keyevent", String(keyCode.rawValue)]
        )
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, timeout: 10)
        guard result.succeeded else {
            throw EmulatorError.commandFailed(
                command: "adb shell input keyevent \(keyCode.rawValue)",
                message: result.stderr
            )
        }
        RuntimeLog.info(RuntimeLog.adb, "Injected Android keyevent: \(keyCode.displayName) (\(keyCode.rawValue))")
    }

    /// 安全返回：当检测到处于根 MainActivity 且无弹窗/子页面（返回会退出应用）时，不执行点击
    /// 返回 true 表示已执行返回，false 表示拦截未执行
    @discardableResult
    public func sendSafeBackIfNotExiting(
        adbPath: String,
        package: String = "com.langlicai.portfolio",
        rootActivity: String = "MainActivity",
        serial: String? = nil
    ) async throws -> Bool {
        let dumpArgs = Self.adbArguments(
            serial: serial ?? activeSerial,
            command: ["shell", "dumpsys", "window", "windows"]
        )
        let result = try await ProcessRunner.run(executable: adbPath, arguments: dumpArgs, timeout: 8)
        if result.succeeded && !Self.shouldAllowBack(dumpsysWindowOutput: result.stdout, package: package, rootActivity: rootActivity) {
            RuntimeLog.info(RuntimeLog.adb, "Blocked Back keyevent: already at root \(package)/\(rootActivity)")
            return false
        }
        try await sendKeyEvent(.back, adbPath: adbPath, serial: serial)
        return true
    }

    /// 解析 `dumpsys window windows` 输出，判断当前按返回是否安全（不会退出应用）
    public static func shouldAllowBack(
        dumpsysWindowOutput: String,
        package: String = "com.langlicai.portfolio",
        rootActivity: String = "MainActivity"
    ) -> Bool {
        let lines = dumpsysWindowOutput.components(separatedBy: .newlines)
        let rootToken = "\(package)/\(package).\(rootActivity)"
        let shortRootToken = "\(package)/.\(rootActivity)"

        var currentFocusLine: String?
        var packageWindowCount = 0

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("mCurrentFocus=") {
                currentFocusLine = trimmed
            } else if trimmed.hasPrefix("Window #") && trimmed.contains(package) {
                packageWindowCount += 1
            }
        }

        // 若有多个窗口属于目标应用（如 Dialog / BottomSheet / PopupWindow / 子页面），允许返回
        if packageWindowCount > 1 {
            return true
        }

        // 若当前焦点不是根 MainActivity（例如子 Activity、系统安装器或软键盘），允许返回
        if let focus = currentFocusLine {
            if focus.contains(rootToken) || focus.contains(shortRootToken) {
                return false
            }
            return true
        }

        return true
    }
}

/// Android 原生三大金刚键与常用系统按键码
public enum AndroidKeyCode: Int, Sendable, CaseIterable {
    case home = 3
    case back = 4
    case appSwitch = 187

    public var displayName: String {
        switch self {
        case .back: return "返回"
        case .home: return "主页"
        case .appSwitch: return "多任务"
        }
    }
}
