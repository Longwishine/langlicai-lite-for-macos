import AVFoundation
import CoreMedia
import Darwin
import Foundation

/// scrcpy-server 控制与视频流二进制协议编解码器 (对齐 scrcpy v5.2)
public enum ScrcpyProtocol {
    public static let controlTypeInjectKeycode: UInt8 = 0
    public static let controlTypeInjectText: UInt8 = 1
    public static let controlTypeInjectTouchEvent: UInt8 = 2
    public static let controlTypeInjectScrollEvent: UInt8 = 3
    public static let controlTypeStartApp: UInt8 = 16
    public static let controlTypeResizeDisplay: UInt8 = 21

    public static let touchActionDown: UInt8 = 0
    public static let touchActionUp: UInt8 = 1
    public static let touchActionMove: UInt8 = 2

    public static let keyActionDown: UInt8 = 0
    public static let keyActionUp: UInt8 = 1

    public static let packetFlagConfig: UInt64 = 1 << 62
    public static let packetFlagKeyFrame: UInt64 = 1 << 61
    public static let packetPTSMask: UInt64 = 0x1FFF_FFFF_FFFF_FFFF

    /// 编码 INJECT_TOUCH_EVENT (32 字节)
    public static func encodeTouchEvent(
        action: UInt8,
        pointerId: Int64 = -1,
        x: Int32,
        y: Int32,
        width: UInt16,
        height: UInt16,
        pressure: UInt16,
        actionButton: Int32 = 1,
        buttons: Int32 = 1
    ) -> Data {
        var data = Data(capacity: 32)
        data.append(controlTypeInjectTouchEvent)
        data.append(action)
        appendBigEndian(pointerId, to: &data)
        appendBigEndian(x, to: &data)
        appendBigEndian(y, to: &data)
        appendBigEndian(width, to: &data)
        appendBigEndian(height, to: &data)
        appendBigEndian(pressure, to: &data)
        appendBigEndian(actionButton, to: &data)
        appendBigEndian(buttons, to: &data)
        return data
    }

    /// 编码 INJECT_SCROLL_EVENT (21 字节)
    public static func encodeScrollEvent(
        x: Int32,
        y: Int32,
        width: UInt16,
        height: UInt16,
        hScrollNormalized: Double,
        vScrollNormalized: Double,
        buttons: Int32 = 0
    ) -> Data {
        var data = Data(capacity: 21)
        data.append(controlTypeInjectScrollEvent)
        appendBigEndian(x, to: &data)
        appendBigEndian(y, to: &data)
        appendBigEndian(width, to: &data)
        appendBigEndian(height, to: &data)
        let hFixed = clampToInt16FixedPoint(hScrollNormalized)
        let vFixed = clampToInt16FixedPoint(vScrollNormalized)
        appendBigEndian(hFixed, to: &data)
        appendBigEndian(vFixed, to: &data)
        appendBigEndian(buttons, to: &data)
        return data
    }

    /// 编码 INJECT_KEYCODE (14 字节)
    public static func encodeKeyEvent(
        action: UInt8,
        keyCode: Int32,
        repeatCount: Int32 = 0,
        metaState: Int32 = 0
    ) -> Data {
        var data = Data(capacity: 14)
        data.append(controlTypeInjectKeycode)
        data.append(action)
        appendBigEndian(keyCode, to: &data)
        appendBigEndian(repeatCount, to: &data)
        appendBigEndian(metaState, to: &data)
        return data
    }

    /// 编码 INJECT_TEXT (1 + 4 + N 字节，支持 UTF-8 中英文文本输入)
    public static func encodeInjectText(_ text: String) -> Data {
        let utf8Bytes = Array(text.utf8.prefix(300))
        var data = Data(capacity: 5 + utf8Bytes.count)
        data.append(controlTypeInjectText)
        appendBigEndian(UInt32(utf8Bytes.count), to: &data)
        data.append(contentsOf: utf8Bytes)
        return data
    }

    /// 编码 TYPE_START_APP (1 + 1 + N 字节)
    public static func encodeStartApp(_ packageName: String) -> Data {
        let nameBytes = Array(packageName.utf8.prefix(255))
        var data = Data(capacity: 2 + nameBytes.count)
        data.append(controlTypeStartApp)
        data.append(UInt8(nameBytes.count))
        data.append(contentsOf: nameBytes)
        return data
    }

    /// 编码 TYPE_RESIZE_DISPLAY (5 字节: 1 字节 type=21 + 2 字节大端宽 + 2 字节大端高)
    public static func encodeResizeDisplay(width: UInt16, height: UInt16) -> Data {
        var data = Data(capacity: 5)
        data.append(controlTypeResizeDisplay)
        appendBigEndian(width, to: &data)
        appendBigEndian(height, to: &data)
        return data
    }

    public struct FrameHeader: Sendable, Equatable {
        public let isConfig: Bool
        public let isKeyFrame: Bool
        public let ptsMicroseconds: UInt64
        public let packetSize: Int
    }

    /// 解析 scrcpy 12 字节帧头 (8 字节大端 PTS+Flags + 4 字节大端长度)
    public static func parseFrameHeader(_ data: Data) -> FrameHeader? {
        guard data.count >= 12 else { return nil }
        let bytes = [UInt8](data.prefix(12))
        let ptsAndFlags = ScrcpyNativeClient.readUInt64BE(bytes, offset: 0)
        let packetSize = Int(ScrcpyNativeClient.readUInt32BE(bytes, offset: 8))
        return FrameHeader(
            isConfig: (ptsAndFlags & packetFlagConfig) != 0,
            isKeyFrame: (ptsAndFlags & packetFlagKeyFrame) != 0,
            ptsMicroseconds: ptsAndFlags & packetPTSMask,
            packetSize: packetSize
        )
    }

    /// 从 H.264 Annex-B 字节流拆分出独立 NALU 单元（不含起始码 00 00 01 / 00 00 00 01）
    public static func splitAnnexBNALUs(_ data: Data) -> [Data] {
        var nalus: [Data] = []
        let bytes = [UInt8](data)
        let count = bytes.count
        var i = 0
        var currentStart: Int?

        while i < count {
            if i + 3 < count && bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 0 && bytes[i + 3] == 1 {
                if let start = currentStart, start < i {
                    nalus.append(Data(bytes[start..<i]))
                }
                i += 4
                currentStart = i
            } else if i + 2 < count && bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 1 {
                if let start = currentStart, start < i {
                    nalus.append(Data(bytes[start..<i]))
                }
                i += 3
                currentStart = i
            } else {
                i += 1
            }
        }

        if let start = currentStart, start < count {
            nalus.append(Data(bytes[start..<count]))
        }
        return nalus
    }

    private static func clampToInt16FixedPoint(_ value: Double) -> Int16 {
        let clamped = max(-1.0, min(1.0, value))
        if clamped >= 1.0 { return Int16.max }
        if clamped <= -1.0 { return Int16.min }
        return Int16((clamped * 32767.0).rounded())
    }

    private static func appendBigEndian<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var big = value.bigEndian
        withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
    }
}

/// scrcpy 连接阶段，用于区分握手、首帧与运行中状态
public enum ScrcpyConnectionPhase: String, Sendable, Equatable {
    case idle = "空闲"
    case handshake = "握手"
    case firstFrame = "首帧"
    case running = "运行中"
}

/// 投屏会话在虚拟屏上的应用挂载结果
public enum ScrcpyLaunchOutcome: Sendable, Equatable {
    case migratedExistingTask(rootTaskId: Int, displayId: Int)
    case launchedFresh
}

/// 原生 scrcpy-server 直连客户端（H.264 硬解输出 CMSampleBuffer + 原生触控/滚轮注入）
public final class ScrcpyNativeClient: @unchecked Sendable {
    public enum ClientError: Error, LocalizedError, Equatable {
        case missingScrcpyServer
        case socketCreationFailed
        case handshakeTimeout(String)
        case handshakeFailed(String)
        case firstFrameFailed(String)
        case serverExitedEarly(String)

        public var errorDescription: String? {
            switch self {
            case .missingScrcpyServer:
                return "未找到 scrcpy-server 文件，请确认已安装 scrcpy。"
            case .socketCreationFailed:
                return "创建本地 TCP Socket 失败。"
            case .handshakeTimeout(let detail):
                return "握手阶段超时: \(detail)"
            case .handshakeFailed(let detail):
                return "握手阶段失败: \(detail)"
            case .firstFrameFailed(let detail):
                return "首帧阶段失败: \(detail)"
            case .serverExitedEarly(let detail):
                return "scrcpy-server 提前退出: \(detail)"
            }
        }
    }

    private let ioQueue = DispatchQueue(label: "com.longwishine.langlicai.scrcpy.io", qos: .userInteractive)
    private let sendQueue = DispatchQueue(label: "com.longwishine.langlicai.scrcpy.send", qos: .userInteractive)
    private let stateLock = NSLock()

    private var sessionGeneration: UInt64 = 0
    private var serverProcess: ManagedProcess?
    private var videoFD: Int32 = -1
    private var controlFD: Int32 = -1
    private var localPort: Int = 27183
    private var adbPathForCleanup: String?
    private var adbEnvironmentForCleanup: [String: String]?
    private var serialForCleanup: String?
    private var activeForwardPort: Int?
    private var pendingCleanupTask: Task<Void, Never>?
    private var isStopped = false
    private var currentPhase: ScrcpyConnectionPhase = .idle
    private var hasReceivedFirstFrame = false
    private var firstFrameContinuation: CheckedContinuation<Void, Error>?
    private var firstFrameGeneration: UInt64 = 0

    public private(set) var videoWidth: Int = 1600
    public private(set) var videoHeight: Int = 1200

    private var spsData: Data?
    private var ppsData: Data?
    private var formatDescription: CMVideoFormatDescription?

    public var onSampleBuffer: (@Sendable (CMSampleBuffer) -> Void)?
    public var onVideoDimensionsChanged: (@Sendable (Int, Int) -> Void)?
    public var onPhaseChanged: (@Sendable (ScrcpyConnectionPhase) -> Void)?
    public var onDisconnected: (@Sendable (String?) -> Void)?

    public init() {}

    public var phase: ScrcpyConnectionPhase {
        withStateLock { currentPhase }
    }

    /// 解析 `adb forward tcp:0 ...` 返回的真实本地监听端口（必须在 1...65535 范围内）
    public static func parseAdbForwardedPort(stdout: String) -> Int? {
        let firstLine = stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
        guard let port = Int(firstLine), (1...65535).contains(port) else {
            return nil
        }
        return port
    }

    /// 等比例缩放像素尺寸，保证短边至少 640px 且满足 H.264 2px 对齐，同时保持窗口原始纵横比不被单边截断破坏
    public static func normalizedDisplaySize(
        width: Int,
        height: Int,
        minShortSide: Int = 640,
        maxLongSide: Int = 4096
    ) -> (width: Int, height: Int) {
        let rawW = max(1.0, Double(width))
        let rawH = max(1.0, Double(height))
        let shortSide = min(rawW, rawH)
        var scale = 1.0
        if shortSide < Double(minShortSide) {
            scale = Double(minShortSide) / shortSide
        }
        let scaledLong = max(rawW, rawH) * scale
        if scaledLong > Double(maxLongSide) {
            scale *= Double(maxLongSide) / scaledLong
        }
        let evenW = max(2, Int((rawW * scale).rounded()) & ~1)
        let evenH = max(2, Int((rawH * scale).rounded()) & ~1)
        return (evenW, evenH)
    }

    /// 为本会话向 ADB 申请动态本地端口（`tcp:0`），绝不预删或抢占固定端口
    public static func allocateForwardPort(
        adbPath: String,
        serial: String?,
        scidHex: String,
        requestedPort: Int = 0,
        environment: [String: String]? = nil
    ) async throws -> Int {
        let forwardArgs = EmulatorController.adbArguments(
            serial: serial,
            command: ["forward", "tcp:\(requestedPort)", "localabstract:scrcpy_\(scidHex)"]
        )
        let fwdRes = try await ProcessRunner.run(executable: adbPath, arguments: forwardArgs, environment: environment, timeout: 10)
        guard fwdRes.succeeded else {
            throw ClientError.handshakeFailed("建立 adb forward 失败: \(fwdRes.stderr)")
        }
        if requestedPort == 0 {
            guard let parsed = parseAdbForwardedPort(stdout: fwdRes.stdout) else {
                let raw = fwdRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                throw ClientError.handshakeFailed("adb forward tcp:0 返回非法本地端口: \(raw.isEmpty ? "<empty>" : raw)")
            }
            return parsed
        }
        return parseAdbForwardedPort(stdout: fwdRes.stdout) ?? requestedPort
    }

    /// 启动 scrcpy-server 并建立原生视频流与控制流连接
    @discardableResult
    public func start(
        adbPath: String,
        scrcpyServerPath: String,
        serverVersion: String,
        config: RuntimeConfig,
        serial: String? = nil,
        port: Int = 0,
        environment: [String: String]? = nil,
        onLog: (@Sendable (String) -> Void)? = nil
    ) async throws -> ScrcpyLaunchOutcome {
        await stopAsync()

        let normalized = Self.normalizedDisplaySize(width: config.display.width, height: config.display.height)
        let generation = beginNewSession(
            port: port,
            adbPath: adbPath,
            environment: environment,
            serial: serial,
            width: normalized.width,
            height: normalized.height
        )
        notifyPhase(.handshake, generation: generation)

        // 1. 推送 scrcpy-server 到沙箱临时目录
        let pushArgs = EmulatorController.adbArguments(
            serial: serial,
            command: ["push", scrcpyServerPath, "/data/local/tmp/scrcpy-server.jar"]
        )
        let pushRes = try await ProcessRunner.run(executable: adbPath, arguments: pushArgs, environment: environment, timeout: 15)
        guard isSessionActive(generation) else { throw CancellationError() }
        guard pushRes.succeeded else {
            throw ClientError.handshakeFailed("推送 scrcpy-server 失败: \(pushRes.stderr)")
        }

        // 2. 向 ADB 申请本会话专属本地转发端口（默认 tcp:0 动态分配，绝不预删其他会话端口）
        let scid = UInt32.random(in: 0x1000_0000...0x7FFF_FFFF)
        let scidHex = String(format: "%08x", scid)
        let allocatedPort = try await Self.allocateForwardPort(
            adbPath: adbPath,
            serial: serial,
            scidHex: scidHex,
            requestedPort: port,
            environment: environment
        )
        guard isSessionActive(generation) else {
            await Self.removeForwardPort(adbPath: adbPath, environment: environment, serial: serial, port: allocatedPort)
            throw CancellationError()
        }
        setActiveForwardPort(allocatedPort, generation: generation)

        // 3. 启动 scrcpy-server（开启 send_dummy_byte=true 与 vd_destroy_content=false，掉线时保留任务以便重连迁回）
        let bitRate = parseBitRate(config.display.videoBitRate)
        let serverCmd = [
            "CLASSPATH=/data/local/tmp/scrcpy-server.jar",
            "app_process", "/", "com.genymobile.scrcpy.Server",
            serverVersion,
            "scid=\(scidHex)",
            "tunnel_forward=true",
            "audio=false",
            "control=true",
            "video_codec=h264",
            "max_fps=\(max(15, config.display.maxFps))",
            "video_bit_rate=\(bitRate)",
            "send_device_meta=false",
            "send_dummy_byte=true",
            "send_stream_meta=false",
            "send_frame_meta=true",
            "flex_display=true",
            "vd_destroy_content=false",
            "new_display=\(videoWidth)x\(videoHeight)/\(max(120, config.display.dpi))"
        ].joined(separator: " ")

        let shellArgs = EmulatorController.adbArguments(serial: serial, command: ["shell", serverCmd])
        RuntimeLog.info(RuntimeLog.scrcpy, "Starting scrcpy-server (gen=\(generation), port=\(allocatedPort)): \(serverCmd)")

        let serverOutputBuffer = LockedLineBuffer()
        do {
            let process = try ProcessRunner.start(
                executable: adbPath,
                arguments: shellArgs,
                environment: environment,
                onStdoutLine: { [weak self] line in
                    serverOutputBuffer.append(line)
                    guard let self, self.isSessionActive(generation) else { return }
                    onLog?(line)
                },
                onStderrLine: { [weak self] line in
                    serverOutputBuffer.append(line)
                    guard let self, self.isSessionActive(generation) else { return }
                    onLog?(line)
                }
            )
            setServerProcess(process, generation: generation)

            // 4. 在明确时限内连接视频与控制 Socket，并等待消费 1 字节 dummy byte 握手确认
            let (vfd, cfd) = try await Self.establishForwardDualSockets(
                port: allocatedPort,
                timeout: 12.0,
                retryInterval: 0.08,
                isCancelled: { [weak self] in
                    guard let self else { return true }
                    return !self.isSessionActive(generation)
                },
                isServerAlive: { [weak process] in
                    process?.isRunning ?? false
                }
            )
            guard isSessionActive(generation) else {
                Darwin.close(vfd)
                Darwin.close(cfd)
                throw CancellationError()
            }
            setConnectedSockets(videoFD: vfd, controlFD: cfd, generation: generation)

            // 5. 握手完成，先开启后台视频读循环，再决定「迁回现有任务」或「TYPE_START_APP 全新拉起」
            updatePhase(.firstFrame, generation: generation)
            startVideoReadLoop(fd: vfd, generation: generation)

            let launchOutcome = await Self.prepareTaskOnNewVirtualDisplay(
                adbPath: adbPath,
                serial: serial,
                package: config.targetPackage,
                environment: environment,
                sendStartApp: { [weak self] in
                    guard let self, self.isSessionActive(generation) else { return }
                    let startAppPacket = ScrcpyProtocol.encodeStartApp(config.targetPackage)
                    self.sendControlPacket(startAppPacket, generation: generation)
                }
            )

            // 6. 有界等待当前会话的首个可显示帧
            try await waitForFirstFrame(generation: generation, timeout: 12.0)
            return launchOutcome
        } catch {
            let serverTail = serverOutputBuffer.summary()
            await stopAsync()
            if let clientErr = error as? ClientError {
                switch clientErr {
                case .serverExitedEarly(let detail):
                    let merged = serverTail.isEmpty ? detail : "\(detail) | \(serverTail)"
                    throw ClientError.serverExitedEarly(merged)
                default:
                    throw clientErr
                }
            }
            throw error
        }
    }

    /// 若目标 AVD 内已存在唯一匹配包名的任务且新虚拟屏已就绪，则执行 `am display move-stack` 迁回（避免发 TYPE_START_APP 导致重建回首页）；
    /// 否则回退发送 TYPE_START_APP 正常拉起。
    public static func prepareTaskOnNewVirtualDisplay(
        adbPath: String,
        serial: String?,
        package: String,
        environment: [String: String]? = nil,
        sendStartApp: @Sendable () -> Void
    ) async -> ScrcpyLaunchOutcome {
        if let rootTaskId = await EmulatorController.findUniqueRootTaskId(
            adbPath: adbPath,
            package: package,
            serial: serial,
            environment: environment
        ),
           let newDisplayId = await EmulatorController.resolveLatestScrcpyDisplayId(
               adbPath: adbPath,
               serial: serial,
               timeout: 4.0,
               environment: environment
           ),
           await EmulatorController.moveTaskToDisplay(
               adbPath: adbPath,
               rootTaskId: rootTaskId,
               displayId: newDisplayId,
               serial: serial,
               environment: environment
           ) {
            RuntimeLog.info(RuntimeLog.scrcpy, "Migrated existing task rootTaskId=\(rootTaskId) to virtual display #\(newDisplayId) without TYPE_START_APP")
            return .migratedExistingTask(rootTaskId: rootTaskId, displayId: newDisplayId)
        }

        sendStartApp()
        RuntimeLog.info(RuntimeLog.scrcpy, "No unique existing task migrated; sent TYPE_START_APP for \(package)")
        return .launchedFresh
    }

    /// 通过 scrcpy 5.2 TYPE_RESIZE_DISPLAY=21 在同一虚拟屏上热调整宽高（不重启服务端与 Activity）
    @discardableResult
    public func resizeDisplay(width: Int, height: Int) -> Bool {
        let normalized = Self.normalizedDisplaySize(width: width, height: height)
        let snapshot = withStateLock { (controlFD, sessionGeneration, isStopped, currentPhase) }
        guard !snapshot.2, snapshot.0 >= 0, snapshot.3 == .running else { return false }

        let packet = ScrcpyProtocol.encodeResizeDisplay(
            width: UInt16(clamping: normalized.width),
            height: UInt16(clamping: normalized.height)
        )
        sendControlPacket(packet, generation: snapshot.1)
        RuntimeLog.info(RuntimeLog.scrcpy, "Sent TYPE_RESIZE_DISPLAY(21): \(normalized.width)x\(normalized.height) (gen=\(snapshot.1))")
        return true
    }

    /// 注入 UTF-8 文本到 Android 当前焦点输入框（自动按 300 字节上限分片）
    public func sendText(_ text: String) {
        guard !text.isEmpty else { return }
        let snapshot = withStateLock { (controlFD, sessionGeneration, isStopped, currentPhase) }
        guard !snapshot.2, snapshot.0 >= 0, snapshot.3 == .running else { return }

        var currentChunk = ""
        var currentBytes = 0
        for scalar in text.unicodeScalars {
            let scalarBytes = String(scalar).utf8.count
            if currentBytes + scalarBytes > 300, !currentChunk.isEmpty {
                let packet = ScrcpyProtocol.encodeInjectText(currentChunk)
                sendControlPacket(packet, generation: snapshot.1)
                currentChunk = ""
                currentBytes = 0
            }
            currentChunk.unicodeScalars.append(scalar)
            currentBytes += scalarBytes
        }
        if !currentChunk.isEmpty {
            let packet = ScrcpyProtocol.encodeInjectText(currentChunk)
            sendControlPacket(packet, generation: snapshot.1)
        }
    }

    /// 注入单个 Android 按键按下并抬起事件（用于退格、回车、方向键、Tab、Esc 等）
    public func sendKeyPress(keyCode: Int32, metaState: Int32 = 0) {
        let snapshot = withStateLock { (controlFD, sessionGeneration, isStopped, currentPhase) }
        guard !snapshot.2, snapshot.0 >= 0, snapshot.3 == .running else { return }

        let downPacket = ScrcpyProtocol.encodeKeyEvent(
            action: ScrcpyProtocol.keyActionDown,
            keyCode: keyCode,
            repeatCount: 0,
            metaState: metaState
        )
        let upPacket = ScrcpyProtocol.encodeKeyEvent(
            action: ScrcpyProtocol.keyActionUp,
            keyCode: keyCode,
            repeatCount: 0,
            metaState: metaState
        )
        sendControlPacket(downPacket, generation: snapshot.1)
        sendControlPacket(upPacket, generation: snapshot.1)
    }

    public func sendTouch(
        action: UInt8,
        x: Double,
        y: Double,
        viewWidth: Double,
        viewHeight: Double
    ) {
        let snapshot = withStateLock { (controlFD, sessionGeneration, videoWidth, videoHeight, isStopped) }
        let fd = snapshot.0
        let gen = snapshot.1
        let vw = snapshot.2
        let vh = snapshot.3
        guard !snapshot.4, fd >= 0, viewWidth > 0, viewHeight > 0 else { return }

        let normX = max(0.0, min(1.0, x / viewWidth))
        let normY = max(0.0, min(1.0, y / viewHeight))
        let px = Int32((normX * Double(vw)).rounded())
        let py = Int32((normY * Double(vh)).rounded())
        let pressure: UInt16 = action == ScrcpyProtocol.touchActionUp ? 0 : 0xFFFF
        let buttons: Int32 = action == ScrcpyProtocol.touchActionUp ? 0 : 1
        let packet = ScrcpyProtocol.encodeTouchEvent(
            action: action,
            pointerId: -1,
            x: px,
            y: py,
            width: UInt16(clamping: vw),
            height: UInt16(clamping: vh),
            pressure: pressure,
            actionButton: 1,
            buttons: buttons
        )
        sendControlPacket(packet, generation: gen)
    }

    public func sendScroll(
        x: Double,
        y: Double,
        viewWidth: Double,
        viewHeight: Double,
        deltaX: Double,
        deltaY: Double
    ) {
        let snapshot = withStateLock { (controlFD, sessionGeneration, videoWidth, videoHeight, isStopped) }
        let fd = snapshot.0
        let gen = snapshot.1
        let vw = snapshot.2
        let vh = snapshot.3
        guard !snapshot.4, fd >= 0, viewWidth > 0, viewHeight > 0 else { return }

        let normX = max(0.0, min(1.0, x / viewWidth))
        let normY = max(0.0, min(1.0, y / viewHeight))
        let px = Int32((normX * Double(vw)).rounded())
        let py = Int32((normY * Double(vh)).rounded())
        let packet = ScrcpyProtocol.encodeScrollEvent(
            x: px,
            y: py,
            width: UInt16(clamping: vw),
            height: UInt16(clamping: vh),
            hScrollNormalized: deltaX,
            vScrollNormalized: deltaY,
            buttons: 0
        )
        sendControlPacket(packet, generation: gen)
    }

    /// 立即使当前会话失效并关闭 socket，后台异步清理进程与 adb forward
    public func stop() {
        let cleanup = invalidateAndTakeResources()
        let task = Task.detached {
            await Self.performResourceCleanup(cleanup)
        }
        storeCleanupTask(task)
    }

    /// 异步停止并等待进程终止与 adb forward 清理完成（用于重连/重绘前确保零残留）
    public func stopAsync() async {
        let priorTask = takePendingCleanupTask()
        await priorTask?.value
        let cleanup = invalidateAndTakeResources()
        await Self.performResourceCleanup(cleanup)
    }

    // MARK: - 会话状态锁辅助

    private struct CleanupResources: Sendable {
        let process: ManagedProcess?
        let adbPath: String?
        let environment: [String: String]?
        let serial: String?
        let forwardPort: Int?
    }

    private func withStateLock<T>(_ body: () -> T) -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body()
    }

    private func beginNewSession(
        port: Int,
        adbPath: String,
        environment: [String: String]?,
        serial: String?,
        width: Int,
        height: Int
    ) -> UInt64 {
        withStateLock {
            sessionGeneration &+= 1
            isStopped = false
            localPort = port
            adbPathForCleanup = adbPath
            adbEnvironmentForCleanup = environment
            serialForCleanup = serial
            activeForwardPort = nil
            videoWidth = width
            videoHeight = height
            spsData = nil
            ppsData = nil
            formatDescription = nil
            currentPhase = .handshake
            hasReceivedFirstFrame = false
            return sessionGeneration
        }
    }

    private func isSessionActive(_ generation: UInt64) -> Bool {
        withStateLock { !isStopped && sessionGeneration == generation }
    }

    private func setActiveForwardPort(_ port: Int, generation: UInt64) {
        withStateLock {
            guard sessionGeneration == generation, !isStopped else { return }
            localPort = port
            activeForwardPort = port
        }
    }

    private func setServerProcess(_ process: ManagedProcess, generation: UInt64) {
        withStateLock {
            guard sessionGeneration == generation, !isStopped else { return }
            serverProcess = process
        }
    }

    private func setConnectedSockets(videoFD: Int32, controlFD: Int32, generation: UInt64) {
        withStateLock {
            guard sessionGeneration == generation, !isStopped else { return }
            self.videoFD = videoFD
            self.controlFD = controlFD
        }
    }

    private func updatePhase(_ newPhase: ScrcpyConnectionPhase, generation: UInt64) {
        let shouldNotify = withStateLock { () -> Bool in
            guard sessionGeneration == generation, !isStopped, currentPhase != newPhase else { return false }
            currentPhase = newPhase
            return true
        }
        if shouldNotify {
            onPhaseChanged?(newPhase)
        }
    }

    private func notifyPhase(_ newPhase: ScrcpyConnectionPhase, generation: UInt64) {
        guard isSessionActive(generation) else { return }
        onPhaseChanged?(newPhase)
    }

    private func invalidateAndTakeResources() -> CleanupResources {
        let (cleanup, pendingCont) = withStateLock { () -> (CleanupResources, CheckedContinuation<Void, Error>?) in
            sessionGeneration &+= 1
            isStopped = true
            currentPhase = .idle
            hasReceivedFirstFrame = false
            let cont = firstFrameContinuation
            firstFrameContinuation = nil
            firstFrameGeneration = 0
            if videoFD >= 0 {
                Darwin.shutdown(videoFD, SHUT_RDWR)
                Darwin.close(videoFD)
                videoFD = -1
            }
            if controlFD >= 0 {
                Darwin.shutdown(controlFD, SHUT_RDWR)
                Darwin.close(controlFD)
                controlFD = -1
            }
            let proc = serverProcess
            serverProcess = nil
            let adb = adbPathForCleanup
            let env = adbEnvironmentForCleanup
            let serial = serialForCleanup
            let fwdPort = activeForwardPort
            activeForwardPort = nil
            return (
                CleanupResources(process: proc, adbPath: adb, environment: env, serial: serial, forwardPort: fwdPort),
                cont
            )
        }
        pendingCont?.resume(throwing: CancellationError())
        return cleanup
    }

    /// 有界等待当前会话的首个可显示帧；旧会话或已停止会话无法越权触发
    public func waitForFirstFrame(generation: UInt64, timeout: TimeInterval = 12.0) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let immediateResult: Result<Void, Error>? = withStateLock {
                if isStopped || sessionGeneration != generation {
                    return .failure(CancellationError())
                }
                if hasReceivedFirstFrame {
                    return .success(())
                }
                firstFrameContinuation = cont
                firstFrameGeneration = generation
                return nil
            }
            if let immediateResult {
                cont.resume(with: immediateResult)
                return
            }

            Task.detached { [weak self] in
                let ns = UInt64(max(0.05, timeout) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: ns)
                guard let self else { return }
                let timeoutCont = self.takeFirstFrameContinuation(generation: generation)
                timeoutCont?.resume(throwing: ClientError.firstFrameFailed("超过 \(Int(timeout.rounded()))s 未收到首个可显示视频帧"))
            }
        }
    }

    private func takeFirstFrameContinuation(generation: UInt64) -> CheckedContinuation<Void, Error>? {
        withStateLock {
            guard firstFrameGeneration == generation, let cont = firstFrameContinuation else {
                return nil
            }
            firstFrameContinuation = nil
            firstFrameGeneration = 0
            return cont
        }
    }

    private func storeCleanupTask(_ task: Task<Void, Never>) {
        withStateLock {
            pendingCleanupTask = task
        }
    }

    private func takePendingCleanupTask() -> Task<Void, Never>? {
        withStateLock {
            let task = pendingCleanupTask
            pendingCleanupTask = nil
            return task
        }
    }

    private static func performResourceCleanup(_ res: CleanupResources) async {
        if let proc = res.process {
            await proc.terminateGracefully(gracePeriod: 1.0)
        }
        if let adb = res.adbPath, let port = res.forwardPort, port > 0 {
            await removeForwardPort(adbPath: adb, environment: res.environment, serial: res.serial, port: port)
        }
    }

    private static func removeForwardPort(adbPath: String, environment: [String: String]? = nil, serial: String?, port: Int) async {
        guard port > 0 else { return }
        let args = EmulatorController.adbArguments(
            serial: serial,
            command: ["forward", "--remove", "tcp:\(port)"]
        )
        _ = try? await ProcessRunner.run(executable: adbPath, arguments: args, environment: environment, timeout: 3)
    }

    // MARK: - 私有 Socket & H.264 解码

    private func sendControlPacket(_ data: Data, generation: UInt64) {
        sendQueue.async { [weak self] in
            guard let self else { return }
            let fd = self.withStateLock { () -> Int32 in
                guard !self.isStopped, self.sessionGeneration == generation else { return -1 }
                return self.controlFD
            }
            guard fd >= 0 else { return }
            data.withUnsafeBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return }
                var sent = 0
                while sent < data.count {
                    let n = Darwin.send(fd, base.advanced(by: sent), data.count - sent, 0)
                    if n <= 0 { break }
                    sent += n
                }
            }
        }
    }

    /// forward 模式双 Socket 建立：
    /// 1. 连接首个视频 Socket 并等待消费 1 字节 dummy byte（`send_dummy_byte=true`），
    ///    若服务端尚未监听导致 adb forward 立即 EOF / ECONNRESET，则在截止时间内用新 Socket 重试；
    /// 2. 收到 dummy byte 后立即连接第二个控制 Socket。
    public static func establishForwardDualSockets(
        port: Int,
        host: String = "127.0.0.1",
        timeout: TimeInterval = 12.0,
        retryInterval: TimeInterval = 0.08,
        isCancelled: @Sendable () -> Bool = { false },
        isServerAlive: @Sendable () -> Bool = { true }
    ) async throws -> (Int32, Int32) {
        let deadline = Date().addingTimeInterval(max(0.2, timeout))
        var lastReason = "尚未建立连接"
        var attempt = 0

        while Date() < deadline {
            if isCancelled() {
                throw CancellationError()
            }
            if !isServerAlive() {
                throw ClientError.serverExitedEarly("scrcpy-server 在握手完成前退出（\(lastReason)）")
            }

            attempt += 1
            if let vfd = connectLocalhostTCP(port: port, host: host) {
                let remaining = max(0.2, deadline.timeIntervalSinceNow)
                setSocketRecvTimeout(fd: vfd, seconds: min(1.5, remaining))

                var dummy: UInt8 = 0
                let n = Darwin.recv(vfd, &dummy, 1, 0)
                if n == 1 {
                    // 清除握手接收超时，恢复正常阻塞读取
                    setSocketRecvTimeout(fd: vfd, seconds: 0)
                    if let cfd = connectLocalhostTCP(port: port, host: host) {
                        RuntimeLog.info(RuntimeLog.scrcpy, "scrcpy forward handshake succeeded on attempt #\(attempt) (dummy=\(dummy))")
                        return (vfd, cfd)
                    }
                    lastReason = "控制 Socket 连接失败 (errno=\(errno))"
                    Darwin.close(vfd)
                } else {
                    if n == 0 {
                        lastReason = "服务端尚未监听（收到早 EOF）"
                    } else {
                        lastReason = "读取握手字节失败 (errno=\(errno))"
                    }
                    Darwin.close(vfd)
                }
            } else {
                lastReason = "TCP 连接本地转发端口 \(port) 失败 (errno=\(errno))"
            }

            let sleepDuration = min(retryInterval, max(0.01, deadline.timeIntervalSinceNow))
            if sleepDuration > 0 {
                try await Task.sleep(nanoseconds: UInt64(sleepDuration * 1_000_000_000))
            }
        }

        if !isServerAlive() {
            throw ClientError.serverExitedEarly("scrcpy-server 已退出（\(lastReason)）")
        }
        throw ClientError.handshakeTimeout("超过 \(Int(timeout.rounded()))s 未完成 dummy-byte 握手（\(lastReason)）")
    }

    private static func setSocketRecvTimeout(fd: Int32, seconds: TimeInterval) {
        var tv = timeval()
        if seconds > 0 {
            let whole = Int(seconds)
            let usec = Int32(((seconds - Double(whole)) * 1_000_000).rounded())
            tv.tv_sec = whole
            tv.tv_usec = __darwin_suseconds_t(max(1, usec))
        }
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    }

    private static func connectLocalhostTCP(port: Int, host: String = "127.0.0.1") -> Int32? {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }

        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr.s_addr = inet_addr(host)

        let res = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if res == 0 {
            return fd
        }
        Darwin.close(fd)
        return nil
    }

    private func startVideoReadLoop(fd: Int32, generation: UInt64) {
        ioQueue.async { [weak self] in
            var header = [UInt8](repeating: 0, count: 12)
            while let self, self.isSessionActive(generation) {
                guard Self.readExact(fd: fd, into: &header, count: 12) else {
                    self.handleVideoStreamFailure(
                        generation: generation,
                        detail: "视频流读取帧头中断 (EOF/连接重置)"
                    )
                    break
                }

                let ptsAndFlags = Self.readUInt64BE(header, offset: 0)
                let packetSize = Int(Self.readUInt32BE(header, offset: 8))
                guard packetSize > 0, packetSize <= 16 * 1024 * 1024 else {
                    self.handleVideoStreamFailure(
                        generation: generation,
                        detail: "无效视频帧长度: \(packetSize)"
                    )
                    break
                }

                var payload = [UInt8](repeating: 0, count: packetSize)
                guard Self.readExact(fd: fd, into: &payload, count: packetSize) else {
                    self.handleVideoStreamFailure(
                        generation: generation,
                        detail: "读取视频帧数据中断"
                    )
                    break
                }

                self.processH264Packet(Data(payload), ptsAndFlags: ptsAndFlags, generation: generation)
            }
        }
    }

    private func handleVideoStreamFailure(generation: UInt64, detail: String) {
        if let pendingFirstFrame = takeFirstFrameContinuation(generation: generation) {
            pendingFirstFrame.resume(throwing: ClientError.firstFrameFailed(detail))
            return
        }
        let phaseLabel = withStateLock { () -> String? in
            guard !isStopped, sessionGeneration == generation else { return nil }
            return currentPhase.rawValue
        }
        guard let phaseLabel else { return }
        onDisconnected?("[\(phaseLabel)阶段] \(detail)")
    }

    private func processH264Packet(_ data: Data, ptsAndFlags: UInt64, generation: UInt64) {
        guard isSessionActive(generation) else { return }

        let nalus = ScrcpyProtocol.splitAnnexBNALUs(data)
        var sliceNALUs: [Data] = []
        var configUpdated = false

        for nalu in nalus where !nalu.isEmpty {
            let nalType = nalu[0] & 0x1F
            if nalType == 7 {
                if spsData != nalu {
                    spsData = nalu
                    configUpdated = true
                }
            } else if nalType == 8 {
                if ppsData != nalu {
                    ppsData = nalu
                    configUpdated = true
                }
            } else if nalType == 1 || nalType == 5 {
                sliceNALUs.append(nalu)
            }
        }

        if configUpdated, let sps = spsData, let pps = ppsData {
            rebuildFormatDescription(sps: sps, pps: pps, generation: generation)
        }

        guard !sliceNALUs.isEmpty, let formatDescription, isSessionActive(generation) else { return }

        // 组装 AVCC (4字节大端长度 + NALU)
        var avccData = Data()
        for nalu in sliceNALUs {
            var lengthBE = UInt32(nalu.count).bigEndian
            withUnsafeBytes(of: &lengthBE) { avccData.append(contentsOf: $0) }
            avccData.append(nalu)
        }

        guard let sampleBuffer = createSampleBuffer(avccData: avccData, formatDescription: formatDescription, ptsAndFlags: ptsAndFlags) else {
            return
        }
        guard isSessionActive(generation) else { return }

        onSampleBuffer?(sampleBuffer)

        let (shouldMarkRunning, pendingCont) = withStateLock { () -> (Bool, CheckedContinuation<Void, Error>?) in
            guard !isStopped, sessionGeneration == generation else { return (false, nil) }
            let mark = !hasReceivedFirstFrame
            hasReceivedFirstFrame = true
            let cont = firstFrameGeneration == generation ? firstFrameContinuation : nil
            if cont != nil {
                firstFrameContinuation = nil
                firstFrameGeneration = 0
            }
            return (mark, cont)
        }
        if shouldMarkRunning {
            updatePhase(.running, generation: generation)
        }
        pendingCont?.resume(returning: ())
    }

    private func rebuildFormatDescription(sps: Data, pps: Data, generation: UInt64) {
        var newDesc: CMVideoFormatDescription?
        let status: OSStatus = sps.withUnsafeBytes { spsBuf in
            pps.withUnsafeBytes { ppsBuf in
                guard let spsPtr = spsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let ppsPtr = ppsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return kCMFormatDescriptionError_InvalidParameter
                }
                let pointers: [UnsafePointer<UInt8>] = [spsPtr, ppsPtr]
                let sizes: [Int] = [sps.count, pps.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault,
                    parameterSetCount: 2,
                    parameterSetPointers: pointers,
                    parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4,
                    formatDescriptionOut: &newDesc
                )
            }
        }

        if status == noErr, let newDesc {
            guard isSessionActive(generation) else { return }
            self.formatDescription = newDesc
            let dims = CMVideoFormatDescriptionGetDimensions(newDesc)
            if dims.width > 0 && dims.height > 0 {
                withStateLock {
                    guard sessionGeneration == generation, !isStopped else { return }
                    self.videoWidth = Int(dims.width)
                    self.videoHeight = Int(dims.height)
                }
                onVideoDimensionsChanged?(Int(dims.width), Int(dims.height))
            }
        }
    }

    private func createSampleBuffer(
        avccData: Data,
        formatDescription: CMVideoFormatDescription,
        ptsAndFlags: UInt64
    ) -> CMSampleBuffer? {
        var blockBuffer: CMBlockBuffer?
        let count = avccData.count
        var status = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: count,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: count,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status == kCMBlockBufferNoErr, let blockBuffer else { return nil }

        status = avccData.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return OSStatus(-1) }
            return CMBlockBufferReplaceDataBytes(
                with: base,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: count
            )
        }
        guard status == kCMBlockBufferNoErr else { return nil }

        let ptsUs = Int64(ptsAndFlags & ScrcpyProtocol.packetPTSMask)
        var timing = CMSampleTimingInfo(
            duration: CMTime.invalid,
            presentationTimeStamp: CMTime(value: ptsUs, timescale: 1_000_000),
            decodeTimeStamp: CMTime.invalid
        )
        var sampleSize = count
        var sampleBuffer: CMSampleBuffer?
        status = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        guard status == noErr, let sampleBuffer else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true) as? [NSMutableDictionary],
           let dict = attachments.first {
            dict[kCMSampleAttachmentKey_DisplayImmediately as NSString] = kCFBooleanTrue
        }
        return sampleBuffer
    }

    private static func readExact(fd: Int32, into buffer: inout [UInt8], count: Int) -> Bool {
        var offset = 0
        while offset < count {
            let n = buffer.withUnsafeMutableBytes { rawBuf -> Int in
                guard let base = rawBuf.baseAddress else { return -1 }
                return Darwin.recv(fd, base.advanced(by: offset), count - offset, 0)
            }
            if n <= 0 {
                return false
            }
            offset += n
        }
        return true
    }

    public static func readUInt64BE(_ bytes: [UInt8], offset: Int) -> UInt64 {
        var value: UInt64 = 0
        for i in 0..<8 {
            value = (value << 8) | UInt64(bytes[offset + i])
        }
        return value
    }

    public static func readUInt32BE(_ bytes: [UInt8], offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    private func parseBitRate(_ raw: String) -> Int {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper.hasSuffix("M"), let num = Int(upper.dropLast()) {
            return num * 1_000_000
        }
        if upper.hasSuffix("K"), let num = Int(upper.dropLast()) {
            return num * 1_000
        }
        return Int(upper) ?? 8_000_000
    }
}

private final class LockedLineBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lock.lock()
        lines.append(trimmed)
        if lines.count > 20 {
            lines.removeFirst(lines.count - 20)
        }
        lock.unlock()
    }

    func summary() -> String {
        lock.lock()
        let joined = lines.suffix(6).joined(separator: " | ")
        lock.unlock()
        return joined
    }
}
