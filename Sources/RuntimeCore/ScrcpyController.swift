import Foundation

/// Scrcpy 投屏控制器错误
public enum ScrcpyError: Error, LocalizedError, Sendable, Equatable {
    case alreadyRunning
    case launchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            return "Scrcpy 投屏流已在运行中"
        case .launchFailed(let detail):
            return "启动 Scrcpy 失败: \(detail)"
        }
    }
}

/// 自适应虚拟屏幕与宿主窗口尺寸计算结果
public struct AdaptiveDisplayMetrics: Sendable, Equatable {
    public let displayWidth: Int
    public let displayHeight: Int
    public let dpi: Int
    public let windowWidth: Int
    public let windowHeight: Int
    public let windowX: Int?
    public let windowY: Int?

    public init(
        displayWidth: Int,
        displayHeight: Int,
        dpi: Int,
        windowWidth: Int,
        windowHeight: Int,
        windowX: Int? = nil,
        windowY: Int? = nil
    ) {
        self.displayWidth = displayWidth
        self.displayHeight = displayHeight
        self.dpi = dpi
        self.windowWidth = windowWidth
        self.windowHeight = windowHeight
        self.windowX = windowX
        self.windowY = windowY
    }
}

/// Scrcpy 虚拟屏幕投屏与无极窗口尺寸控制器
public actor ScrcpyController {
    private var managedProcess: ManagedProcess?

    public var isRunning: Bool {
        managedProcess?.isRunning ?? false
    }

    public var processIdentifier: Int32? {
        guard let process = managedProcess, process.isRunning else { return nil }
        return process.processIdentifier
    }

    public init() {}

    /// 计算与窗口无极缩放匹配的虚拟屏幕与窗口尺寸（保证偶数像素对齐与最小 320x568）
    public static func computeDisplayMetrics(
        for display: DisplayProfile,
        adaptiveResolution: Bool = false
    ) -> AdaptiveDisplayMetrics {
        let normalized = display.windowGeometry.normalized(for: display.scaleMode)
        let winW = Int(normalized.width.rounded())
        let winH = Int(normalized.height.rounded())
        let winX = normalized.x.map { Int($0.rounded()) }
        let winY = normalized.y.map { Int($0.rounded()) }

        let dispW: Int
        let dispH: Int

        if adaptiveResolution {
            let scale = max(2.0, Double(display.width) / 450.0)
            let normalizedSize = ScrcpyNativeClient.normalizedDisplaySize(
                width: Int((Double(winW) * scale).rounded()),
                height: Int((Double(winH) * scale).rounded())
            )
            dispW = normalizedSize.width
            dispH = normalizedSize.height
        } else {
            let normalizedSize = ScrcpyNativeClient.normalizedDisplaySize(
                width: display.width,
                height: display.height
            )
            dispW = normalizedSize.width
            dispH = normalizedSize.height
        }

        return AdaptiveDisplayMetrics(
            displayWidth: dispW,
            displayHeight: dispH,
            dpi: max(120, display.dpi),
            windowWidth: winW,
            windowHeight: winH,
            windowX: winX,
            windowY: winY
        )
    }

    /// 拼装 scrcpy 启动参数
    public static func buildArguments(
        config: RuntimeConfig,
        serial: String? = nil,
        borderless: Bool = false,
        adaptiveResolution: Bool = false
    ) -> [String] {
        var args: [String] = []

        if let serial, !serial.isEmpty {
            args.append(contentsOf: ["-s", serial])
        }

        let metrics = computeDisplayMetrics(for: config.display, adaptiveResolution: adaptiveResolution)

        args.append("--new-display=\(metrics.displayWidth)x\(metrics.displayHeight)/\(metrics.dpi)")
        args.append("--start-app=\(config.targetPackage)")
        args.append("--no-vd-system-decorations")
        args.append("--video-codec=h264")
        args.append("--max-fps=\(max(15, config.display.maxFps))")
        if !config.display.videoBitRate.isEmpty {
            args.append("--video-bit-rate=\(config.display.videoBitRate)")
        }
        if config.display.noAudio {
            args.append("--no-audio")
        }
        args.append("--window-title=\(config.appName)")
        args.append("--window-width=\(metrics.windowWidth)")
        args.append("--window-height=\(metrics.windowHeight)")

        if let x = metrics.windowX, let y = metrics.windowY {
            args.append("--window-x=\(x)")
            args.append("--window-y=\(y)")
        }

        if borderless {
            args.append("--window-borderless")
        }

        if config.display.alwaysOnTop {
            args.append("--always-on-top")
        }

        return args
    }

    /// 构造包含 ADB 绝对路径的环境变量，确保从 Finder 启动也能定位 adb
    public static func buildEnvironment(adbPath: String?) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        if let adbPath, !adbPath.isEmpty {
            env["ADB"] = adbPath
            let adbDir = URL(fileURLWithPath: adbPath).deletingLastPathComponent().path
            let currentPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            if !currentPath.split(separator: ":").contains(Substring(adbDir)) {
                env["PATH"] = "\(adbDir):\(currentPath)"
            }
        }
        return env
    }

    /// 启动 scrcpy 投屏流
    public func start(
        scrcpyPath: String,
        adbPath: String? = nil,
        config: RuntimeConfig,
        serial: String? = nil,
        borderless: Bool = false,
        adaptiveResolution: Bool = false,
        onOutput: (@Sendable (String) -> Void)? = nil
    ) throws {
        if let managedProcess, managedProcess.isRunning {
            throw ScrcpyError.alreadyRunning
        }

        let args = Self.buildArguments(
            config: config,
            serial: serial,
            borderless: borderless,
            adaptiveResolution: adaptiveResolution
        )
        let env = Self.buildEnvironment(adbPath: adbPath)
        RuntimeLog.info(RuntimeLog.scrcpy, "Launching scrcpy: \(scrcpyPath) \(args.joined(separator: " "))")

        do {
            self.managedProcess = try ProcessRunner.start(
                executable: scrcpyPath,
                arguments: args,
                environment: env,
                onStdoutLine: onOutput,
                onStderrLine: onOutput
            )
        } catch {
            throw ScrcpyError.launchFailed(error.localizedDescription)
        }
    }

    /// 重启 scrcpy 投屏流以应用新的窗口无极尺寸或显示配置
    public func restart(
        scrcpyPath: String,
        adbPath: String? = nil,
        config: RuntimeConfig,
        serial: String? = nil,
        borderless: Bool = false,
        adaptiveResolution: Bool = false,
        onOutput: (@Sendable (String) -> Void)? = nil
    ) async throws {
        await stop()
        try start(
            scrcpyPath: scrcpyPath,
            adbPath: adbPath,
            config: config,
            serial: serial,
            borderless: borderless,
            adaptiveResolution: adaptiveResolution,
            onOutput: onOutput
        )
    }

    /// 更新窗口几何尺寸并重启流以匹配无极缩放，返回规范化后的新配置
    @discardableResult
    public func updateWindowGeometry(
        _ geometry: WindowGeometry,
        scaleMode: WindowScaleMode,
        scrcpyPath: String,
        adbPath: String? = nil,
        config: RuntimeConfig,
        serial: String? = nil,
        borderless: Bool = false,
        adaptiveResolution: Bool = false,
        onOutput: (@Sendable (String) -> Void)? = nil
    ) async throws -> RuntimeConfig {
        var updated = config
        updated.display.scaleMode = scaleMode
        updated.display.windowGeometry = geometry.normalized(for: scaleMode)

        try await restart(
            scrcpyPath: scrcpyPath,
            adbPath: adbPath,
            config: updated,
            serial: serial,
            borderless: borderless,
            adaptiveResolution: adaptiveResolution,
            onOutput: onOutput
        )
        return updated
    }

    /// 停止 scrcpy 投屏流
    public func stop(gracePeriod: TimeInterval = 2.0) async {
        if let managedProcess {
            await managedProcess.terminateGracefully(gracePeriod: gracePeriod)
        }
        self.managedProcess = nil
        RuntimeLog.info(RuntimeLog.scrcpy, "Scrcpy stopped")
    }

    private static func makeEven(_ value: Int) -> Int {
        value % 2 == 0 ? value : value + 1
    }
}
