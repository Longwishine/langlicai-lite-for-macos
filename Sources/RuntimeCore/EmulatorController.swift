import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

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
    public private(set) var adbServerPort: Int?

    public var adbEnvironment: [String: String]? {
        guard let adbServerPort else { return nil }
        var env = ProcessInfo.processInfo.environment
        env["ANDROID_ADB_SERVER_PORT"] = String(adbServerPort)
        return env
    }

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

    /// 从候选在线模拟器中严格按 AVD 名称筛选目标设备序列号（不误命中物理机或其他 AVD）
    public static func selectTargetEmulatorSerial(
        candidates: [(serial: String, avdName: String?)],
        expectedAVDName: String
    ) -> String? {
        candidates.first { candidate in
            candidate.serial.hasPrefix("emulator-") && candidate.avdName == expectedAVDName
        }?.serial
    }

    /// 查找已在后台运行的同 AVD 模拟器，避免重复拉起第二个模拟器
    public func findRunningEmulatorSerial(adbPath: String, expectedAVDName: String) async -> String? {
        guard let devicesRes = try? await ProcessRunner.run(
            executable: adbPath,
            arguments: ["devices"],
            environment: adbEnvironment,
            timeout: 8
        ), devicesRes.succeeded else {
            return nil
        }

        let serials = Self.parseOnlineEmulatorSerials(adbDevicesOutput: devicesRes.stdout)
        var candidates: [(serial: String, avdName: String?)] = []
        for serial in serials {
            var resolvedName: String?
            if let nameRes = try? await ProcessRunner.run(
                executable: adbPath,
                arguments: ["-s", serial, "emu", "avd", "name"],
                environment: adbEnvironment,
                timeout: 5
            ), nameRes.succeeded {
                let firstLine = nameRes.stdout
                    .components(separatedBy: .newlines)
                    .first?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !firstLine.isEmpty && firstLine != "OK" {
                    resolvedName = firstLine
                }
            }
            if resolvedName == nil,
               let propRes = try? await ProcessRunner.run(
                   executable: adbPath,
                   arguments: ["-s", serial, "shell", "getprop", "ro.boot.qemu.avd_name"],
                   environment: adbEnvironment,
                   timeout: 5
               ), propRes.succeeded {
                let propName = propRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if !propName.isEmpty {
                    resolvedName = propName
                }
            }
            candidates.append((serial: serial, avdName: resolvedName))
        }
        return Self.selectTargetEmulatorSerial(candidates: candidates, expectedAVDName: expectedAVDName)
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
            environment: adbEnvironment,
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
            environment: adbEnvironment,
            onStdoutLine: onOutput,
            onStderrLine: onOutput
        )
        self.managedProcess = process
        self.activeSerial = serial
        self.isPaused = false
    }

    /// 判断是否是 ADB daemon 启动或端口 5037 冲突导致的瞬时/端口占用错误
    public static func isADBDaemonStartupError(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("address already in use")
            || lower.contains("adb server didn't ack")
            || lower.contains("cannot connect to daemon")
            || lower.contains("could not install *smartsocket* listener")
    }

    /// 分配一个当前可用的本地 TCP 端口作为独立 ADB server 备用端口
    private static func allocateFreeTCPPort() -> Int? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(0).bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0 else { return nil }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRes = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                getsockname(fd, sockPtr, &len)
            }
        }
        guard nameRes == 0 else { return nil }
        let port = Int(UInt16(bigEndian: boundAddr.sin_port))
        return (1...65535).contains(port) ? port : nil
    }

    /// 确保 ADB daemon 可用；若默认 5037 端口卡死或被占用，尝试重启并在必要时切换到独立 ADB 端口
    public func ensureADBServerReady(adbPath: String) async {
        // 1. 先检查当前端口（默认 5037 或已切换的备用端口）是否可正常启动/响应
        if let startRes = try? await ProcessRunner.run(
            executable: adbPath,
            arguments: ["start-server"],
            environment: adbEnvironment,
            timeout: 10
        ), startRes.succeeded {
            return
        }

        // 2. 再探测 `adb devices`（避免并发启动时 start-server 刚结束而实际已就绪）
        if let devRes = try? await ProcessRunner.run(
            executable: adbPath,
            arguments: ["devices"],
            environment: adbEnvironment,
            timeout: 6
        ), devRes.succeeded {
            return
        }

        // 3. 尝试 kill-server 后重新拉起
        RuntimeLog.warning(RuntimeLog.adb, "ADB daemon unresponsive on port \(adbServerPort ?? 5037), attempting kill-server + start-server")
        _ = try? await ProcessRunner.run(
            executable: adbPath,
            arguments: ["kill-server"],
            environment: adbEnvironment,
            timeout: 5
        )
        try? await Task.sleep(for: .milliseconds(300))

        if let retryRes = try? await ProcessRunner.run(
            executable: adbPath,
            arguments: ["start-server"],
            environment: adbEnvironment,
            timeout: 10
        ), retryRes.succeeded {
            return
        }

        // 4. 若 5037 仍被外部/僵尸进程死锁，切换到独立 ADB 端口以免阻塞整个启动流程
        if let freePort = Self.allocateFreeTCPPort() {
            self.adbServerPort = freePort
            RuntimeLog.warning(RuntimeLog.adb, "Default ADB port 5037 unavailable; switching runtime session to isolated ANDROID_ADB_SERVER_PORT=\(freePort)")
            _ = try? await ProcessRunner.run(
                executable: adbPath,
                arguments: ["start-server"],
                environment: adbEnvironment,
                timeout: 10
            )
        }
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
        await ensureADBServerReady(adbPath: adbPath)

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
            var resolvedSerial = serial ?? activeSerial
            if resolvedSerial == nil {
                resolvedSerial = await resolveLaunchedEmulatorSerial(
                    adbPath: adbPath,
                    expectedAVDName: config.vm.avdName,
                    timeout: min(15, bootTimeout)
                )
                if let resolvedSerial {
                    self.activeSerial = resolvedSerial
                    RuntimeLog.info(RuntimeLog.emulator, "Resolved launched AVD \(config.vm.avdName) serial -> \(resolvedSerial)")
                }
            }
            try await waitForBootCompleted(adbPath: adbPath, serial: resolvedSerial, timeout: bootTimeout)
            return .launchedNew
        } catch {
            await stop(adbPath: adbPath, serial: serial ?? activeSerial)
            throw error
        }
    }

    private func resolveLaunchedEmulatorSerial(
        adbPath: String,
        expectedAVDName: String,
        timeout: TimeInterval
    ) async -> String? {
        let deadline = Date().addingTimeInterval(max(1.0, timeout))
        while Date() < deadline {
            if let matched = await findRunningEmulatorSerial(adbPath: adbPath, expectedAVDName: expectedAVDName) {
                return matched
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }

    /// 等待 ADB 识别到设备在线 (`adb wait-for-device`)
    public func waitForDevice(
        adbPath: String,
        serial: String? = nil,
        timeout: TimeInterval = 60
    ) async throws {
        let args = Self.adbArguments(serial: serial ?? activeSerial, command: ["wait-for-device"])
        let deadline = Date().addingTimeInterval(max(5, timeout))
        var lastStderr = ""

        for attempt in 1...3 {
            let remaining = max(5, deadline.timeIntervalSinceNow)
            let result = try await ProcessRunner.run(
                executable: adbPath,
                arguments: args,
                environment: adbEnvironment,
                timeout: remaining
            )
            if result.succeeded {
                return
            }
            lastStderr = result.stderr
            if attempt < 3,
               Self.isADBDaemonStartupError(result.stderr),
               (managedProcess?.isRunning ?? true) {
                RuntimeLog.warning(RuntimeLog.adb, "adb wait-for-device hit daemon error on attempt \(attempt), recovering ADB server...")
                await ensureADBServerReady(adbPath: adbPath)
                try? await Task.sleep(for: .milliseconds(500))
                continue
            }
            break
        }

        throw EmulatorError.commandFailed(
            command: "adb wait-for-device",
            message: lastStderr
        )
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
            environment: adbEnvironment,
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
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, environment: adbEnvironment, timeout: 15)
        guard result.succeeded else {
            throw EmulatorError.commandFailed(command: "adb emu avd pause", message: result.stderr)
        }
        isPaused = true
        RuntimeLog.info(RuntimeLog.emulator, "Emulator paused for host sleep")
    }

    /// 宿主唤醒后恢复模拟器运行 (`adb emu avd resume`)
    public func resumeFromWake(adbPath: String, serial: String? = nil) async throws {
        let args = Self.adbArguments(serial: serial ?? activeSerial, command: ["emu", "avd", "resume"])
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, environment: adbEnvironment, timeout: 15)
        guard result.succeeded else {
            throw EmulatorError.commandFailed(command: "adb emu avd resume", message: result.stderr)
        }
        isPaused = false
        RuntimeLog.info(RuntimeLog.emulator, "Emulator resumed from host wake")
    }

    /// 保存 Quick Boot 快照
    public func saveSnapshot(adbPath: String, name: String, serial: String? = nil) async throws {
        let args = Self.adbArguments(serial: serial ?? activeSerial, command: ["emu", "avd", "snapshot", "save", name])
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, environment: adbEnvironment, timeout: 30)
        guard result.succeeded else {
            throw EmulatorError.commandFailed(command: "adb emu avd snapshot save \(name)", message: result.stderr)
        }
    }

    /// 停止模拟器（优先尝试 `adb emu kill`，随后优雅终止进程）
    public func stop(adbPath: String? = nil, serial: String? = nil, gracePeriod: TimeInterval = 5.0) async {
        if let adbPath {
            let args = Self.adbArguments(serial: serial ?? activeSerial, command: ["emu", "kill"])
            _ = try? await ProcessRunner.run(executable: adbPath, arguments: args, environment: adbEnvironment, timeout: 5)
        }

        if let managedProcess {
            await managedProcess.terminateGracefully(gracePeriod: gracePeriod)
        }
        self.managedProcess = nil
        self.activeSerial = nil
        self.isPaused = false
        RuntimeLog.info(RuntimeLog.emulator, "Emulator stopped")
    }

    /// 检查目标 APK 是否已安装在当前沙箱中
    public func isPackageInstalled(
        adbPath: String,
        package: String = "com.langlicai.portfolio",
        serial: String? = nil
    ) async -> Bool {
        let args = Self.adbArguments(
            serial: serial ?? activeSerial,
            command: ["shell", "pm", "path", package]
        )
        guard let result = try? await ProcessRunner.run(executable: adbPath, arguments: args, environment: adbEnvironment, timeout: 8),
              result.succeeded else {
            return false
        }
        return result.stdout.contains("package:")
    }

    /// 验证目标应用是否已实际显示/聚焦在投屏虚拟屏上（而非停留在 Android Launcher 桌面）
    public func verifyTargetPackageVisible(
        adbPath: String,
        package: String = "com.langlicai.portfolio",
        serial: String? = nil,
        timeout: TimeInterval = 5.0
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(max(0.5, timeout))
        let targetSerial = serial ?? activeSerial
        while Date() < deadline {
            if Task.isCancelled { return false }
            let dumpArgs = Self.adbArguments(
                serial: targetSerial,
                command: ["shell", "dumpsys window displays && echo '---WINDOWS---' && dumpsys window windows"]
            )
            if let result = try? await ProcessRunner.run(executable: adbPath, arguments: dumpArgs, environment: adbEnvironment, timeout: 8),
               result.succeeded,
               Self.isTargetPackageFocusedOrVisible(dumpsysOutput: result.stdout, package: package) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return false
    }

    /// 定位当前承载目标应用的非 0 虚拟屏 displayId（绝不返回主屏 0）
    public func resolveVirtualDisplayId(
        adbPath: String,
        package: String = "com.langlicai.portfolio",
        serial: String? = nil
    ) async -> Int? {
        let targetSerial = serial ?? activeSerial
        let dumpArgs = Self.adbArguments(
            serial: targetSerial,
            command: ["shell", "dumpsys window displays && echo '---WINDOWS---' && dumpsys window windows"]
        )
        guard let result = try? await ProcessRunner.run(executable: adbPath, arguments: dumpArgs, environment: adbEnvironment, timeout: 8),
              result.succeeded else {
            return nil
        }
        let parsed = Self.parseWindowDump(result.stdout)
        guard let dispId = Self.resolveTargetDisplayId(parsed: parsed, package: package), dispId > 0 else {
            return nil
        }
        return dispId
    }

    /// 仅对已确认的虚拟屏执行 `wm density <dpi> -d <displayId>`（禁止触碰 display #0），
    /// 并通过 `dumpsys display` 中的 `mOverrideDisplayInfo` 核对实际生效密度
    @discardableResult
    public func setVirtualDisplayDensity(
        adbPath: String,
        displayId: Int,
        dpi: Int,
        serial: String? = nil
    ) async throws -> Int? {
        guard displayId > 0 else {
            throw EmulatorError.commandFailed(
                command: "wm density",
                message: "拒绝修改主屏 display #0 的密度，仅允许操作 scrcpy 虚拟屏 (displayId=\(displayId))"
            )
        }
        let clampedDPI = max(120, min(640, dpi))
        let targetSerial = serial ?? activeSerial
        let args = Self.adbArguments(
            serial: targetSerial,
            command: ["shell", "wm", "density", String(clampedDPI), "-d", String(displayId)]
        )
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, environment: adbEnvironment, timeout: 8)
        guard result.succeeded else {
            throw EmulatorError.commandFailed(
                command: "adb shell wm density \(clampedDPI) -d \(displayId)",
                message: result.stderr
            )
        }

        // 通过 dumpsys display 核对 mOverrideDisplayInfo（避免 wm density 查询误报 Physical density 160）
        let dispArgs = Self.adbArguments(
            serial: targetSerial,
            command: ["shell", "dumpsys", "display"]
        )
        if let dispRes = try? await ProcessRunner.run(executable: adbPath, arguments: dispArgs, timeout: 8),
           dispRes.succeeded {
            let actual = Self.parseOverrideDensity(dumpsysDisplayOutput: dispRes.stdout, displayId: displayId)
            RuntimeLog.info(RuntimeLog.adb, "Virtual display #\(displayId) wm density -> \(clampedDPI) (mOverrideDisplayInfo density=\(actual.map(String.init) ?? "unknown"))")
            return actual
        }
        return nil
    }

    /// 从 `dumpsys display` 输出中解析指定 `displayId` 的 `mOverrideDisplayInfo` 实际 density
    public static func parseOverrideDensity(dumpsysDisplayOutput: String, displayId: Int) -> Int? {
        let lines = dumpsysDisplayOutput.components(separatedBy: .newlines)
        var inTargetDisplay = false
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("DisplayDeviceInfo") || trimmed.hasPrefix("Logical Display:") || trimmed.hasPrefix("Display ") {
                if let foundId = extractIntAttribute(named: "mDisplayId=", in: trimmed)
                    ?? parseDisplayHeaderId(trimmed) {
                    inTargetDisplay = (foundId == displayId)
                    continue
                }
            }
            if trimmed.hasPrefix("mDisplayId=") {
                if let foundId = extractIntAttribute(named: "mDisplayId=", in: trimmed) {
                    inTargetDisplay = (foundId == displayId)
                }
                continue
            }
            if inTargetDisplay && trimmed.contains("mOverrideDisplayInfo=") {
                if let density = extractIntAttribute(named: "density ", in: trimmed) {
                    return density
                }
            }
        }
        return nil
    }

    /// 从 `am stack list` 输出中解析唯一匹配目标包名的 `rootTaskId`（0 或 >1 个匹配均返回 nil）
    public static func parseUniqueRootTaskId(
        amStackListOutput: String,
        package: String = "com.langlicai.portfolio"
    ) -> Int? {
        var currentRootTaskId: Int?
        var matchedRootTaskIds: [Int] = []

        for rawLine in amStackListOutput.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("RootTask id=") || trimmed.hasPrefix("Stack id=") {
                if let id = extractIntAttribute(named: "id=", in: trimmed) {
                    currentRootTaskId = id
                }
                continue
            }
            if trimmed.contains("taskId=") && trimmed.contains("\(package)/") {
                if let rootId = currentRootTaskId {
                    if !matchedRootTaskIds.contains(rootId) {
                        matchedRootTaskIds.append(rootId)
                    }
                } else if let taskId = extractIntAttribute(named: "taskId=", in: trimmed),
                          !matchedRootTaskIds.contains(taskId) {
                    matchedRootTaskIds.append(taskId)
                }
            }
        }

        return matchedRootTaskIds.count == 1 ? matchedRootTaskIds[0] : nil
    }

    /// 从 `dumpsys display` 中解析最新活跃的 scrcpy 非 0 虚拟屏 displayId
    public static func parseLatestScrcpyDisplayId(dumpsysDisplayOutput: String) -> Int? {
        var currentDisplayId: Int?
        var scrcpyDisplayIds: [Int] = []

        for rawLine in dumpsysDisplayOutput.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Logical Display:") || trimmed.hasPrefix("Display ") {
                if let foundId = extractIntAttribute(named: "mDisplayId=", in: trimmed)
                    ?? parseDisplayHeaderId(trimmed) {
                    currentDisplayId = foundId
                    continue
                }
            }
            if trimmed.hasPrefix("mDisplayId=") {
                if let foundId = extractIntAttribute(named: "mDisplayId=", in: trimmed) {
                    currentDisplayId = foundId
                }
                continue
            }
            if let dispId = currentDisplayId, dispId > 0,
               (trimmed.contains("mBaseDisplayInfo=") || trimmed.contains("mOverrideDisplayInfo=")),
               trimmed.localizedCaseInsensitiveContains("\"scrcpy\"") {
                if !scrcpyDisplayIds.contains(dispId) {
                    scrcpyDisplayIds.append(dispId)
                }
            }
        }
        return scrcpyDisplayIds.max()
    }

    /// 在目标 AVD 上查询唯一匹配目标包名的现有任务 rootTaskId
    public static func findUniqueRootTaskId(
        adbPath: String,
        package: String = "com.langlicai.portfolio",
        serial: String? = nil,
        environment: [String: String]? = nil
    ) async -> Int? {
        let args = adbArguments(serial: serial, command: ["shell", "am", "stack", "list"])
        guard let result = try? await ProcessRunner.run(executable: adbPath, arguments: args, environment: environment, timeout: 8),
              result.succeeded else {
            return nil
        }
        return parseUniqueRootTaskId(amStackListOutput: result.stdout, package: package)
    }

    /// 在目标 AVD 上轮询定位新建的 scrcpy 虚拟屏 displayId（> 0）
    public static func resolveLatestScrcpyDisplayId(
        adbPath: String,
        serial: String? = nil,
        timeout: TimeInterval = 4.0,
        environment: [String: String]? = nil
    ) async -> Int? {
        let deadline = Date().addingTimeInterval(max(0.5, timeout))
        while Date() < deadline {
            if Task.isCancelled { return nil }
            let args = adbArguments(serial: serial, command: ["shell", "dumpsys", "display"])
            if let result = try? await ProcessRunner.run(executable: adbPath, arguments: args, environment: environment, timeout: 6),
               result.succeeded,
               let dispId = parseLatestScrcpyDisplayId(dumpsysDisplayOutput: result.stdout) {
                return dispId
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return nil
    }

    /// 将现有任务（rootTaskId）迁回已确认的新 scrcpy 虚拟屏（不重建 Activity）
    @discardableResult
    public static func moveTaskToDisplay(
        adbPath: String,
        rootTaskId: Int,
        displayId: Int,
        serial: String? = nil,
        environment: [String: String]? = nil
    ) async -> Bool {
        guard displayId > 0 else { return false }
        let args = adbArguments(
            serial: serial,
            command: ["shell", "am", "display", "move-stack", String(rootTaskId), String(displayId)]
        )
        guard let result = try? await ProcessRunner.run(executable: adbPath, arguments: args, environment: environment, timeout: 8) else {
            return false
        }
        return result.succeeded
    }

    /// 注入 Android 系统导航键事件（支持指定虚拟屏 displayId）
    public func sendKeyEvent(
        _ keyCode: AndroidKeyCode,
        adbPath: String,
        displayId: Int? = nil,
        serial: String? = nil
    ) async throws {
        var inputCmd = ["shell", "input"]
        if let displayId {
            inputCmd.append(contentsOf: ["-d", String(displayId)])
        }
        inputCmd.append(contentsOf: ["keyevent", String(keyCode.rawValue)])

        let args = Self.adbArguments(
            serial: serial ?? activeSerial,
            command: inputCmd
        )
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, environment: adbEnvironment, timeout: 10)
        guard result.succeeded else {
            throw EmulatorError.commandFailed(
                command: "adb \(inputCmd.joined(separator: " "))",
                message: result.stderr
            )
        }
        RuntimeLog.info(RuntimeLog.adb, "Injected Android keyevent: \(keyCode.displayName) (\(keyCode.rawValue)) displayId=\(displayId.map(String.init) ?? "default")")
    }

    /// 安全返回：在 Android 14 多屏环境下精确核对虚拟屏焦点与窗口栈，缺少焦点/取错屏/根页面均拦截不退出
    @discardableResult
    public func sendSafeBackIfNotExiting(
        adbPath: String,
        package: String = "com.langlicai.portfolio",
        rootActivity: String = "MainActivity",
        serial: String? = nil
    ) async throws -> Bool {
        let targetSerial = serial ?? activeSerial
        let dumpArgs = Self.adbArguments(
            serial: targetSerial,
            command: ["shell", "dumpsys window displays && echo '---WINDOWS---' && dumpsys window windows"]
        )
        let result = try await ProcessRunner.run(executable: adbPath, arguments: dumpArgs, environment: adbEnvironment, timeout: 8)
        guard result.succeeded else {
            RuntimeLog.info(RuntimeLog.adb, "Blocked Back keyevent: dumpsys failed (fail-closed)")
            return false
        }
        let decision = Self.evaluateBackSafety(
            dumpsysWindowOutput: result.stdout,
            package: package,
            rootActivity: rootActivity
        )
        guard decision.allow else {
            RuntimeLog.info(RuntimeLog.adb, "Blocked Back keyevent: \(decision.reason)")
            return false
        }
        try await sendKeyEvent(.back, adbPath: adbPath, displayId: decision.targetDisplayId, serial: targetSerial)
        return true
    }

    /// 判断目标应用是否已在投屏虚拟屏（或活跃屏幕）上获得焦点或可见（且非桌面 Launcher）
    public static func isTargetPackageFocusedOrVisible(
        dumpsysOutput: String,
        package: String = "com.langlicai.portfolio"
    ) -> Bool {
        let parsed = parseWindowDump(dumpsysOutput)
        // 优先检查非 0 虚拟屏
        let virtualDisplays = parsed.displays.filter { $0.displayId != 0 }
        for display in virtualDisplays {
            if let focus = display.currentFocus, !isNullFocus(focus), focus.contains(package) {
                return true
            }
            if let app = display.focusedApp, app.contains(package),
               let focus = display.currentFocus, !isLauncherFocus(focus) {
                return true
            }
        }
        // 回退检查可见窗口所在屏幕（包括虚拟屏或主屏）
        let visiblePkgWindows = parsed.windows.filter {
            $0.isVisible && !$0.isSplashScreen && $0.title.contains(package)
        }
        if let win = visiblePkgWindows.first(where: { ($0.displayId ?? 0) != 0 }) ?? visiblePkgWindows.first {
            if let displayId = win.displayId,
               let disp = parsed.displays.first(where: { $0.displayId == displayId }),
               let focus = disp.currentFocus,
               isLauncherFocus(focus) {
                return false
            }
            return true
        }
        // 兼容无 Display 块但有 mCurrentFocus 的输出
        if let focus = parsed.fallbackFocus, !isNullFocus(focus), focus.contains(package) {
            return true
        }
        return false
    }

    /// 解析 Android 14 `dumpsys window displays` + `dumpsys window windows` 输出，判断按返回是否安全
    /// 缺少焦点、取错屏（如 Launcher）或值不明确时一律 fail-closed（返回 false）
    public static func shouldAllowBack(
        dumpsysWindowOutput: String,
        package: String = "com.langlicai.portfolio",
        rootActivity: String = "MainActivity"
    ) -> Bool {
        evaluateBackSafety(
            dumpsysWindowOutput: dumpsysWindowOutput,
            package: package,
            rootActivity: rootActivity
        ).allow
    }

    public struct BackSafetyDecision: Sendable, Equatable {
        public let allow: Bool
        public let targetDisplayId: Int?
        public let reason: String
    }

    public static func evaluateBackSafety(
        dumpsysWindowOutput: String,
        package: String = "com.langlicai.portfolio",
        rootActivity: String = "MainActivity"
    ) -> BackSafetyDecision {
        let parsed = parseWindowDump(dumpsysWindowOutput)

        // 1. 确定目标应用所在的 displayId（优先 mTopFocusedDisplayId 及非 0 虚拟屏）
        let targetDisplayId = resolveTargetDisplayId(parsed: parsed, package: package)

        // 2. 确定目标屏幕上的焦点窗口（禁止跨屏误取 Display 0 的 Launcher 或 null）
        let focusLine: String?
        if let targetDisplayId,
           let disp = parsed.displays.first(where: { $0.displayId == targetDisplayId }) {
            focusLine = disp.currentFocus
        } else if parsed.displays.isEmpty {
            focusLine = parsed.fallbackFocus
        } else {
            // 有多屏记录但目标应用未在任何屏聚焦/可见
            return BackSafetyDecision(
                allow: false,
                targetDisplayId: targetDisplayId,
                reason: "未定位到目标应用所在的活跃屏幕或焦点（fail-closed）"
            )
        }

        guard let focus = focusLine, !isNullFocus(focus) else {
            return BackSafetyDecision(
                allow: false,
                targetDisplayId: targetDisplayId,
                reason: "当前屏幕缺少有效焦点 (mCurrentFocus=null/缺失)"
            )
        }

        if isLauncherFocus(focus) {
            return BackSafetyDecision(
                allow: false,
                targetDisplayId: targetDisplayId,
                reason: "当前焦点在系统桌面 Launcher，拦截返回防止误操作"
            )
        }

        // 3. 收集目标屏幕上的目标应用可见窗口
        let visiblePkgWindows = parsed.windows.filter { win in
            guard win.isVisible, !win.isSplashScreen, win.title.contains(package) else { return false }
            if let targetDisplayId, let winDisplayId = win.displayId {
                return winDisplayId == targetDisplayId
            }
            return true
        }

        // 若焦点在目标应用之外的系统浮窗/软键盘/安装器等（非 Launcher），允许返回
        if !focus.contains(package) {
            return BackSafetyDecision(
                allow: true,
                targetDisplayId: targetDisplayId,
                reason: "焦点位于子窗口/输入法/系统弹窗: \(focus)"
            )
        }

        // 4. 焦点在目标应用内部：检查是否处于子 Activity（非根 MainActivity / MainActivityLight / MainActivityDark）
        let isRootFocus = isRootActivityFocus(focus, package: package, rootActivity: rootActivity)
        if !isRootFocus {
            // 可能是子 Activity 或明确命名的弹层窗口（例如 PopupWindow:xxx）
            return BackSafetyDecision(
                allow: true,
                targetDisplayId: targetDisplayId,
                reason: "当前焦点为子页面或非根窗口: \(focus)"
            )
        }

        // 5. 焦点在根 MainActivity：仅当同屏存在多于 1 个可见应用窗口（弹层/Dialog/BottomSheet/PopupWindow）
        //    或焦点窗口本身属于子面板/弹窗类型时才允许返回
        if visiblePkgWindows.count > 1 {
            return BackSafetyDecision(
                allow: true,
                targetDisplayId: targetDisplayId,
                reason: "同屏检测到 \(visiblePkgWindows.count) 个可见应用窗口（存在弹层/弹窗）"
            )
        }

        if let focusedWindow = matchingWindow(forFocus: focus, in: visiblePkgWindows),
           focusedWindow.isOverlayOrPanelType {
            return BackSafetyDecision(
                allow: true,
                targetDisplayId: targetDisplayId,
                reason: "焦点窗口为弹窗/面板类型 (\(focusedWindow.windowType ?? "panel"))"
            )
        }

        return BackSafetyDecision(
            allow: false,
            targetDisplayId: targetDisplayId,
            reason: "已处于根 \(package)/\(rootActivity) 且无弹层，拦截返回防止退出"
        )
    }

    // MARK: - Android 14 dumpsys window 解析器

    private struct ParsedDisplay {
        var displayId: Int
        var currentFocus: String?
        var focusedApp: String?
    }

    private struct ParsedWindow {
        var title: String
        var hashToken: String?
        var displayId: Int?
        var isVisible: Bool
        var isSplashScreen: Bool
        var windowType: String?

        var isOverlayOrPanelType: Bool {
            if title.contains("PopupWindow:") { return true }
            guard let wt = windowType else { return false }
            return wt.contains("APPLICATION_PANEL")
                || wt.contains("APPLICATION_SUB_PANEL")
                || wt.contains("APPLICATION_ATTACHED_DIALOG")
                || wt == "APPLICATION"
        }
    }

    private struct ParsedWindowDump {
        var displays: [ParsedDisplay]
        var windows: [ParsedWindow]
        var fallbackFocus: String?
        var topFocusedDisplayId: Int?
    }

    private static func isRootActivityFocus(_ focus: String, package: String, rootActivity: String) -> Bool {
        let candidates = Set([rootActivity, "MainActivity", "MainActivityLight", "MainActivityDark"])
        for name in candidates {
            let full = "\(package)/\(package).\(name)"
            let short = "\(package)/.\(name)"
            if focus.contains("\(full)}") || focus.contains("\(full) ") || focus.hasSuffix(full)
                || focus.contains("\(short)}") || focus.contains("\(short) ") || focus.hasSuffix(short) {
                return true
            }
        }
        return false
    }

    private static func parseWindowDump(_ output: String) -> ParsedWindowDump {
        var displays: [ParsedDisplay] = []
        var windows: [ParsedWindow] = []
        var fallbackFocus: String?
        var topFocusedDisplayId: Int?

        var currentDisplayIndex: Int?
        var currentWindowIndex: Int?

        // 暂存当前 Window 属性，以便最后判定可见性
        var winHasExplicitVisibility = false
        var winExplicitVisible = true

        func flushCurrentWindow() {
            if let idx = currentWindowIndex {
                if winHasExplicitVisibility {
                    windows[idx].isVisible = winExplicitVisible
                }
            }
            currentWindowIndex = nil
            winHasExplicitVisibility = false
            winExplicitVisible = true
        }

        for rawLine in output.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            if trimmed == "---WINDOWS---" {
                flushCurrentWindow()
                currentDisplayIndex = nil
                continue
            }

            if trimmed.hasPrefix("mTopFocusedDisplayId="),
               let topId = extractIntAttribute(named: "mTopFocusedDisplayId=", in: trimmed) {
                topFocusedDisplayId = topId
                continue
            }

            // 匹配 Display: mDisplayId=2 或 Display #2
            if let dispId = parseDisplayHeaderId(trimmed) {
                flushCurrentWindow()
                if let existingIdx = displays.firstIndex(where: { $0.displayId == dispId }) {
                    currentDisplayIndex = existingIdx
                } else {
                    displays.append(ParsedDisplay(displayId: dispId))
                    currentDisplayIndex = displays.count - 1
                }
                continue
            }

            // 匹配 Window #N Window{hash u0 title}:
            if trimmed.hasPrefix("Window #") && trimmed.contains("Window{") {
                flushCurrentWindow()
                currentDisplayIndex = nil
                let (hash, title) = parseWindowHeader(trimmed)
                let isSplash = title.contains("Splash Screen")
                windows.append(ParsedWindow(
                    title: title,
                    hashToken: hash,
                    displayId: nil,
                    isVisible: true,
                    isSplashScreen: isSplash,
                    windowType: nil
                ))
                currentWindowIndex = windows.count - 1
                continue
            }

            if trimmed.hasPrefix("mCurrentFocus=") {
                if let idx = currentDisplayIndex {
                    displays[idx].currentFocus = trimmed
                } else {
                    fallbackFocus = trimmed
                }
                continue
            }

            if trimmed.hasPrefix("mFocusedApp=") {
                if let idx = currentDisplayIndex {
                    displays[idx].focusedApp = trimmed
                }
                continue
            }

            if let idx = currentWindowIndex {
                if let dispId = extractIntAttribute(named: "mDisplayId=", in: trimmed) {
                    windows[idx].displayId = dispId
                }
                if let wt = extractTokenAttribute(named: "ty=", in: trimmed) {
                    windows[idx].windowType = wt
                }
                if trimmed.contains("mViewVisibility=0x8") || trimmed.contains("mViewVisibility=0x4") {
                    winHasExplicitVisibility = true
                    winExplicitVisible = false
                } else if trimmed.contains("mViewVisibility=0x0") {
                    winHasExplicitVisibility = true
                }
                if trimmed.contains("isVisible=false") || trimmed.contains("isOnScreen=false") || trimmed.contains("mHasSurface=false") {
                    winHasExplicitVisibility = true
                    winExplicitVisible = false
                }
            }
        }

        flushCurrentWindow()
        return ParsedWindowDump(
            displays: displays,
            windows: windows,
            fallbackFocus: fallbackFocus,
            topFocusedDisplayId: topFocusedDisplayId
        )
    }

    private static func resolveTargetDisplayId(parsed: ParsedWindowDump, package: String) -> Int? {
        if let topId = parsed.topFocusedDisplayId, topId != 0 {
            let hasPkgOnTop = parsed.windows.contains {
                $0.isVisible && !$0.isSplashScreen && $0.displayId == topId && $0.title.contains(package)
            } || parsed.displays.contains {
                $0.displayId == topId && (($0.currentFocus?.contains(package) ?? false) || ($0.focusedApp?.contains(package) ?? false))
            }
            if hasPkgOnTop {
                return topId
            }
        }
        let nonZeroDisplays = parsed.displays.filter { $0.displayId != 0 }
        if let hit = nonZeroDisplays.first(where: {
            ($0.currentFocus?.contains(package) ?? false) || ($0.focusedApp?.contains(package) ?? false)
        }) {
            return hit.displayId
        }
        if let winHit = parsed.windows.first(where: {
            $0.isVisible && !$0.isSplashScreen && $0.title.contains(package) && ($0.displayId ?? 0) != 0
        }), let dispId = winHit.displayId {
            return dispId
        }
        if let hit = parsed.displays.first(where: {
            ($0.currentFocus?.contains(package) ?? false) || ($0.focusedApp?.contains(package) ?? false)
        }) {
            return hit.displayId
        }
        if let winHit = parsed.windows.first(where: {
            $0.isVisible && !$0.isSplashScreen && $0.title.contains(package)
        }), let dispId = winHit.displayId {
            return dispId
        }
        return parsed.topFocusedDisplayId
    }

    private static func matchingWindow(forFocus focus: String, in windows: [ParsedWindow]) -> ParsedWindow? {
        for win in windows {
            if let hash = win.hashToken, focus.contains(hash) {
                return win
            }
        }
        return windows.first
    }

    private static func isNullFocus(_ focus: String) -> Bool {
        let lower = focus.lowercased()
        return lower == "mcurrentfocus=null"
            || lower.hasSuffix("=null")
            || !focus.contains("Window{")
    }

    private static func isLauncherFocus(_ focus: String) -> Bool {
        focus.contains("com.android.launcher")
            || focus.contains("NexusLauncher")
            || focus.contains(".Launcher}")
            || focus.contains("/com.android.launcher")
    }

    private static func parseDisplayHeaderId(_ line: String) -> Int? {
        if line.hasPrefix("Display: mDisplayId=") {
            return extractIntAttribute(named: "mDisplayId=", in: line)
        }
        if line.hasPrefix("Display #") {
            let after = line.dropFirst("Display #".count)
            let digits = after.prefix(while: { $0.isNumber })
            return Int(digits)
        }
        return nil
    }

    private static func parseWindowHeader(_ line: String) -> (hash: String?, title: String) {
        guard let openBrace = line.range(of: "Window{"),
              let closeBrace = line.range(of: "}", range: openBrace.upperBound..<line.endIndex) else {
            return (nil, line)
        }
        let inner = String(line[openBrace.upperBound..<closeBrace.lowerBound])
        let parts = inner.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        let hash = parts.first.map(String.init)
        let title = parts.count >= 3 ? String(parts[2]) : inner
        return (hash, title)
    }

    private static func extractIntAttribute(named prefix: String, in line: String) -> Int? {
        guard let range = line.range(of: prefix) else { return nil }
        let tail = line[range.upperBound...]
        let digits = tail.prefix(while: { $0.isNumber || $0 == "-" })
        return Int(digits)
    }

    private static func extractTokenAttribute(named prefix: String, in line: String) -> String? {
        guard let range = line.range(of: prefix) else { return nil }
        let tail = line[range.upperBound...]
        let token = tail.prefix(while: { !$0.isWhitespace })
        return token.isEmpty ? nil : String(token)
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
