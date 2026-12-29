import AVFoundation
import CoreMedia
import Darwin
import Foundation

/// scrcpy-server 控制与视频流二进制协议编解码器 (对齐 scrcpy v5.2)
public enum ScrcpyProtocol {
    public static let controlTypeInjectKeycode: UInt8 = 0
    public static let controlTypeInjectTouchEvent: UInt8 = 2
    public static let controlTypeInjectScrollEvent: UInt8 = 3
    public static let controlTypeStartApp: UInt8 = 16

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

    /// 编码 TYPE_START_APP (1 + 1 + N 字节)
    public static func encodeStartApp(_ packageName: String) -> Data {
        let nameBytes = Array(packageName.utf8.prefix(255))
        var data = Data(capacity: 2 + nameBytes.count)
        data.append(controlTypeStartApp)
        data.append(UInt8(nameBytes.count))
        data.append(contentsOf: nameBytes)
        return data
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

/// 原生 scrcpy-server 直连客户端（H.264 硬解输出 CMSampleBuffer + 原生触控/滚轮注入）
public final class ScrcpyNativeClient: @unchecked Sendable {
    public enum ClientError: Error, LocalizedError {
        case missingScrcpyServer
        case socketCreationFailed
        case connectionTimeout
        case serverExitedEarly(String)

        public var errorDescription: String? {
            switch self {
            case .missingScrcpyServer:
                return "未找到 scrcpy-server 文件，请确认已安装 scrcpy。"
            case .socketCreationFailed:
                return "创建本地 TCP Socket 失败。"
            case .connectionTimeout:
                return "连接 scrcpy-server 视频流超时。"
            case .serverExitedEarly(let detail):
                return "scrcpy-server 提前退出: \(detail)"
            }
        }
    }

    private let ioQueue = DispatchQueue(label: "com.longwishine.langlicai.scrcpy.io", qos: .userInteractive)
    private let sendQueue = DispatchQueue(label: "com.longwishine.langlicai.scrcpy.send", qos: .userInteractive)

    private var serverProcess: ManagedProcess?
    private var videoFD: Int32 = -1
    private var controlFD: Int32 = -1
    private var localPort: Int = 27183
    private var adbPathForCleanup: String?
    private var serialForCleanup: String?
    private var isStopped = false

    public private(set) var videoWidth: Int = 1600
    public private(set) var videoHeight: Int = 1200

    private var spsData: Data?
    private var ppsData: Data?
    private var formatDescription: CMVideoFormatDescription?

    public var onSampleBuffer: (@Sendable (CMSampleBuffer) -> Void)?
    public var onVideoDimensionsChanged: (@Sendable (Int, Int) -> Void)?
    public var onDisconnected: (@Sendable (String?) -> Void)?

    public init() {}

    /// 启动 scrcpy-server 并建立原生视频流与控制流连接
    public func start(
        adbPath: String,
        scrcpyServerPath: String,
        serverVersion: String,
        config: RuntimeConfig,
        serial: String? = nil,
        port: Int = 27183,
        onLog: (@Sendable (String) -> Void)? = nil
    ) async throws {
        stop()
        isStopped = false
        localPort = port
        adbPathForCleanup = adbPath
        serialForCleanup = serial
        videoWidth = max(640, config.display.width)
        videoHeight = max(640, config.display.height)
        spsData = nil
        ppsData = nil
        formatDescription = nil

        // 1. 推送 scrcpy-server 到沙箱临时目录
        let pushArgs = EmulatorController.adbArguments(
            serial: serial,
            command: ["push", scrcpyServerPath, "/data/local/tmp/scrcpy-server.jar"]
        )
        let pushRes = try await ProcessRunner.run(executable: adbPath, arguments: pushArgs, timeout: 15)
        guard pushRes.succeeded else {
            throw ClientError.serverExitedEarly(pushRes.stderr)
        }

        // 2. 配置 ADB TCP 端口转发
        let scid = UInt32.random(in: 0x1000_0000...0x7FFF_FFFF)
        let scidHex = String(format: "%08x", scid)
        let forwardArgs = EmulatorController.adbArguments(
            serial: serial,
            command: ["forward", "tcp:\(port)", "localabstract:scrcpy_\(scidHex)"]
        )
        let fwdRes = try await ProcessRunner.run(executable: adbPath, arguments: forwardArgs, timeout: 10)
        guard fwdRes.succeeded else {
            throw ClientError.serverExitedEarly(fwdRes.stderr)
        }

        // 3. 启动 scrcpy-server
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
            "send_dummy_byte=false",
            "send_stream_meta=false",
            "send_frame_meta=true",
            "new_display=\(videoWidth)x\(videoHeight)/\(max(120, config.display.dpi))"
        ].joined(separator: " ")

        let shellArgs = EmulatorController.adbArguments(serial: serial, command: ["shell", serverCmd])
        RuntimeLog.info(RuntimeLog.scrcpy, "Starting scrcpy-server: \(serverCmd)")
        self.serverProcess = try ProcessRunner.start(
            executable: adbPath,
            arguments: shellArgs,
            onStdoutLine: onLog,
            onStderrLine: onLog
        )

        // 4. 连接视频与控制两个 Socket（等待 server 完成 LocalServerSocket 绑定）
        let (vfd, cfd) = try await connectDualSockets(port: port)
        self.videoFD = vfd
        self.controlFD = cfd

        // 5. 在新建虚拟屏上拉起浪理财Lite
        let startAppPacket = ScrcpyProtocol.encodeStartApp(config.targetPackage)
        sendControlPacket(startAppPacket)

        // 6. 开启后台视频流解码读取循环
        startVideoReadLoop(fd: vfd)
    }

    public func sendTouch(
        action: UInt8,
        x: Double,
        y: Double,
        viewWidth: Double,
        viewHeight: Double
    ) {
        guard controlFD >= 0, viewWidth > 0, viewHeight > 0 else { return }
        let normX = max(0.0, min(1.0, x / viewWidth))
        let normY = max(0.0, min(1.0, y / viewHeight))
        let px = Int32((normX * Double(videoWidth)).rounded())
        let py = Int32((normY * Double(videoHeight)).rounded())
        let pressure: UInt16 = action == ScrcpyProtocol.touchActionUp ? 0 : 0xFFFF
        let buttons: Int32 = action == ScrcpyProtocol.touchActionUp ? 0 : 1
        let packet = ScrcpyProtocol.encodeTouchEvent(
            action: action,
            pointerId: -1,
            x: px,
            y: py,
            width: UInt16(clamping: videoWidth),
            height: UInt16(clamping: videoHeight),
            pressure: pressure,
            actionButton: 1,
            buttons: buttons
        )
        sendControlPacket(packet)
    }

    public func sendScroll(
        x: Double,
        y: Double,
        viewWidth: Double,
        viewHeight: Double,
        deltaX: Double,
        deltaY: Double
    ) {
        guard controlFD >= 0, viewWidth > 0, viewHeight > 0 else { return }
        let normX = max(0.0, min(1.0, x / viewWidth))
        let normY = max(0.0, min(1.0, y / viewHeight))
        let px = Int32((normX * Double(videoWidth)).rounded())
        let py = Int32((normY * Double(videoHeight)).rounded())
        let packet = ScrcpyProtocol.encodeScrollEvent(
            x: px,
            y: py,
            width: UInt16(clamping: videoWidth),
            height: UInt16(clamping: videoHeight),
            hScrollNormalized: deltaX,
            vScrollNormalized: deltaY,
            buttons: 0
        )
        sendControlPacket(packet)
    }

    public func stop() {
        isStopped = true
        if videoFD >= 0 {
            Darwin.close(videoFD)
            videoFD = -1
        }
        if controlFD >= 0 {
            Darwin.close(controlFD)
            controlFD = -1
        }
        if let serverProcess {
            Task {
                await serverProcess.terminateGracefully(gracePeriod: 1.0)
            }
            self.serverProcess = nil
        }
        if let adb = adbPathForCleanup {
            let port = localPort
            let serial = serialForCleanup
            Task.detached {
                let args = EmulatorController.adbArguments(serial: serial, command: ["forward", "--remove", "tcp:\(port)"])
                _ = try? await ProcessRunner.run(executable: adb, arguments: args, timeout: 3)
            }
        }
    }

    // MARK: - 私有 Socket & H.264 解码

    private func sendControlPacket(_ data: Data) {
        let fd = controlFD
        guard fd >= 0 else { return }
        sendQueue.async {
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

    private func connectDualSockets(port: Int) async throws -> (Int32, Int32) {
        for _ in 0..<30 {
            if isStopped { throw ClientError.connectionTimeout }
            if let vfd = Self.connectLocalhostTCP(port: port) {
                // 短暂等待确认第二个控制连接也能建立
                if let cfd = Self.connectLocalhostTCP(port: port) {
                    return (vfd, cfd)
                }
                Darwin.close(vfd)
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw ClientError.connectionTimeout
    }

    private static func connectLocalhostTCP(port: Int) -> Int32? {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }

        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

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

    private func startVideoReadLoop(fd: Int32) {
        ioQueue.async { [weak self] in
            var header = [UInt8](repeating: 0, count: 12)
            while let self, !self.isStopped {
                guard Self.readExact(fd: fd, into: &header, count: 12) else {
                    if !self.isStopped {
                        self.onDisconnected?("视频流连接已断开")
                    }
                    break
                }

                let ptsAndFlags = Self.readUInt64BE(header, offset: 0)
                let packetSize = Int(Self.readUInt32BE(header, offset: 8))
                guard packetSize > 0, packetSize <= 16 * 1024 * 1024 else {
                    if !self.isStopped {
                        self.onDisconnected?("无效视频帧长度: \(packetSize)")
                    }
                    break
                }

                var payload = [UInt8](repeating: 0, count: packetSize)
                guard Self.readExact(fd: fd, into: &payload, count: packetSize) else {
                    if !self.isStopped {
                        self.onDisconnected?("读取视频帧数据中断")
                    }
                    break
                }

                self.processH264Packet(Data(payload), ptsAndFlags: ptsAndFlags)
            }
        }
    }

    private func processH264Packet(_ data: Data, ptsAndFlags: UInt64) {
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
            rebuildFormatDescription(sps: sps, pps: pps)
        }

        guard !sliceNALUs.isEmpty, let formatDescription else { return }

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
        onSampleBuffer?(sampleBuffer)
    }

    private func rebuildFormatDescription(sps: Data, pps: Data) {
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
            self.formatDescription = newDesc
            let dims = CMVideoFormatDescriptionGetDimensions(newDesc)
            if dims.width > 0 && dims.height > 0 {
                self.videoWidth = Int(dims.width)
                self.videoHeight = Int(dims.height)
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
            guard let base = rawBuf.baseAddress else { return kCMBlockBufferBadBlockLengthError }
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
        guard status == noErr else { return nil }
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

    private static func readUInt64BE(_ bytes: [UInt8], offset: Int) -> UInt64 {
        var value: UInt64 = 0
        for i in 0..<8 {
            value = (value << 8) | UInt64(bytes[offset + i])
        }
        return value
    }

    private static func readUInt32BE(_ bytes: [UInt8], offset: Int) -> UInt32 {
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
